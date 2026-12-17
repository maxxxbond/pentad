#!/usr/bin/env python3
"""Remember which apps were open on which workspace, for Pentad's session restore.

  save    {"operation": "save"}
  load    {"operation": "load", "once": false}
  clear   {"operation": "clear"}

One JSON request line on stdin, one JSON reply line on stdout (the operation may also be argv[1]).

`save` reads `hyprctl -j clients` and, for each process that owns windows, the command line that
started it (/proc/<pid>/cmdline; `flatpak run <id>` for Flatpak apps). Windows on special workspaces,
Pentad and Quickshell themselves, and processes without a readable command line are left out. A save
with no windows keeps the previous file, so a session that is closing down does not erase it. The file
is $XDG_STATE_HOME/pentad/session.json.

`load` replies {"ok": true, "savedAt": ISO, "apps": [{"command": [argv], "class": str,
"workspaces": [str, ...]}]}: one entry per process, with the workspace of each of its windows in order.
Pentad starts each command and moves the new windows to those workspaces. Nothing is started here.
With "once", only the first load of a login answers with the apps: a marker in $XDG_RUNTIME_DIR, named
after the Hyprland instance, makes later ones reply {"apps": [], "offered": true}, so restarting the
shell on an empty desktop does not offer or reopen the session again.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

TIMEOUT = 5
MAX_APPS = 64
MAX_ARGS = 64
MAX_ARG = 4096
SKIP = re.compile(r"(^|/)(quickshell|qs|pentad)$")
WORKSPACE = re.compile(r"^[A-Za-z0-9_.:+ -]{1,64}$")
DESKTOP_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,176}\.desktop")
WORK_SET_LIMIT = 16
FLATPAK_ID = re.compile(r"^[A-Za-z][\w-]*(\.[\w-]+)+$")


class SessionError(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def state_file() -> Path:
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local/state")
    return Path(base) / "pentad/session.json"


def offered_marker() -> Path | None:
    """The file that says this login was already offered its session, or None without a runtime directory."""
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime:
        return None
    instance = re.sub(r"[^A-Za-z0-9_.-]", "_", os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", ""))[:128]
    return Path(runtime) / f"pentad-session-{instance or 'login'}.offered"


def first_load() -> bool:
    """True once per login; creating the marker is what claims it."""
    marker = offered_marker()
    if marker is None:
        return True
    try:
        os.close(os.open(marker, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600))
    except FileExistsError:
        return False
    except OSError:
        return True
    return True


def clients() -> list[dict]:
    try:
        done = subprocess.run(["hyprctl", "-j", "clients"], capture_output=True, text=True, timeout=TIMEOUT, check=False)
    except FileNotFoundError as error:
        raise SessionError("unavailable") from error
    except subprocess.TimeoutExpired as error:
        raise SessionError("timeout") from error
    if done.returncode != 0:
        raise SessionError("unavailable")
    try:
        rows = json.loads(done.stdout)
    except json.JSONDecodeError as error:
        raise SessionError("io") from error
    return rows if isinstance(rows, list) else []


def process_command(pid: int, proc: Path = Path("/proc")) -> list[str] | None:
    """The argv that can start this process again, or None."""
    try:
        environ = (proc / str(pid) / "environ").read_bytes().split(b"\0")
    except OSError:
        environ = []
    for item in environ:
        if item.startswith(b"FLATPAK_ID="):
            app = item[len(b"FLATPAK_ID="):].decode("utf-8", "replace")
            return ["flatpak", "run", app] if FLATPAK_ID.match(app) else None
    try:
        raw = (proc / str(pid) / "cmdline").read_bytes()
    except OSError:
        return None
    argv = [part.decode("utf-8", "replace") for part in raw.split(b"\0") if part]
    if not argv or len(argv) > MAX_ARGS or any(len(part) > MAX_ARG for part in argv):
        return None
    if SKIP.search(argv[0]) or (len(argv) > 1 and os.path.basename(argv[0]).startswith("python") and "pentad" in argv[1]):
        return None
    return argv


def snapshot(rows: list[dict], command_for=None) -> list[dict]:
    command_for = command_for or process_command
    apps: dict[int, dict] = {}
    order: list[int] = []
    for row in rows:
        if not isinstance(row, dict) or row.get("mapped") is False:
            continue
        pid = row.get("pid")
        workspace = row.get("workspace") if isinstance(row.get("workspace"), dict) else {}
        workspace_id = workspace.get("id")
        name = str(workspace.get("name") or workspace_id or "")
        # Special workspaces (scratchpads) have negative ids; their windows are not restored.
        if not isinstance(pid, int) or pid <= 1 or not isinstance(workspace_id, int) or workspace_id <= 0:
            continue
        if pid not in apps:
            command = command_for(pid)
            if command is None:
                continue
            apps[pid] = {"command": command, "class": str(row.get("class") or row.get("initialClass") or ""),
                         "workspaces": []}
            order.append(pid)
        apps[pid]["workspaces"].append(name if WORKSPACE.match(name) else str(workspace_id))
    return [apps[pid] for pid in order][:MAX_APPS]


def write(apps: list[dict], path: Path) -> None:
    document = {"version": 1, "savedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"), "apps": apps}
    write_document(document, path)


def write_document(document: dict, path: Path) -> None:
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        handle, temporary = tempfile.mkstemp(dir=path.parent, prefix=".session-", suffix=".json")
    except OSError as error:
        raise SessionError("io") from error
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as out:
            json.dump(document, out, indent=1)
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    except OSError as error:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise SessionError("io") from error


def clean(apps: object) -> list[dict]:
    result = []
    for item in apps if isinstance(apps, list) else []:
        if not isinstance(item, dict):
            continue
        command = item.get("command")
        workspaces = item.get("workspaces")
        if (not isinstance(command, list) or not command or len(command) > MAX_ARGS
                or not all(isinstance(part, str) and 0 < len(part) <= MAX_ARG for part in command)):
            continue
        spaces = [space for space in workspaces if isinstance(space, str) and WORKSPACE.match(space)] \
            if isinstance(workspaces, list) else []
        if not spaces:
            continue
        result.append({"command": command, "class": str(item.get("class") or "")[:128], "workspaces": spaces[:32]})
    return result[:MAX_APPS]


def save(path: Path) -> dict:
    apps = snapshot(clients())
    if apps:
        write(apps, path)
    return {"ok": True, "count": len(apps), "kept": not apps}


def load(path: Path, once: bool = False) -> dict:
    if once and not first_load():
        return {"ok": True, "savedAt": None, "apps": [], "offered": True}
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {"ok": True, "savedAt": None, "apps": []}
    except (OSError, ValueError) as error:
        raise SessionError("io") from error
    if not isinstance(document, dict) or document.get("version") != 1:
        raise SessionError("invalid")
    saved = document.get("savedAt") if isinstance(document.get("savedAt"), str) else None
    return {"ok": True, "savedAt": saved, "apps": clean(document.get("apps"))}


def clear(path: Path) -> dict:
    try:
        path.unlink()
    except FileNotFoundError:
        pass
    except OSError as error:
        raise SessionError("io") from error
    return {"ok": True}


def work_set_entries(entries: object) -> list[dict]:
    """Only installed desktop IDs and numeric workspace IDs belong in this document."""
    if not isinstance(entries, list) or not 1 <= len(entries) <= WORK_SET_LIMIT:
        raise SessionError("invalid")
    result, seen = [], set()
    for entry in entries:
        if not isinstance(entry, dict):
            raise SessionError("invalid")
        desktop_id = entry.get("desktopId")
        space = entry.get("workspace")
        if (not isinstance(desktop_id, str) or not DESKTOP_ID.fullmatch(desktop_id) or desktop_id in seen
                or not isinstance(space, str) or not re.fullmatch(r"[1-9][0-9]{0,9}", space)
                or int(space) > 2147483647):
            raise SessionError("invalid")
        seen.add(desktop_id)
        result.append({"desktopId": desktop_id, "workspace": space})
    return result


def read_work_set(path: Path) -> dict:
    try:
        # Keep a malformed or enormous file from stalling the Board.
        with path.open(encoding="utf-8") as source:
            raw = source.read(16385)
        if len(raw) > 16384:
            raise SessionError("invalid")
        data = json.loads(raw)
    except FileNotFoundError:
        return {"ok": True, "entries": []}
    except (OSError, ValueError) as error:
        raise SessionError("io") from error
    if not isinstance(data, dict) or data.get("version") != 1:
        raise SessionError("invalid")
    return {"ok": True, "entries": work_set_entries(data.get("entries"))}


def save_work_set(path: Path, entries: object) -> dict:
    items = work_set_entries(entries)
    # Use the same private atomic writer as session restore, without touching session.json.
    write_document({"version": 1, "entries": items}, path)
    return {"ok": True, "count": len(items)}


def handle(request: dict) -> dict:
    operation = request.get("operation")
    path = state_file()
    if operation == "work-set-load":
        return read_work_set(path.with_name("work-set.json"))
    if operation == "work-set-save":
        return save_work_set(path.with_name("work-set.json"), request.get("entries"))
    if operation == "save":
        return save(path)
    if operation == "load":
        return load(path, request.get("once") is True)
    if operation == "clear":
        return clear(path)
    raise SessionError("unknown-operation")


def main(argv: list[str]) -> int:
    try:
        line = sys.stdin.readline()
        request = json.loads(line) if line.strip() else {}
        if not isinstance(request, dict):
            raise SessionError("invalid-request")
        if len(argv) > 1 and "operation" not in request:
            request["operation"] = argv[1]
        reply = handle(request)
    except SessionError as error:
        reply = {"ok": False, "reason": error.reason}
    except json.JSONDecodeError:
        reply = {"ok": False, "reason": "invalid-request"}
    sys.stdout.write(json.dumps(reply) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
