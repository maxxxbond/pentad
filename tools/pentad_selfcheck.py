#!/usr/bin/env python3
"""Facts for the shell's self-check (services/SelfCheck.qml). Changes nothing.

One JSON request line on stdin, one JSON reply line on stdout:

  {"operation": "check", "features": ["Screenshots", …], "keyboard": true,
   "folders": {"screenshots": "", "recordings": "", "clips": ""}}
  {"ok": true, "missing": {"Screenshots": [{"name": "grim", "packages": ["grim"]}]},
   "canInstall": true, "keyboard": {"kb_layout": "<hyprctl's JSON>", …},
   "folders": {"screenshots": {"reason": "readonly", "path": "/home/user/Pictures"}},
   "deadShell": {"name": "Noctalia", "path": "~/.config/hypr/config/binds.lua"}}

The features are the rows of `pentad doctor --features` (FEATURES in pentad_doctor.py), so both name the same
programs. `missing` holds only the features that lack something. With `keyboard`, the layout Hyprland
uses now is read through hyprctl.

`folders` are the places Pentad saves to; a value is the folder chosen in Settings, "" the usual one
(screenshots and recordings in Pictures/Pentad, clips in Videos/Clips). The reply holds only those
Pentad could not write to and why: a "file" in the way or a folder that is "readonly". A link that
leads nowhere is the person's own arrangement and is left out. Nothing is created to find out.

With `keyboard`, `deadShell` names another desktop shell that key bindings in the Hyprland config still
call although it does not run, and the first file with such a binding; it is left out when there is none.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # appended so stdlib wins
import pentad_doctor as doctor  # noqa: E402

FOLDERS = {"screenshots": ("PICTURES", "Pictures", "Pentad"), "recordings": ("PICTURES", "Pictures", "Pentad"),
           "clips": ("VIDEOS", "Videos", "Clips")}
# Desktop shells whose bindings only work while they run, by the words that call them.
OTHER_SHELLS = {"Noctalia": {"noctalia", "noctalia-shell"}, "DankMaterialShell": {"dms"}, "Caelestia": {"caelestia"},
                "HyprPanel": {"hyprpanel"}, "AGS": {"ags"}}
LAYOUT_KEYS = ("kb_layout", "kb_variant", "kb_options")


def missing_needs(feature: doctor.Feature, env) -> list[dict]:
    absent = [need for need in feature.needs if doctor.has(need, env, None) is False]
    if feature.any_of:  # one of them is enough, and the first is the one to suggest
        absent = absent[:1] if len(absent) == len(feature.needs) else []
    return [{"name": need.name, "packages": need.arch.split()} for need in absent]


def save_folder(name: str, chosen: str, env) -> Path:
    """The folder `name` is saved to, found the way the features themselves find it."""
    if chosen:
        return Path(chosen)
    key, fallback, inside = FOLDERS[name]
    home = Path(env.get("HOME", "/"))
    program = doctor.which("xdg-user-dir", env)
    reported = (doctor.run([program, key], env) or "").strip() if program else ""
    usable = reported.startswith("/") and Path(reported) != home
    return (Path(reported) if usable else home / fallback) / inside


def folder_problem(folder: Path) -> dict | None:
    """Why `folder` could not be created or written to, or None when it could."""
    place = folder
    while not os.path.lexists(place) and place != place.parent:
        place = place.parent
    if place.is_symlink() and not place.exists():
        return None  # The person's own link; where it leads is not for Pentad to judge.
    if not place.is_dir():
        return {"reason": "file", "path": str(place)}
    if not os.access(place, os.W_OK | os.X_OK):
        return {"reason": "readonly", "path": str(place)}
    return None


def check_folders(wanted: object, env) -> dict:
    problems = {}
    for name, chosen in (wanted.items() if isinstance(wanted, dict) else ()):
        if name not in FOLDERS or not isinstance(chosen, str) or (chosen and not chosen.startswith("/")) or "\0" in chosen:
            continue
        try:
            problem = folder_problem(save_folder(name, chosen, env))
        except OSError:
            continue
        if problem:
            problems[name] = problem
    return problems


def running_words(system_root: Path) -> set[str] | None:
    """The words the running processes are known by, or None when they cannot be listed."""
    words: set[str] = set()
    try:
        pids = [int(entry.name) for entry in (system_root / "proc").iterdir() if entry.name.isdigit()]
    except OSError:
        return None
    for pid in pids:
        words |= doctor.program_words(doctor.command_line(pid, system_root), doctor.read_proc(pid, "comm", system_root))
    return words


def freed_keys(lines: list[tuple[Path, int, str]]) -> set[tuple[str, ...]]:
    """The keys that the file `pentad setup` writes, and the shipped bindings it loads, take off other bindings."""
    keys = set()
    for path, _, line in lines:
        if path.name != "pentad.lua":
            continue
        keys.update(re.findall(r'^hl\.unbind\("([^"]+)"\)', line))
        loaded = re.match(r'dofile\("([^"]+)"\)', line)
        try:
            # The shipped file keeps its keys in one list, so every string in it will do.
            keys.update(re.findall(r'"([^"\n]+)"', Path(loaded.group(1)).read_text(encoding="utf-8")) if loaded else ())
        except (OSError, UnicodeDecodeError):
            continue
    return {doctor.normal_key(key) for key in keys}


def dead_shell(env, system_root: Path) -> dict | None:
    """Another shell that key bindings call although it does not run, and the first file with such a binding."""
    directory = doctor.hypr_directory(env)
    lines = doctor.config_lines(directory) if directory else []
    running = None
    keys = doctor.lua_bind_keys(lines)
    taken = freed_keys(lines)
    for name, words in OTHER_SHELLS.items():
        files = sorted({path for path, _, _ in lines})
        path = next((path for path in files
                     if any(doctor.normal_key(keys.get(place, "")) not in taken
                            for place in doctor.find_starts(words, [line for line in lines if line[0] == path])[2])), None)
        if path is None:
            continue
        if running is None:
            running = running_words(system_root)
        if running is not None and not words & running:
            return {"name": name, "path": doctor.shown_path(path, env)}
    return None


def check(request: dict, env=os.environ, system_root: Path = Path("/")) -> dict:
    wanted = request.get("features")
    if not isinstance(wanted, list) or any(not isinstance(label, str) for label in wanted):
        return {"ok": False, "reason": "invalid"}
    missing = {}
    for feature in doctor.FEATURES:
        if feature.label in wanted:
            needs = missing_needs(feature, env)
            if needs:
                missing[feature.label] = needs
    reply = {"ok": True, "missing": missing,
             "canInstall": all(doctor.which(name, env) for name in ("pacman", "pkexec")), "keyboard": {},
             "folders": check_folders(request.get("folders"), env)}
    hyprctl = doctor.which("hyprctl", env) if request.get("keyboard") is True else None
    if hyprctl:
        for key in LAYOUT_KEYS:
            output = doctor.run([hyprctl, "getoption", f"input:{key}", "-j"], env)
            if output is not None:
                reply["keyboard"][key] = output
        shell = dead_shell(env, system_root)
        if shell:
            reply["deadShell"] = shell
    return reply


def main(stdin=sys.stdin, stdout=sys.stdout, env=os.environ) -> int:
    try:
        request = json.loads(stdin.readline() or "{}")
    except json.JSONDecodeError:
        request = None
    valid = isinstance(request, dict) and request.get("operation") == "check"
    print(json.dumps(check(request, env) if valid else {"ok": False, "reason": "invalid"}), file=stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
