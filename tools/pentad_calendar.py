#!/usr/bin/env python3
"""Read events from ICS subscriptions and CalDAV calendars for Pentad's calendar.

  fetch          {"operation": "fetch", "sources": [...], "start": ISO, "end": ISO}
  store-secret   {"operation": "store-secret", "id": "<source id>", "value": "<password>"}
  clear-secret   {"operation": "clear-secret", "id": "<source id>"}

One JSON request line on stdin, one JSON reply line on stdout (the operation may also be argv[1]).

A source is {"id", "kind": "ics" | "caldav", "url", "user"}. A CalDAV password lives in the desktop
keyring (secret://pentad/calendars/<id>, through pentad_secrets) and only ever travels on stdin.
`fetch` replies {"ok": true, "sources": {"<id>": {"ok": true, "events": [...]} | {"ok": false, "reason"}}}.
An event is {"uid", "title", "location", "start", "end", "allDay", "alarms": [minutes before], "links"}:
"links" holds up to five https links from URL, the conference fields (CONFERENCE, X-GOOGLE-CONFERENCE,
X-MICROSOFT-ONLINEMEETINGURL) and DESCRIPTION, in that order, for the bar's Join button;
all-day events use YYYY-MM-DD with an exclusive end, timed ones ISO 8601 with the local offset.
Recurring events (RRULE with DAILY, WEEKLY, MONTHLY or YEARLY, INTERVAL, COUNT, UNTIL, BYDAY and
BYMONTHDAY, plus EXDATE and RECURRENCE-ID overrides) are expanded inside the requested range.
"""

from __future__ import annotations

import base64
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ElementTree
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # pentad_secrets ships next to this file

try:
    from zoneinfo import ZoneInfo
except ImportError:  # pragma: no cover - Python < 3.9
    ZoneInfo = None

MAX_BYTES = 10 * 1024 * 1024
TIMEOUT = 20
MAX_INSTANCES = 2000
SECRET_PREFIX = "secret://pentad/calendars/"
ID_PATTERN = re.compile(r"^[a-z0-9-]{1,40}$")
DAV = "DAV:"
CALDAV = "urn:ietf:params:xml:ns:caldav"
WEEKDAYS = {"MO": 0, "TU": 1, "WE": 2, "TH": 3, "FR": 4, "SA": 5, "SU": 6}
DURATION = re.compile(r"^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$")


class CalendarError(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


# ---- iCalendar ----

def unfold(text: str) -> list[str]:
    lines: list[str] = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        elif raw:
            lines.append(raw)
    return lines


def split_line(line: str) -> tuple[str, dict, str]:
    """NAME;PARAM=a;PARAM2="b":value → ("NAME", {"PARAM": "a", ...}, "value")."""
    quoted = False
    for index, char in enumerate(line):
        if char == '"':
            quoted = not quoted
        elif char == ":" and not quoted:
            head, value = line[:index], line[index + 1:]
            break
    else:
        return line.upper(), {}, ""
    parts = head.split(";")
    params = {}
    for part in parts[1:]:
        key, _, item = part.partition("=")
        params[key.upper()] = item.strip('"')
    return parts[0].upper(), params, value


def unescape(value: str) -> str:
    return re.sub(r"\\([\\;,nN])", lambda match: "\n" if match.group(1) in "nN" else match.group(1), value)


def components(lines: list[str], name: str) -> list[dict]:
    """Every component `name` (VEVENT) as {"props": [(name, params, value)], "alarms": [[...]]}."""
    found, stack = [], []
    for line in lines:
        key, params, value = split_line(line)
        if key == "BEGIN":
            stack.append({"name": value.upper(), "props": [], "children": []})
        elif key == "END" and stack:
            done = stack.pop()
            if stack:
                stack[-1]["children"].append(done)
            if done["name"] == name and not any(item["name"] == name for item in stack):
                found.append(done)
        elif stack:
            stack[-1]["props"].append((key, params, value))
    return found


def zone(name: str | None, local):
    if not name or ZoneInfo is None:
        return local
    try:
        return ZoneInfo(name.strip("/"))
    except Exception:
        return local


def parse_value(params: dict, value: str, local):
    """A DATE as date, a DATE-TIME as an aware datetime (floating times are local)."""
    value = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return datetime.strptime(value[:8], "%Y%m%d").date()
    match = re.fullmatch(r"(\d{8}T\d{6})(Z?)", value)
    if not match:
        raise ValueError(value)
    moment = datetime.strptime(match.group(1), "%Y%m%dT%H%M%S")
    if match.group(2):
        return moment.replace(tzinfo=timezone.utc)
    return moment.replace(tzinfo=zone(params.get("TZID"), local))


def parse_duration(value: str) -> timedelta | None:
    match = DURATION.match(value.strip())
    if not match:
        return None
    sign, weeks, days, hours, minutes, seconds = match.groups()
    delta = timedelta(weeks=int(weeks or 0), days=int(days or 0), hours=int(hours or 0),
                      minutes=int(minutes or 0), seconds=int(seconds or 0))
    return -delta if sign == "-" else delta


def first(props, name):
    return next(((params, value) for key, params, value in props if key == name), (None, None))


def alarms_of(component) -> list[int]:
    """Minutes before the start for each display or audio alarm relative to the start."""
    minutes = []
    for child in component["children"]:
        if child["name"] != "VALARM":
            continue
        params, value = first(child["props"], "TRIGGER")
        if value is None or (params or {}).get("RELATED", "START") != "START":
            continue
        delta = parse_duration(value)
        if delta is not None and delta <= timedelta(0):
            minutes.append(int(-delta.total_seconds() // 60))
    return sorted(set(minutes))


def to_datetime(value, local) -> datetime:
    return value if isinstance(value, datetime) else datetime(value.year, value.month, value.day, tzinfo=local)


def add_months(moment, months: int):
    month = moment.month - 1 + months
    year = moment.year + month // 12
    month = month % 12 + 1
    try:
        return moment.replace(year=year, month=month)
    except ValueError:
        return None  # the 31st in a shorter month: RFC 5545 skips it


def nth_weekdays(year: int, month: int, rules: list[tuple[int, int]]) -> list[int]:
    """Days of `month` matching BYDAY rules like (0, MO) every Monday, (1, MO) first, (-1, FR) last."""
    days = []
    last = (date(year + month // 12, month % 12 + 1, 1) - timedelta(days=1)).day
    for ordinal, weekday in rules:
        matches = [day for day in range(1, last + 1) if date(year, month, day).weekday() == weekday]
        if ordinal == 0:
            days.extend(matches)
        elif -len(matches) <= ordinal <= len(matches) and ordinal != 0:
            days.append(matches[ordinal - 1] if ordinal > 0 else matches[ordinal])
    return sorted(set(days))


def expand(start, rule: str, until_limit, local, since=None) -> list:
    """Occurrence starts of an RRULE from `start` up to `until_limit` (inclusive bound for scanning).

    Occurrences before `since` are counted, for COUNT, but not returned, so a rule that began years
    ago still reaches the range that was asked for.
    """
    parts = dict(item.split("=", 1) for item in rule.split(";") if "=" in item)
    freq = parts.get("FREQ", "").upper()
    interval = max(1, int(parts.get("INTERVAL", "1") or 1))
    count = int(parts["COUNT"]) if parts.get("COUNT", "").isdigit() else None
    until = None
    if parts.get("UNTIL"):
        try:
            until = parse_value({}, parts["UNTIL"], local)
        except ValueError:
            until = None
    byday = []
    for item in filter(None, parts.get("BYDAY", "").split(",")):
        match = re.fullmatch(r"([+-]?\d{0,2})(MO|TU|WE|TH|FR|SA|SU)", item.upper())
        if match:
            byday.append((int(match.group(1) or 0), WEEKDAYS[match.group(2)]))
    bymonthday = [int(item) for item in parts.get("BYMONTHDAY", "").split(",") if re.fullmatch(r"-?\d{1,2}", item)]
    is_date = not isinstance(start, datetime)
    results = []
    seen = 0

    def past_until(moment):
        if until is None:
            return False
        if isinstance(until, datetime) and not is_date:
            return moment > until
        limit = until if not isinstance(until, datetime) else until.date()
        return (moment if is_date else moment.date()) > limit

    def accept(moment):
        nonlocal seen
        if past_until(moment):
            return False
        seen += 1
        if since is None or to_datetime(moment, local) >= since:
            results.append(moment)
        return count is None or seen < count

    def beyond(moment):
        return to_datetime(moment, local) > until_limit

    step = 0
    week_start = None
    if freq == "WEEKLY":
        week_start = start - timedelta(days=start.weekday())
        days = sorted({weekday for _, weekday in byday}) or [start.weekday()]
    if since is not None and freq in ("DAILY", "WEEKLY"):
        # Whole periods before the window cannot overlap it; `since` already includes the
        # event duration. Use the event's calendar days, not elapsed 24-hour spans across DST.
        viewing_day = since.astimezone(local if is_date else start.tzinfo).date()
        if freq == "DAILY":
            start_day = start if is_date else start.date()
            step = max(0, (viewing_day - start_day).days // interval)
            seen = step
        else:
            week_day = week_start if is_date else week_start.date()
            step = max(0, (viewing_day - week_day).days // (7 * interval))
            if step:
                seen = sum(day >= start.weekday() for day in days) + (step - 1) * len(days)
        if step and count is not None and seen >= count:
            return []
    last_step = step + 50000
    while len(results) < MAX_INSTANCES and step < last_step:
        if freq == "DAILY":
            moment = start + timedelta(days=step * interval)
            if beyond(moment) or not accept(moment):
                break
        elif freq == "WEEKLY":
            week = week_start + timedelta(weeks=step * interval)
            stop = False
            for weekday in days:
                moment = week + timedelta(days=weekday)
                if moment < start:
                    continue
                if beyond(moment) or not accept(moment):
                    stop = True
                    break
            if stop or beyond(week):
                break
        elif freq in ("MONTHLY", "YEARLY"):
            months = step * interval * (12 if freq == "YEARLY" else 1)
            anchor = add_months(start.replace(day=1), months)
            if anchor is None or beyond(anchor):
                break
            if freq == "YEARLY" and not byday and not bymonthday:
                candidates = [start.day] if anchor.month == start.month else []
            elif byday:
                candidates = nth_weekdays(anchor.year, anchor.month, byday)
            elif bymonthday:
                last = (add_months(anchor, 1) - timedelta(days=1)).day
                candidates = sorted({day if day > 0 else last + day + 1 for day in bymonthday if 1 <= (day if day > 0 else last + day + 1) <= last})
            else:
                candidates = [start.day]
            stop = False
            for day in candidates:
                try:
                    moment = anchor.replace(day=day)
                except ValueError:
                    continue
                if moment < start:
                    continue
                if beyond(moment) or not accept(moment):
                    stop = True
                    break
            if stop:
                break
        else:
            return [start]
        step += 1
    return results


def iso(value, local) -> str:
    if isinstance(value, datetime):
        return value.astimezone(local).isoformat(timespec="seconds")
    return value.isoformat()


LINK_FIELDS = ("URL", "CONFERENCE", "X-GOOGLE-CONFERENCE", "X-MICROSOFT-ONLINEMEETINGURL", "X-MICROSOFT-SKYPETEAMSMEETINGURL")
LINK_PATTERN = re.compile(r"https://[^\s<>\"'()\[\]]+", re.IGNORECASE)
MAX_LINKS = 5


def links_of(props) -> list[str]:
    """Https links an event carries: its URL and conference fields first, then those in DESCRIPTION.
    Which of them is a meeting is the bar's call (logic/meetings.mjs)."""
    found: list[str] = []
    texts = [value for key, _, value in props if key in LINK_FIELDS and value]
    texts += [unescape(value) for key, _, value in props if key == "DESCRIPTION" and value]
    for text in texts:
        for link in LINK_PATTERN.findall(text):
            link = link.rstrip(".,;:!?")[:500]
            if link not in found:
                found.append(link)
            if len(found) >= MAX_LINKS:
                return found
    return found


def events_from_ics(text: str, start: datetime, end: datetime, local=None) -> list[dict]:
    local = local or datetime.now().astimezone().tzinfo
    events, overrides = [], {}
    parsed = []
    for component in components(unfold(text), "VEVENT"):
        props = component["props"]
        try:
            params, value = first(props, "DTSTART")
            if value is None:
                continue
            begin = parse_value(params or {}, value, local)
            end_params, end_value = first(props, "DTEND")
            if end_value is not None:
                finish = parse_value(end_params or {}, end_value, local)
            else:
                _, duration = first(props, "DURATION")
                delta = parse_duration(duration) if duration else None
                finish = begin + (delta if delta is not None else (timedelta(days=1) if not isinstance(begin, datetime) else timedelta(0)))
            length = finish - begin
        except (ValueError, TypeError, OverflowError):
            continue  # a start and an end of different kinds, or a date nothing can hold
        _, status = first(props, "STATUS")
        _, uid = first(props, "UID")
        recurrence_params, recurrence = first(props, "RECURRENCE-ID")
        item = {
            "uid": uid or "", "begin": begin, "length": length,
            "title": unescape(first(props, "SUMMARY")[1] or "").strip()[:300],
            "location": unescape(first(props, "LOCATION")[1] or "").strip()[:300],
            "alarms": alarms_of(component), "rrule": first(props, "RRULE")[1],
            "links": links_of(props),
            "cancelled": (status or "").upper() == "CANCELLED",
            "exdates": set(),
        }
        for key, ex_params, ex_value in props:
            if key == "EXDATE":
                for piece in ex_value.split(","):
                    try:
                        item["exdates"].add(iso(parse_value(ex_params, piece, local), local))
                    except ValueError:
                        pass
        if recurrence:
            try:
                overrides.setdefault(item["uid"], set()).add(iso(parse_value(recurrence_params or {}, recurrence, local), local))
            except ValueError:
                pass
            item["rrule"] = None
        parsed.append(item)

    for item in parsed:
        begin = item["begin"]
        try:
            starts = expand(begin, item["rrule"], end, local, start - abs(item["length"])) if item["rrule"] else [begin]
        except (ValueError, TypeError, OverflowError):
            starts = [begin]  # a rule that cannot be read leaves the event itself
        replaced = overrides.get(item["uid"], set()) if item["rrule"] else set()
        for moment in starts:
            key = iso(moment, local)
            if key in item["exdates"] or key in replaced or item["cancelled"]:
                continue
            finish = moment + item["length"]
            all_day = not isinstance(moment, datetime)
            if to_datetime(finish, local) <= start or to_datetime(moment, local) >= end:
                continue
            if all_day and finish <= moment:
                finish = moment + timedelta(days=1)
            events.append({"uid": item["uid"], "title": item["title"] or "(untitled)", "location": item["location"],
                           "start": iso(moment, local), "end": iso(finish, local), "allDay": all_day,
                           "alarms": item["alarms"], "links": item["links"]})
            if len(events) >= MAX_INSTANCES:
                return events
    return events


# ---- network ----

def http_url(url: str) -> str:
    parsed = urllib.parse.urlsplit(url.strip())
    scheme = {"webcal": "https", "webcals": "https"}.get(parsed.scheme.lower(), parsed.scheme.lower())
    if scheme not in ("http", "https") or not parsed.netloc:
        raise CalendarError("invalid-url")
    return urllib.parse.urlunsplit((scheme,) + tuple(parsed[1:]))


def origin(url: str) -> tuple:
    parsed = urllib.parse.urlsplit(url)
    return parsed.scheme.lower(), (parsed.hostname or "").lower(), parsed.port


class Redirects(urllib.request.HTTPRedirectHandler):
    """Follows redirects, but keeps the password for the server it was meant for."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        request = super().redirect_request(req, fp, code, msg, headers, newurl)
        if request is not None and origin(newurl) != origin(req.full_url):
            request.remove_header("Authorization")
        return request


class Client:
    """HTTP for one source; replaceable in tests."""

    def __init__(self, user: str = "", password: str = ""):
        self.headers = {"User-Agent": "Pentad calendar"}
        if user:
            token = base64.b64encode(f"{user}:{password}".encode("utf-8")).decode("ascii")
            self.headers["Authorization"] = "Basic " + token

    def request(self, method: str, url: str, body: str | None = None, depth: str | None = None) -> tuple[int, str]:
        headers = dict(self.headers)
        if body is not None:
            headers["Content-Type"] = "application/xml; charset=utf-8"
        if depth is not None:
            headers["Depth"] = depth
        request = urllib.request.Request(url, data=body.encode("utf-8") if body is not None else None,
                                         headers=headers, method=method)
        try:
            with urllib.request.build_opener(Redirects).open(request, timeout=TIMEOUT) as response:
                data = response.read(MAX_BYTES + 1)
                status = response.status
        except urllib.error.HTTPError as error:
            if error.code in (401, 403):
                raise CalendarError("unauthorized") from None
            if error.code == 404:
                raise CalendarError("not-found") from None
            raise CalendarError("server") from None
        except (urllib.error.URLError, TimeoutError, OSError):
            raise CalendarError("offline") from None
        if len(data) > MAX_BYTES:
            raise CalendarError("too-large")
        return status, data.decode("utf-8", "replace")


def caldav_stamp(moment: datetime) -> str:
    return moment.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def multistatus(text: str) -> list[ElementTree.Element]:
    try:
        root = ElementTree.fromstring(text)
    except ElementTree.ParseError:
        raise CalendarError("server") from None
    return root.findall(f"{{{DAV}}}response")


def calendar_urls(client: Client, url: str) -> list[str]:
    """The calendar collections at `url`: itself when it is one, else those found from its principal."""
    body = (f'<d:propfind xmlns:d="{DAV}" xmlns:c="{CALDAV}"><d:prop><d:resourcetype/>'
            '<d:current-user-principal/><c:calendar-home-set/></d:prop></d:propfind>')
    _, text = client.request("PROPFIND", url, body, depth="0")
    responses = multistatus(text)
    if any(response.find(f".//{{{CALDAV}}}calendar") is not None for response in responses):
        return [url]
    home = next((element.text for response in responses for element in response.findall(f".//{{{CALDAV}}}calendar-home-set/{{{DAV}}}href")), None)
    if not home:
        principal = next((element.text for response in responses for element in response.findall(f".//{{{DAV}}}current-user-principal/{{{DAV}}}href")), None)
        if not principal:
            raise CalendarError("not-calendar")
        _, text = client.request("PROPFIND", urllib.parse.urljoin(url, principal),
                                 f'<d:propfind xmlns:d="{DAV}" xmlns:c="{CALDAV}"><d:prop><c:calendar-home-set/></d:prop></d:propfind>', depth="0")
        home = next((element.text for response in multistatus(text) for element in response.findall(f".//{{{CALDAV}}}calendar-home-set/{{{DAV}}}href")), None)
        if not home:
            raise CalendarError("not-calendar")
    home_url = urllib.parse.urljoin(url, home)
    _, text = client.request("PROPFIND", home_url, f'<d:propfind xmlns:d="{DAV}"><d:prop><d:resourcetype/></d:prop></d:propfind>', depth="1")
    found = []
    for response in multistatus(text):
        href = response.findtext(f"{{{DAV}}}href")
        if href and response.find(f".//{{{CALDAV}}}calendar") is not None:
            found.append(urllib.parse.urljoin(home_url, href))
    if not found:
        raise CalendarError("not-calendar")
    return found[:20]


def caldav_events(client: Client, url: str, start: datetime, end: datetime, local) -> list[dict]:
    query = (f'<c:calendar-query xmlns:d="{DAV}" xmlns:c="{CALDAV}"><d:prop><c:calendar-data/></d:prop>'
             '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
             f'<c:time-range start="{caldav_stamp(start)}" end="{caldav_stamp(end)}"/>'
             '</c:comp-filter></c:comp-filter></c:filter></c:calendar-query>')
    events = []
    for collection in calendar_urls(client, url):
        _, text = client.request("REPORT", collection, query, depth="1")
        for response in multistatus(text):
            data = response.findtext(f".//{{{CALDAV}}}calendar-data")
            if data:
                events.extend(events_from_ics(data, start, end, local))
    return events


def password_for(source: dict) -> str:
    if not source.get("user"):
        return ""
    import pentad_secrets as secrets
    try:
        return secrets.lookup(SECRET_PREFIX + source["id"])
    except secrets.SecretError as error:
        raise CalendarError("no-password" if error.reason == "missing" else "keyring") from None


def fetch_source(source: dict, start: datetime, end: datetime, local, client_factory=Client) -> dict:
    try:
        if not ID_PATTERN.match(str(source.get("id", ""))):
            raise CalendarError("invalid")
        url = http_url(str(source.get("url", "")))
        client = client_factory(str(source.get("user") or ""), password_for(source))
        if source.get("kind") == "caldav":
            events = caldav_events(client, url, start, end, local)
        else:
            _, text = client.request("GET", url)
            if "BEGIN:VCALENDAR" not in text[:4096].upper():
                raise CalendarError("not-calendar")
            events = events_from_ics(text, start, end, local)
        return {"ok": True, "events": events}
    except CalendarError as error:
        return {"ok": False, "reason": error.reason}
    except Exception:  # one calendar that cannot be read never takes the others with it
        return {"ok": False, "reason": "invalid"}


def parse_moment(value) -> datetime:
    moment = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    return moment if moment.tzinfo else moment.astimezone()


def main(argv: list[str], stdin=sys.stdin, stdout=sys.stdout) -> int:
    operations = ("fetch", "store-secret", "clear-secret")
    if len(argv) > 2 or (len(argv) == 2 and argv[1] not in operations):
        print("usage: pentad_calendar.py [fetch|store-secret|clear-secret] < request.json", file=sys.stderr)
        return 2
    try:
        payload = json.loads(stdin.readline() or "{}")
    except json.JSONDecodeError:
        payload = None
    operation = argv[1] if len(argv) == 2 else (payload or {}).get("operation") if isinstance(payload, dict) else None
    if not isinstance(payload, dict) or operation not in operations:
        print(json.dumps({"ok": False, "reason": "invalid"}), file=stdout)
        return 0
    if operation != "fetch":
        import pentad_secrets as secrets
        source_id = str(payload.get("id", ""))
        if not ID_PATTERN.match(source_id):
            print(json.dumps({"ok": False, "reason": "invalid"}), file=stdout)
            return 0
        try:
            if operation == "store-secret":
                secrets.store(SECRET_PREFIX + source_id, str(payload.get("value", "")))
            else:
                secrets.clear(SECRET_PREFIX + source_id)
            print(json.dumps({"ok": True}), file=stdout)
        except secrets.SecretError as error:
            print(json.dumps({"ok": False, "reason": error.reason}), file=stdout)
        return 0
    try:
        start, end = parse_moment(payload.get("start")), parse_moment(payload.get("end"))
    except ValueError:
        print(json.dumps({"ok": False, "reason": "invalid"}), file=stdout)
        return 0
    local = datetime.now().astimezone().tzinfo
    sources = [item for item in payload.get("sources", []) if isinstance(item, dict)][:16]
    results = {str(item.get("id")): fetch_source(item, start, end, local) for item in sources}
    print(json.dumps({"ok": True, "sources": results}), file=stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
