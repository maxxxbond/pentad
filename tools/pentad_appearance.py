#!/usr/bin/env python3
"""Tell apps whether Pentad is light or dark: `pentad_appearance.py dark|light`.

Sets org.gnome.desktop.interface color-scheme, which GTK 4 and libadwaita apps, Qt 6 apps through the
desktop portal, Firefox and Chromium follow. GTK 3 apps only follow gtk-theme, so that is switched too,
but only between two variants of the same theme that are both installed (Adwaita and Adwaita-dark, or
Foo and Foo-dark); any other theme the user picked stays as it is. Nothing is written when the values
already match. Prints one JSON line: {"ok": bool, "changed": [keys], "reason": str}.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

SCHEMA = "org.gnome.desktop.interface"
DARK_SUFFIXES = ("-dark", "-Dark")
TIMEOUT = 5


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

    def __init__(self, program: str):
        self.program = program

    def get(self, key: str) -> str | None:
        result = subprocess.run([self.program, "get", SCHEMA, key], capture_output=True, text=True, timeout=TIMEOUT)
        return unquote(result.stdout) if result.returncode == 0 else None

    def set(self, key: str, value: str) -> bool:
        result = subprocess.run([self.program, "set", SCHEMA, key, value], capture_output=True, text=True, timeout=TIMEOUT)
        return result.returncode == 0


def apply(appearance: str, settings, available: set[str]) -> dict:
    changed = []
    scheme = "prefer-dark" if appearance == "dark" else "prefer-light"
    current_scheme = settings.get("color-scheme")
    if current_scheme is None:
        return {"ok": False, "changed": changed, "reason": "no-schema"}
    if current_scheme != scheme and not (appearance == "light" and current_scheme == "default"):
        # Schemas older than GNOME 47 have no prefer-light; "default" means light there.
        if settings.set("color-scheme", scheme) or (appearance == "light" and settings.set("color-scheme", "default")):
            changed.append("color-scheme")
        else:
            return {"ok": False, "changed": changed, "reason": "refused"}
    current_theme = settings.get("gtk-theme")
    if current_theme:
        wanted = gtk_theme_for(current_theme, appearance, available)
        if wanted != current_theme and settings.set("gtk-theme", wanted):
            changed.append("gtk-theme")
    return {"ok": True, "changed": changed, "reason": ""}


def main(argv: list[str], env=os.environ) -> int:
    if len(argv) != 2 or argv[1] not in ("dark", "light"):
        print("usage: pentad_appearance.py dark|light", file=sys.stderr)
        return 2
    program = shutil.which("gsettings", path=env.get("PATH"))
    if not program:
        print(json.dumps({"ok": False, "changed": [], "reason": "missing"}))
        return 0
    try:
        result = apply(argv[1], Settings(program), installed_themes(env))
    except (OSError, subprocess.SubprocessError):
        result = {"ok": False, "changed": [], "reason": "failed"}
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
