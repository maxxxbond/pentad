#!/usr/bin/env python3
"""Tell apps whether Pentad is light or dark: `pentad_appearance.py dark|light`.

Sets org.gnome.desktop.interface color-scheme, which GTK 4 and libadwaita apps, Qt 6 apps through the
desktop portal, Firefox and Chromium follow. GTK 3 apps only follow gtk-theme, so that is switched too,
but only between two variants of the same theme that are both installed (Adwaita and Adwaita-dark, or
Foo and Foo-dark); any other theme the user picked stays as it is. Nothing is written when the values
already match, and success requires readback. The shell optionally supplies its parent PID. A private
session lock prevents overlapping writes across helper restarts. Prints one JSON line with the verified
GNOME-interface scope, requested appearance, changed keys and a fixed reason on failure.
"""

from __future__ import annotations

import fcntl
import json
import os
import stat
import time
import shutil
import subprocess
import sys
from pathlib import Path

SCHEMA = "org.gnome.desktop.interface"
DARK_SUFFIXES = ("-dark", "-Dark")
TIMEOUT = 5
LOCK_WAIT = 8.0
LOCK_NAME = "pentad-app-appearance.lock"


def theme_dirs(env) -> list[Path]:
    home = Path(env.get("HOME") or Path.home())
    data_home = Path(env.get("XDG_DATA_HOME") or home / ".local/share")
    data_dirs = [Path(item) for item in (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if item]
    return [home / ".themes", data_home / "themes"] + [item / "themes" for item in data_dirs]


def installed_themes(env) -> set[str]:
    """GTK 3 themes on this system: folders with a gtk-3.0 directory, plus the built-in Adwaita pair."""
    names = {"Adwaita", "Adwaita-dark"}
    for directory in theme_dirs(env):
        try:
            for entry in directory.iterdir():
                if (entry / "gtk-3.0").is_dir():
                    names.add(entry.name)
        except OSError:
            continue
    return names


def gtk_theme_for(current: str, appearance: str, available: set[str]) -> str:
    """The variant of `current` for `appearance`, or `current` when it has no such installed variant."""
    base = next((current[: -len(suffix)] for suffix in DARK_SUFFIXES if current.endswith(suffix)), None)
    if appearance == "light":
        return base if base and base in available else current
    if base is not None:
        return current
    return next((current + suffix for suffix in DARK_SUFFIXES if current + suffix in available), current)


def unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] == "'":
        return value[1:-1]
    return value


class Settings:
    """gsettings for one schema; replaceable in tests."""

    def __init__(self, program: str, lock_fd: int = -1, parent_pid: int | None = None):
        self.program = program
        self.lock_fd = lock_fd
        self.parent_pid = parent_pid

    def run(self, args):
        # If the shell has exited, its superseded helper cannot start another write. The lock
        # descriptor is inherited by the short-lived gsettings child so a killed helper cannot
        # release the lane until any already dispatched write has itself finished.
        if self.parent_pid is not None and os.getppid() != self.parent_pid:
            raise InterruptedError("parent exited")
        inherited = (self.lock_fd,) if self.lock_fd >= 0 else ()
        return subprocess.run([self.program, *args], capture_output=True, text=True, timeout=TIMEOUT, pass_fds=inherited)

    def get(self, key: str) -> str | None:
        result = self.run(["get", SCHEMA, key])
        return unquote(result.stdout) if result.returncode == 0 else None

    def set(self, key: str, value: str) -> bool:
        result = self.run(["set", SCHEMA, key, value])
        return result.returncode == 0

    def scheme_values(self) -> set[str] | None:
        result = self.run(["range", SCHEMA, "color-scheme"])
        lines = result.stdout.splitlines()
        if result.returncode != 0 or not lines or lines[0].strip() != "enum":
            return None
        values = set()
        for line in lines[1:]:
            value = line.strip()
            if not value:
                continue
            # gsettings prints an enum as singly quoted strings, never infer support from
            # a partial or malformed listing (for example a warning mixed into stdout).
            if len(value) < 3 or value[0] != "'" or value[-1] != "'":
                return None
            name = value[1:-1]
            if not name or any(ch not in "abcdefghijklmnopqrstuvwxyz-" for ch in name) or name in values:
                return None
            values.add(name)
        return values if {"default", "prefer-dark"}.issubset(values) else None


def apply(appearance: str, settings, available: set[str]) -> dict:
    changed = []
    scheme = "prefer-dark" if appearance == "dark" else "prefer-light"
    current_scheme = settings.get("color-scheme")
    if current_scheme is None:
        return {"ok": False, "changed": changed, "reason": "no-schema"}
    # Modern schemas support an explicit prefer-light. A default/no-preference value is not it.
    # Only a successfully read legacy enum may authorize the best-effort default fallback; a
    # refused write or an unreadable enum is never evidence of old schema support.
    legacy_default = False
    if appearance == "light" and current_scheme != scheme:
        values = settings.scheme_values()
        if values is not None and scheme not in values and "default" in values:
            scheme = "default"
            legacy_default = True
    if current_scheme != scheme:
        if not settings.set("color-scheme", scheme):
            return {"ok": False, "changed": changed, "reason": "refused"}
        changed.append("color-scheme")
    # A successful command is not confirmation until the desktop setting reads back.
    if settings.get("color-scheme") != scheme:
        return {"ok": False, "changed": changed, "reason": "readback"}
    current_theme = settings.get("gtk-theme")
    if current_theme:
        wanted = gtk_theme_for(current_theme, appearance, available)
        if wanted != current_theme:
            if not settings.set("gtk-theme", wanted):
                return {"ok": False, "changed": changed, "reason": "refused-gtk"}
            changed.append("gtk-theme")
            if settings.get("gtk-theme") != wanted:
                return {"ok": False, "changed": changed, "reason": "readback"}
    if settings.get("color-scheme") != scheme:
        return {"ok": False, "changed": changed, "reason": "readback"}
    if legacy_default:
        return {"ok": False, "changed": changed, "reason": "legacy-default"}
    return {"ok": True, "changed": changed, "reason": ""}


def acquire_lock(env, parent_pid, wait=LOCK_WAIT):
    """Return a user-owned private session lock fd or a fixed failure reason. Never unlink it."""
    runtime = env.get("XDG_RUNTIME_DIR", "")
    if not runtime or not os.path.isabs(runtime):
        return -1, "unsafe-runtime"
    directory = fd = -1
    try:
        directory = os.open(runtime, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        info = os.fstat(directory)
        if info.st_uid != os.getuid() or info.st_mode & 0o077:
            return -1, "unsafe-runtime"
        fd = os.open(LOCK_NAME, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC,
                     0o600, dir_fd=directory)
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1 or info.st_mode & 0o077:
            return -1, "unsafe-runtime"
        until = time.monotonic() + wait
        while True:
            if parent_pid is not None and os.getppid() != parent_pid:
                return -1, "cancelled"
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                result = fd
                fd = -1
                return result, ""
            except BlockingIOError:
                if time.monotonic() >= until:
                    return -1, "busy"
                time.sleep(0.1)
    except OSError:
        return -1, "unsafe-runtime"
    finally:
        if fd >= 0:
            os.close(fd)
        if directory >= 0:
            os.close(directory)


def main(argv: list[str], env=os.environ) -> int:
    if len(argv) not in (2, 4) or argv[1] not in ("dark", "light") or (len(argv) == 4 and
            (argv[2] != "--parent-pid" or not argv[3].isdigit() or len(argv[3]) > 12 or int(argv[3]) <= 1)):
        print("usage: pentad_appearance.py dark|light [--parent-pid PID]", file=sys.stderr)
        return 2
    appearance = argv[1]
    parent_pid = int(argv[3]) if len(argv) == 4 else None
    program = shutil.which("gsettings", path=env.get("PATH"))
    result = {"ok": False, "changed": [], "reason": "missing"}
    if parent_pid is not None and os.getppid() != parent_pid:
        result["reason"] = "cancelled"
    elif program:
        fd, reason = acquire_lock(env, parent_pid)
        if fd < 0:
            result["reason"] = reason
        else:
            try:
                result = apply(appearance, Settings(program, fd, parent_pid), installed_themes(env))
            except InterruptedError:
                result = {"ok": False, "changed": [], "reason": "cancelled"}
            except (OSError, subprocess.SubprocessError):
                result = {"ok": False, "changed": [], "reason": "failed"}
            finally:
                # Close, not LOCK_UN: an inherited fd keeps any dispatched child in the lane.
                os.close(fd)
    print(json.dumps({**result, "appearance": appearance, "scope": "gnome-interface", "verified": result["ok"]}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
