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

Undoing an update: on a system whose root is btrfs with snapper set up for it (/etc/snapper/configs/root)
and with /home on a subvolume of its own, `upgrade` first takes a snapper snapshot in the same terminal
(the one sudo prompt covers it and the upgrade) and records its number in
$XDG_STATE_HOME/pentad/update-snapshots.json; a failed snapshot asks whether to update anyway.
`check` reports {"rollback": {"supported", "reason", "snapshot": {"number", "date"} | null}}, the newest
recorded snapshot of the last 30 days. `rollback` {"number"} (only that newest one) opens a terminal that
asks once more, runs `snapper undochange <number>..0`, reinstalls the kernel packages when /boot is a
partition of its own (the snapshot cannot hold it, and an old kernel's modules need their own kernel),
forgets the snapshot and asks for a restart. `record-snapshot` and `forget-snapshot` {"number"} are what
those terminals call. Without btrfs, snapper or a separate /home none of this is offered.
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
from pathlib import Path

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


SNAPPER_CONFIG = "/etc/snapper/configs/root"
MOUNTS = "/proc/self/mounts"
SNAPSHOT_KEEP_DAYS = 30
SNAPSHOT_RECORDS = 10
SNAPSHOT_MAX = 10 ** 9
CLOSE = 'echo; read -r -p "Press Enter to close" _'
# $1 is this helper, the rest is the upgrade command. The snapshot and the upgrade share one sudo prompt.
SNAPSHOT_SCRIPT = r"""helper="$1"; shift
echo "Taking a snapshot of the system first, so this update can be undone."
number=$(sudo snapper -c root create --type single --cleanup-algorithm number --description "Before an update (Pentad)" --userdata pentad=update --print-number)
case "$number" in
  ''|*[!0-9]*)
    echo "Pentad could not take a snapshot, so this update could not be undone."
    printf "Update anyway? [y/N] "; read -r answer
    case "$answer" in y|Y|yes) ;; *) echo "Nothing was updated."; """ + CLOSE + """; exit 1 ;; esac ;;
  *) printf '{"operation": "record-snapshot", "number": %s}\\n' "$number" | python3 "$helper" >/dev/null ;;
esac
"$@"; status=$?; """ + CLOSE + """; exit $status"""
# $1 this helper, $2 the snapshot number, $3 1 when /boot is a partition of its own.
ROLLBACK_SCRIPT = r"""helper="$1"; number="$2"; boot="$3"
case "$number" in ''|*[!0-9]*) exit 64 ;; esac
echo "Going back to snapshot $number, taken before an update."
echo "Programs and system settings change back to how they were then."
echo "Your home folder and your files stay as they are."
printf "Go back now? [y/N] "; read -r answer
case "$answer" in y|Y|yes) ;; *) echo "Nothing was changed."; """ + CLOSE + """; exit 1 ;; esac
if ! sudo snapper -c root undochange "$number"..0; then
  echo; echo "Going back failed."; """ + CLOSE + """; exit 1
fi
if [ "$boot" = 1 ]; then
  kernels=$(cat /usr/lib/modules/*/pkgbase 2>/dev/null | sort -u)
  if [ -n "$kernels" ]; then
    echo "The boot partition is not in the snapshot, so the kernel is installed again to match."
    sudo pacman -S --noconfirm $kernels || echo "Installing the kernel failed. Before restarting, run: sudo pacman -S $kernels"
  fi
fi
printf '{"operation": "forget-snapshot", "number": %s}\\n' "$number" | python3 "$helper" >/dev/null
echo; echo "Done. Restart the computer to finish going back."
""" + CLOSE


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


def mount_table(path: str = MOUNTS) -> list[tuple[str, str]]:
    """(mount point, file system type) per line of /proc/self/mounts; later lines cover earlier ones."""
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError:
        return []
    table = []
    for line in lines:
        fields = line.split()
        if len(fields) >= 3:
            table.append((fields[1].replace("\\040", " "), fields[2]))
    return table


def mounted(table: list[tuple[str, str]], point: str) -> str:
    """The file system type mounted at point, or '' when nothing is mounted there."""
    found = ""
    for where, kind in table:
        if where == point:
            found = kind
    return found


def snapshot_support(table: list[tuple[str, str]] | None = None, config: str = SNAPPER_CONFIG,
                     stat=os.stat) -> str:
    """'' when update snapshots can be taken and undone here, otherwise why not."""
    if not shutil.which("snapper"):
        return "no-snapper"
    if not os.path.isfile(config):
        return "no-snapper-config"
    table = mount_table() if table is None else table
    if mounted(table, "/") != "btrfs":
        return "not-btrfs"
    # Going back changes every file in the root subvolume; a /home inside it would lose new files.
    try:
        if stat("/home").st_dev == stat("/").st_dev:
            return "home-in-snapshot"
    except OSError:
        return "home-in-snapshot"
    return ""


def snapshots_path(env=os.environ) -> Path:
    base = env.get("XDG_STATE_HOME") or os.path.join(env.get("HOME") or os.path.expanduser("~"), ".local/state")
    return Path(base) / "pentad" / "update-snapshots.json"


def read_snapshots(env=os.environ) -> list[dict]:
    try:
        data = json.loads(snapshots_path(env).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    items = data.get("snapshots") if isinstance(data, dict) else None
    result = []
    for item in items if isinstance(items, list) else []:
        number = item.get("number") if isinstance(item, dict) else None
        if not isinstance(number, int) or isinstance(number, bool) or not 0 < number < SNAPSHOT_MAX:
            continue
        try:
            date = datetime.fromisoformat(str(item.get("date")))
        except ValueError:
            continue
        result.append({"number": number, "date": (date if date.tzinfo else date.replace(tzinfo=timezone.utc)).isoformat()})
    return result


def write_snapshots(items: list[dict], env=os.environ) -> None:
    path = snapshots_path(env)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_text(json.dumps({"snapshots": items[-SNAPSHOT_RECORDS:]}) + "\n", encoding="utf-8")
    os.replace(temporary, path)


def snapshot_number(request: dict) -> int:
    number = request.get("number")
    if not isinstance(number, int) or isinstance(number, bool) or not 0 < number < SNAPSHOT_MAX:
        raise UpdatesError("invalid-request")
    return number


def latest_snapshot(env=os.environ, now: datetime | None = None) -> dict | None:
    floor = (now or datetime.now(timezone.utc)) - timedelta(days=SNAPSHOT_KEEP_DAYS)
    recent = [item for item in read_snapshots(env) if datetime.fromisoformat(item["date"]) >= floor]
    return max(recent, key=lambda item: item["date"]) if recent else None


def record_snapshot(request: dict, env=os.environ) -> dict:
    number = snapshot_number(request)
    items = [item for item in read_snapshots(env) if item["number"] != number]
    items.append({"number": number, "date": datetime.now(timezone.utc).isoformat()})
    write_snapshots(items, env)
    return {"ok": True, "number": number}


def forget_snapshot(request: dict, env=os.environ) -> dict:
    number = snapshot_number(request)
    write_snapshots([item for item in read_snapshots(env) if item["number"] != number], env)
    return {"ok": True, "number": number}


def rollback_state() -> dict:
    reason = snapshot_support()
    return {"supported": reason == "", "reason": reason, "snapshot": latest_snapshot() if reason == "" else None}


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
            "lastUpgrade": since.isoformat() if since else None, "upgrader": helper or "pacman",
            "rollback": rollback_state()}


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


def open_terminal(request: dict, inner: list[str]) -> None:
    command = terminal_command(str(request.get("terminal") or os.environ.get("TERMINAL", "")), inner)
    try:
        subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except OSError as error:
        raise UpdatesError("no-terminal") from error


def upgrade(request: dict) -> dict:
    helper = aur_helper()
    inner = [helper] if helper else ["sudo", "pacman", "-Syu"]
    snapshot = snapshot_support() == ""
    if snapshot:
        open_terminal(request, ["sh", "-c", SNAPSHOT_SCRIPT, "pentad-upgrade", os.path.abspath(__file__), *inner])
    else:
        # Keep the window open afterwards so the result stays readable.
        open_terminal(request, ["sh", "-c", '"$@"; status=$?; ' + CLOSE + '; exit $status', "pentad-upgrade", *inner])
    return {"ok": True, "command": inner, "snapshot": snapshot}


def rollback(request: dict) -> dict:
    number = snapshot_number(request)
    if snapshot_support() != "":
        raise UpdatesError("rollback-unavailable")
    latest = latest_snapshot()
    if latest is None or latest["number"] != number:
        raise UpdatesError("no-snapshot")
    table = mount_table()
    # Anything mounted on /boot is outside the root snapshot, the kernel images with it.
    boot = "1" if mounted(table, "/boot") else "0"
    open_terminal(request, ["sh", "-c", ROLLBACK_SCRIPT, "pentad-rollback", os.path.abspath(__file__), str(number), boot])
    return {"ok": True, "number": number}


def handle(request: dict) -> dict:
    operation = request.get("operation")
    if operation == "check":
        return check(request)
    if operation == "upgrade":
        return upgrade(request)
    if operation == "rollback":
        return rollback(request)
    if operation == "record-snapshot":
        return record_snapshot(request)
    if operation == "forget-snapshot":
        return forget_snapshot(request)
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
