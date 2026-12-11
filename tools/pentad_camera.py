#!/usr/bin/env python3
"""Report which processes hold a camera device open, for the bar's privacy dots.

  pentad_camera.py watch     print {"holders": [{"pid", "binary", "name"}]} now and on every change
  pentad_camera.py once      print the report once and exit

Apps that open /dev/video* directly (V4L2) never show up in the PipeWire graph, so the shell asks this
helper. `watch` sleeps on inotify: it wakes only when a camera device is opened or closed, or when one
appears or goes away, then reads /proc for the processes holding it. Only the user's own processes
are visible, which is all the dots need. Without inotify or cameras it reports no holders and waits.
"""

from __future__ import annotations

import ctypes
import ctypes.util
import json
import os
import select
import struct
import sys
import time
from pathlib import Path

DEV = Path("/dev")
IN_OPEN = 0x00000020
IN_CLOSE_WRITE = 0x00000008
IN_CLOSE_NOWRITE = 0x00000010
IN_CREATE = 0x00000100
IN_DELETE = 0x00000200
IN_NONBLOCK = 0o4000
IN_CLOEXEC = 0o2000000
EVENT = struct.Struct("iIII")
SETTLE = 0.25  # seconds: an open, a probe and a close in a row give one report


def cameras() -> list[str]:
    try:
        return sorted(str(path) for path in DEV.glob("video*") if path.is_char_device())
    except OSError:
        return []


def holders(devices: list[str], proc: Path = Path("/proc")) -> list[dict]:
    """Processes with a file descriptor on one of `devices`, each once, sorted by pid."""
    wanted = set(devices)
    found = []
    if not wanted:
        return found
    try:
        entries = [entry for entry in proc.iterdir() if entry.name.isdigit()]
    except OSError:
        return found
    for entry in entries:
        try:
            fds = list((entry / "fd").iterdir())
        except OSError:
            continue  # another user's process, or gone
        held = False
        for fd in fds:
            try:
                if os.readlink(fd) in wanted:
                    held = True
                    break
            except OSError:
                continue
        if not held:
            continue
        try:
            name = (entry / "comm").read_text(encoding="utf-8", errors="replace").strip()
        except OSError:
            name = ""
        try:
            binary = os.path.basename(os.readlink(entry / "exe"))
        except OSError:
            binary = ""
        found.append({"pid": int(entry.name), "binary": binary[:100], "name": name[:100]})
    return sorted(found, key=lambda item: item["pid"])


def report(items: list[dict]) -> str:
    return json.dumps({"holders": items}, separators=(",", ":"))


class Inotify:
    def __init__(self):
        path = ctypes.util.find_library("c")
        self.libc = ctypes.CDLL(path, use_errno=True) if path else None
        self.fd = self.libc.inotify_init1(IN_NONBLOCK | IN_CLOEXEC) if self.libc else -1
        self.watches: dict[str, int] = {}

    def ok(self) -> bool:
        return self.fd >= 0

    def add(self, path: str, mask: int) -> None:
        handle = self.libc.inotify_add_watch(self.fd, path.encode(), mask)
        if handle >= 0:
            self.watches[path] = handle

    def sync(self, devices: list[str]) -> None:
        for path in [path for path in self.watches if path != str(DEV) and path not in devices]:
            self.libc.inotify_rm_watch(self.fd, self.watches.pop(path))
        for path in devices:
            if path not in self.watches:
                self.add(path, IN_OPEN | IN_CLOSE_WRITE | IN_CLOSE_NOWRITE)

    def drain(self) -> None:
        try:
            while os.read(self.fd, 4096):
                pass
        except (BlockingIOError, OSError):
            pass


def watch(out=sys.stdout) -> int:
    notify = Inotify()
    last = None

    def emit():
        nonlocal last
        line = report(holders(cameras()))
        if line != last:
            last = line
            out.write(line + "\n")
            out.flush()

    emit()
    if not notify.ok():
        # No inotify: stay quiet rather than poll; the dots then come from PipeWire alone.
        sys.stdin.read()
        return 0
    notify.add(str(DEV), IN_CREATE | IN_DELETE)
    notify.sync(cameras())
    while True:
        # stdin closes when the shell stops the helper; that ends the loop.
        ready, _, _ = select.select([notify.fd, sys.stdin], [], [])
        if sys.stdin in ready and not sys.stdin.buffer.read1(4096):
            return 0
        if notify.fd in ready:
            time.sleep(SETTLE)
            notify.drain()
            notify.sync(cameras())
            emit()


def main(argv: list[str]) -> int:
    mode = argv[1] if len(argv) > 1 else "once"
    if mode == "watch":
        try:
            return watch()
        except (BrokenPipeError, KeyboardInterrupt):
            return 0
    if mode == "once":
        print(report(holders(cameras())))
        return 0
    print(json.dumps({"ok": False, "reason": "unknown-operation"}))
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
