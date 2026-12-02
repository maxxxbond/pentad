#!/usr/bin/env python3
"""Check for system updates and Arch Linux news for Pentad's updates indicator.

  check     {"operation": "check", "news": true}
  upgrade   {"operation": "upgrade", "terminal": "<optional terminal command>"}

One JSON request line on stdin, one JSON reply line on stdout (the operation may also be argv[1]).

`check` never changes the system: official packages come from `checkupdates` (pacman-contrib, which
syncs a private copy of the databases), AUR packages from `paru -Qua` or `yay -Qua` when one is
installed, Flatpak apps from `flatpak remote-ls --updates` when Flatpak is installed. With `news` it
also reads the Arch Linux news feed and returns the items published since the last full upgrade in
/var/log/pacman.log, because those are the ones that may ask for manual steps. It replies
{"ok": true, "packages": [{"name", "from", "to", "source": "repo"|"aur"|"flatpak"}], "news": [{"title",
"link", "date"}], "lastUpgrade": ISO | null, "upgrader": "paru"|"yay"|"pacman"}. Without `checkupdates`
(another distribution, or pacman-contrib missing) it answers {"ok": false, "reason": "unavailable"}.

`upgrade` opens a terminal running the AUR helper, or `sudo pacman -Syu`, and returns at once; the
person types their password and confirms there. Pentad never upgrades on its own.
"""

from __future__ import annotations

import email.utils
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
import xml.etree.ElementTree as ElementTree
from datetime import datetime, timedelta, timezone

NEWS_URL = "https://archlinux.org/feeds/news/"
NEWS_LIMIT = 512 * 1024
NEWS_TIMEOUT = 15
CHECK_TIMEOUT = 120
PACMAN_LOG = "/var/log/pacman.log"
MAX_PACKAGES = 2000
LINE = re.compile(r"^(\S+) (\S+) -> (\S+)$")
UPGRADE_LINE = re.compile(r"^\[([^\]]+)\] \[PACMAN\] starting full system upgrade")
# Terminals and how each takes a command to run; the first one installed wins.
TERMINALS = (("xdg-terminal-exec", []), ("kitty", ["--"]), ("foot", []), ("alacritty", ["-e"]),
             ("ghostty", ["-e"]), ("wezterm", ["start", "--"]), ("konsole", ["-e"]),
             ("gnome-terminal", ["--"]), ("kgx", ["--"]), ("xterm", ["-e"]))


class UpdatesError(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def run(argv: list[str], timeout: int = CHECK_TIMEOUT) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False,
                          env=dict(os.environ, LC_ALL="C"))


def parse_lines(text: str, source: str) -> list[dict]:
    packages = []
    for raw in text.splitlines():
        line = re.sub(r"\s+\[ignored\]$", "", raw.strip())
        match = LINE.match(line)
        if match:
            packages.append({"name": match.group(1), "from": match.group(2), "to": match.group(3), "source": source})
    return packages


def repo_updates() -> list[dict]:
    if not shutil.which("checkupdates"):
        raise UpdatesError("unavailable")
    try:
        done = run(["checkupdates", "--nocolor"])
    except subprocess.TimeoutExpired as error:
        raise UpdatesError("timeout") from error
    # checkupdates exits 2 when there is nothing to update and 1 on errors (no network, a locked database).
    if done.returncode == 2:
        return []
    if done.returncode != 0:
        raise UpdatesError("failed")
    return parse_lines(done.stdout, "repo")


def aur_helper() -> str:
    for name in ("paru", "yay"):
        if shutil.which(name):
            return name
    return ""


def aur_updates(helper: str) -> list[dict]:
    if not helper:
        return []
    try:
        done = run([helper, "-Qua"])
    except subprocess.TimeoutExpired:
        return []
    return parse_lines(done.stdout, "aur") if done.returncode == 0 else []


def flatpak_updates() -> list[dict]:
    if not shutil.which("flatpak"):
        return []
    try:
        done = run(["flatpak", "remote-ls", "--updates", "--columns=application,version"])
    except subprocess.TimeoutExpired:
        return []
    if done.returncode != 0:
        return []
    packages = []
    for line in done.stdout.splitlines():
        parts = line.split("\t")
        if parts and parts[0].strip() and "." in parts[0]:
            packages.append({"name": parts[0].strip(), "from": "", "to": parts[1].strip() if len(parts) > 1 else "",
                             "source": "flatpak"})
    return packages


def last_upgrade(path: str = PACMAN_LOG) -> datetime | None:
    try:
        with open(path, "rb") as handle:
            handle.seek(0, os.SEEK_END)
            size = handle.tell()
            handle.seek(max(0, size - 4 * 1024 * 1024))
            text = handle.read().decode("utf-8", "replace")
    except OSError:
        return None
    found = None
    for line in text.splitlines():
        match = UPGRADE_LINE.match(line)
        if match:
            found = match.group(1)
    if not found:
        return None
    try:
        stamp = datetime.fromisoformat(found.replace("Z", "+00:00"))
    except ValueError:
        try:
            stamp = datetime.strptime(found, "%Y-%m-%d %H:%M")
        except ValueError:
            return None
    return stamp if stamp.tzinfo else stamp.astimezone()


def parse_news(xml_text: str, since: datetime | None, limit: int = 5) -> list[dict]:
    try:
        root = ElementTree.fromstring(xml_text)
    except ElementTree.ParseError as error:
        raise UpdatesError("io") from error
    items = []
    for item in root.iter("item"):
        title = (item.findtext("title") or "").strip()
        link = (item.findtext("link") or "").strip()
        try:
            published = email.utils.parsedate_to_datetime(item.findtext("pubDate") or "")
        except (TypeError, ValueError):
            continue
        if not title or not link.startswith("https://archlinux.org/") or published is None:
            continue
        if published.tzinfo is None:
            published = published.replace(tzinfo=timezone.utc)
        if since is not None and published <= since:
            continue
        items.append({"title": title[:200], "link": link, "date": published.astimezone(timezone.utc).isoformat()})
    items.sort(key=lambda entry: entry["date"], reverse=True)
    return items[:limit]


def fetch_news() -> str:
    request = urllib.request.Request(NEWS_URL, headers={"User-Agent": "pentad-updates"})
    try:
        with urllib.request.urlopen(request, timeout=NEWS_TIMEOUT) as response:
            body = response.read(NEWS_LIMIT + 1)
    except OSError as error:
        raise UpdatesError("network") from error
    if len(body) > NEWS_LIMIT:
        raise UpdatesError("too-large")
    return body.decode("utf-8", "replace")


def check(request: dict) -> dict:
    helper = aur_helper()
    packages = (repo_updates() + aur_updates(helper) + flatpak_updates())[:MAX_PACKAGES]
    since = last_upgrade()
    news: list[dict] = []
    news_reason = ""
    if request.get("news") is True:
        try:
            # Without a recorded upgrade, only the last month of news can still matter.
            floor = since or datetime.now(timezone.utc) - timedelta(days=30)
            news = parse_news(fetch_news(), floor)
        except UpdatesError as error:
            news_reason = error.reason
    return {"ok": True, "packages": packages, "news": news, "newsReason": news_reason,
            "lastUpgrade": since.isoformat() if since else None, "upgrader": helper or "pacman"}


def terminal_command(preferred: str, inner: list[str]) -> list[str]:
    if preferred:
        name = preferred.split()[0]
        if shutil.which(name):
            known = dict(TERMINALS).get(os.path.basename(name))
            return [name, *(known if known is not None else ["-e"]), *inner]
    for name, prefix in TERMINALS:
        if shutil.which(name):
            return [name, *prefix, *inner]
    raise UpdatesError("no-terminal")


def upgrade(request: dict) -> dict:
    helper = aur_helper()
    inner = [helper] if helper else ["sudo", "pacman", "-Syu"]
    # Keep the window open afterwards so the result stays readable.
    script = '"$@"; status=$?; echo; read -r -p "Press Enter to close" _; exit $status'
    command = terminal_command(str(request.get("terminal") or os.environ.get("TERMINAL", "")),
                               ["sh", "-c", script, "pentad-upgrade", *inner])
    try:
        subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except OSError as error:
        raise UpdatesError("no-terminal") from error
    return {"ok": True, "command": inner}


def handle(request: dict) -> dict:
    operation = request.get("operation")
    if operation == "check":
        return check(request)
    if operation == "upgrade":
        return upgrade(request)
    raise UpdatesError("unknown-operation")


def main(argv: list[str]) -> int:
    try:
        line = sys.stdin.readline()
        request = json.loads(line) if line.strip() else {}
        if not isinstance(request, dict):
            raise UpdatesError("invalid-request")
        if len(argv) > 1 and "operation" not in request:
            request["operation"] = argv[1]
        reply = handle(request)
    except UpdatesError as error:
        reply = {"ok": False, "reason": error.reason}
    except json.JSONDecodeError:
        reply = {"ok": False, "reason": "invalid-request"}
    sys.stdout.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
