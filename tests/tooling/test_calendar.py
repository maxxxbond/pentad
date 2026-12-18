import importlib.util
import io
import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_calendar", ROOT / "tools/pentad_calendar.py")
calendar = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = calendar
SPEC.loader.exec_module(calendar)

UTC = timezone.utc
LOCAL = timezone(timedelta(hours=2))


def ics(*events):
    return "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" + "".join(
        "BEGIN:VEVENT\r\n" + body.strip().replace("\n", "\r\n") + "\r\nEND:VEVENT\r\n" for body in events
    ) + "END:VCALENDAR\r\n"


def window(start="2026-12-01", days=31):
    begin = datetime.fromisoformat(start).replace(tzinfo=LOCAL)
    return begin, begin + timedelta(days=days)


class ParsingTests(unittest.TestCase):
    def test_timed_all_day_folding_and_escapes(self):
        text = ics(
            "UID:a\nDTSTART:20261203T090000Z\nDTEND:20261203T100000Z\nSUMMARY:Stand\n up\\, daily\nLOCATION:Room 1",
            "UID:b\nDTSTART;VALUE=DATE:20261205\nDTEND;VALUE=DATE:20261207\nSUMMARY:Trip",
        )
        events = calendar.events_from_ics(text, *window(), LOCAL)
        self.assertEqual(len(events), 2)
        timed, all_day = events
        self.assertEqual(timed["title"], "Standup, daily")
        self.assertEqual(timed["start"], "2026-12-03T11:00:00+02:00")
        self.assertFalse(timed["allDay"])
        self.assertEqual(all_day, dict(all_day, start="2026-12-05", end="2026-12-07", allDay=True))

    def test_links_come_from_url_conference_fields_and_description(self):
        text = ics(
            "UID:m\nDTSTART:20261203T090000Z\nDTEND:20261203T093000Z\nSUMMARY:Sync\n"
            "URL:https://example.com/agenda\nX-GOOGLE-CONFERENCE:https://meet.google.com/abc-defg-hij\n"
            "DESCRIPTION:Join: https://meet.google.com/abc-defg-hij\\nor dial in. Notes at https://example.com/n.",
            "UID:n\nDTSTART:20261204T090000Z\nDTEND:20261204T093000Z\nSUMMARY:Plain\nDESCRIPTION:http://insecure.example/x",
        )
        linked, plain = calendar.events_from_ics(text, *window(), LOCAL)
        self.assertEqual(linked["links"], ["https://example.com/agenda", "https://meet.google.com/abc-defg-hij", "https://example.com/n"])
        self.assertEqual(plain["links"], [])

    def test_tzid_duration_and_alarms(self):
        text = ics(
            "UID:c\nDTSTART;TZID=Europe/Kyiv:20261210T180000\nDURATION:PT90M\nSUMMARY:Call\n"
            "BEGIN:VALARM\nTRIGGER:-PT15M\nACTION:DISPLAY\nEND:VALARM\n"
            "BEGIN:VALARM\nTRIGGER;RELATED=END:PT0M\nACTION:DISPLAY\nEND:VALARM"
        )
        [event] = calendar.events_from_ics(text, *window(), LOCAL)
        self.assertEqual(event["start"], "2026-12-10T18:00:00+02:00")  # Kyiv is UTC+2 in December
        self.assertEqual(event["end"], "2026-12-10T19:30:00+02:00")
        self.assertEqual(event["alarms"], [15])

    def test_cancelled_and_out_of_range_events_are_left_out(self):
        text = ics(
            "UID:d\nDTSTART:20261203T090000Z\nDTEND:20261203T100000Z\nSTATUS:CANCELLED\nSUMMARY:Off",
            "UID:e\nDTSTART:20270303T090000Z\nDTEND:20270303T100000Z\nSUMMARY:Later",
        )
        self.assertEqual(calendar.events_from_ics(text, *window(), LOCAL), [])


class RecurrenceTests(unittest.TestCase):
    def starts(self, body, **kwargs):
        return [event["start"] for event in calendar.events_from_ics(ics(body), *window(**kwargs), LOCAL)]

    def test_weekly_byday_with_exdate_and_override(self):
        text = ics(
            "UID:w\nDTSTART:20261130T080000Z\nDTEND:20261130T083000Z\nRRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=6\n"
            "EXDATE:20261202T080000Z\nSUMMARY:Gym",
            "UID:w\nRECURRENCE-ID:20261207T080000Z\nDTSTART:20261207T120000Z\nDTEND:20261207T123000Z\nSUMMARY:Gym moved",
        )
        events = calendar.events_from_ics(text, *window(), LOCAL)
        self.assertEqual([(event["start"][:16], event["title"]) for event in events], [
            ("2026-12-09T10:00", "Gym"),
            ("2026-12-14T10:00", "Gym"),
            ("2026-12-16T10:00", "Gym"),
            ("2026-12-07T14:00", "Gym moved"),
        ])

    def test_daily_interval_until(self):
        starts = self.starts("UID:x\nDTSTART:20261201T070000Z\nDTEND:20261201T071500Z\n"
                             "RRULE:FREQ=DAILY;INTERVAL=3;UNTIL=20261210T070000Z\nSUMMARY:Water")
        self.assertEqual([item[:10] for item in starts], ["2026-12-01", "2026-12-04", "2026-12-07", "2026-12-10"])

    def test_monthly_last_friday_and_yearly_birthday(self):
        starts = self.starts("UID:m\nDTSTART:20260130T150000Z\nDTEND:20260130T160000Z\n"
                             "RRULE:FREQ=MONTHLY;BYDAY=-1FR\nSUMMARY:Review", start="2026-11-01", days=61)
        self.assertEqual([item[:10] for item in starts], ["2026-11-27", "2026-12-25"])
        birthday = self.starts("UID:y\nDTSTART;VALUE=DATE:19900314\nRRULE:FREQ=YEARLY\nSUMMARY:Birthday",
                               start="2027-03-01", days=30)
        self.assertEqual(birthday, ["2027-03-14"])

    def test_a_recurrence_that_began_years_ago_still_reaches_today(self):
        # More occurrences lie before the window than one calendar may return.
        text = ics("UID:old\nDTSTART:20150105T080000Z\nDTEND:20150105T081500Z\nRRULE:FREQ=DAILY\nSUMMARY:Standup",
                   "UID:done\nDTSTART:20150105T080000Z\nDTEND:20150105T081500Z\nRRULE:FREQ=DAILY;COUNT=3\nSUMMARY:Short")
        events = calendar.events_from_ics(text, *window(days=7), LOCAL)
        self.assertEqual([event["start"][:10] for event in events],
                         ["2026-12-%02d" % day for day in range(1, 8)])
        self.assertEqual({event["title"] for event in events}, {"Standup"})

    def test_daily_rule_older_than_scan_limit_still_reaches_the_window(self):
        starts = self.starts("UID:old\nDTSTART;VALUE=DATE:18800101\nRRULE:FREQ=DAILY\nSUMMARY:Historic",
                             start="2026-12-01", days=3)
        self.assertEqual(starts, ["2026-12-01", "2026-12-02", "2026-12-03"])

    def test_daily_fast_forward_preserves_count_and_overlapping_events(self):
        text = ics(
            "UID:interval\nDTSTART;VALUE=DATE:20001202\nDURATION:P2D\n"
            "RRULE:FREQ=DAILY;INTERVAL=2;COUNT=4749\nSUMMARY:Shift",
            "UID:ended\nDTSTART;VALUE=DATE:20001201\nDURATION:P2D\n"
            "RRULE:FREQ=DAILY;INTERVAL=2;UNTIL=20001209\nSUMMARY:Ended",
        )
        events = calendar.events_from_ics(text, *window(days=9), LOCAL)
        self.assertEqual([(event["uid"], event["start"]) for event in events],
                         [("interval", "2026-11-30"), ("interval", "2026-12-02")])

    def test_weekly_fast_forward_counts_only_valid_days_in_the_first_week(self):
        starts = self.starts("UID:w\nDTSTART:20200103T220000Z\nDURATION:PT1H\n"
                             "RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR;COUNT=5\nSUMMARY:Late call",
                             start="2020-02-01", days=29)
        self.assertEqual(starts, ["2020-02-01T00:00:00+02:00"])

    def test_a_broken_event_does_not_take_the_calendar_down(self):
        text = ics(
            "UID:mixed\nDTSTART;VALUE=DATE:20261203\nDTEND:20261203T100000Z\nSUMMARY:Mixed",
            "UID:rule\nDTSTART:20261204T090000Z\nDTEND:20261204T100000Z\nRRULE:FREQ=DAILY;INTERVAL=often\nSUMMARY:Rule",
            "UID:fine\nDTSTART:20261205T090000Z\nDTEND:20261205T100000Z\nSUMMARY:Fine",
        )
        events = calendar.events_from_ics(text, *window(), LOCAL)
        self.assertEqual([event["title"] for event in events], ["Rule", "Fine"])

    def test_monthly_31st_skips_short_months(self):
        starts = self.starts("UID:s\nDTSTART;VALUE=DATE:20270131\nRRULE:FREQ=MONTHLY;COUNT=3\nSUMMARY:Rent",
                             start="2027-01-01", days=120)
        self.assertEqual(starts, ["2027-01-31", "2027-03-31"])


class FakeClient:
    def __init__(self, responses):
        self.responses = responses
        self.calls = []

    def request(self, method, url, body=None, depth=None):
        self.calls.append((method, url, depth))
        return 207, self.responses[(method, url)]


def multistatus(*responses):
    return ('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
            + "".join(responses) + "</d:multistatus>")


class SourceTests(unittest.TestCase):
    def test_caldav_discovery_from_principal(self):
        event = ics("UID:k\nDTSTART:20261203T090000Z\nDTEND:20261203T100000Z\nSUMMARY:Sync").replace("&", "&amp;")
        client = FakeClient({
            ("PROPFIND", "https://dav.example/"): multistatus(
                "<d:response><d:href>/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>"
                "<d:current-user-principal><d:href>/p/me/</d:href></d:current-user-principal></d:prop></d:propstat></d:response>"),
            ("PROPFIND", "https://dav.example/p/me/"): multistatus(
                "<d:response><d:href>/p/me/</d:href><d:propstat><d:prop><c:calendar-home-set><d:href>/cal/me/</d:href>"
                "</c:calendar-home-set></d:prop></d:propstat></d:response>"),
            ("PROPFIND", "https://dav.example/cal/me/"): multistatus(
                "<d:response><d:href>/cal/me/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>",
                "<d:response><d:href>/cal/me/work/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/><c:calendar/></d:resourcetype></d:prop></d:propstat></d:response>"),
            ("REPORT", "https://dav.example/cal/me/work/"): multistatus(
                "<d:response><d:href>/cal/me/work/k.ics</d:href><d:propstat><d:prop><c:calendar-data>"
                + event + "</c:calendar-data></d:prop></d:propstat></d:response>"),
        })
        source = {"id": "work", "kind": "caldav", "url": "https://dav.example/", "user": ""}
        result = calendar.fetch_source(source, *window(), LOCAL, client_factory=lambda user, password: client)
        self.assertTrue(result["ok"])
        self.assertEqual([event["title"] for event in result["events"]], ["Sync"])
        self.assertEqual(client.calls[-1], ("REPORT", "https://dav.example/cal/me/work/", "1"))

    def test_a_password_is_not_forwarded_to_another_server(self):
        handler = calendar.Redirects()
        def follow(target):
            request = calendar.urllib.request.Request("https://cal.example/feed.ics", headers={"Authorization": "Basic x"})
            return handler.redirect_request(request, None, 302, "Found", {}, target)
        self.assertEqual(follow("https://cal.example/other.ics").get_header("Authorization"), "Basic x")
        self.assertIsNone(follow("https://elsewhere.example/feed.ics").get_header("Authorization"))
        self.assertIsNone(follow("http://cal.example/feed.ics").get_header("Authorization"))

    def test_a_source_that_fails_unexpectedly_reports_instead_of_crashing(self):
        class Broken:
            def __init__(self, *_):
                pass

            def request(self, *_args, **_kwargs):
                raise RuntimeError("unexpected")
        result = calendar.fetch_source({"id": "a", "kind": "ics", "url": "https://x.example/a.ics", "user": ""},
                                       *window(), LOCAL, client_factory=Broken)
        self.assertEqual(result, {"ok": False, "reason": "invalid"})

    def test_webcal_maps_to_https_and_bad_urls_fail(self):
        self.assertEqual(calendar.http_url("webcal://example.org/a.ics"), "https://example.org/a.ics")
        for url in ("file:///etc/passwd", "ftp://example.org/x", "nonsense"):
            with self.assertRaises(calendar.CalendarError):
                calendar.http_url(url)

    def test_ics_source_rejects_non_calendars(self):
        client = FakeClient({("GET", "https://example.org/a.ics"): "<html>login</html>"})
        source = {"id": "x", "kind": "ics", "url": "https://example.org/a.ics"}
        result = calendar.fetch_source(source, *window(), LOCAL, client_factory=lambda user, password: client)
        self.assertEqual(result, {"ok": False, "reason": "not-calendar"})

    def test_main_rejects_bad_ids(self):
        out = io.StringIO()
        calendar.main(["x", "store-secret"], io.StringIO(json.dumps({"id": "../evil", "value": "p"})), out)
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "reason": "invalid"})

    def test_main_takes_the_operation_from_the_request(self):
        out = io.StringIO()
        request = {"operation": "fetch", "start": "2026-12-01T00:00:00+02:00", "end": "2027-01-01T00:00:00+02:00",
                   "sources": [{"id": "bad", "kind": "ics", "url": "file:///etc/passwd"}]}
        calendar.main(["x"], io.StringIO(json.dumps(request) + "\n"), out)
        self.assertEqual(json.loads(out.getvalue()), {"ok": True, "sources": {"bad": {"ok": False, "reason": "invalid-url"}}})
        out = io.StringIO()
        calendar.main(["x"], io.StringIO('{"operation": "rm"}'), out)
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "reason": "invalid"})


if __name__ == "__main__":
    unittest.main()
