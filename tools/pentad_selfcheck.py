#!/usr/bin/env python3
"""Facts for the shell's self-check (services/SelfCheck.qml). Changes nothing.

One JSON request line on stdin, one JSON reply line on stdout:

  {"operation": "check", "features": ["Screenshots", …], "keyboard": true,
   "folders": {"screenshots": "", "recordings": "", "clips": ""}}
  {"ok": true, "missing": {"Screenshots": [{"name": "grim", "packages": ["grim"]}]},
   "canInstall": true, "keyboard": {"kb_layout": "<hyprctl's JSON>", …},
   "folders": {"screenshots": {"reason": "link", "path": "/home/user/Pictures", "target": "/media/usb/Pictures"}}}

The features are the rows of `pentad doctor` (FEATURES in pentad_doctor.py), so both name the same
programs. `missing` holds only the features that lack something. With `keyboard`, the layout Hyprland
uses now is read through hyprctl.

`folders` are the places Pentad saves to; a value is the folder chosen in Settings, "" the usual one
(screenshots and recordings in Pictures/Pentad, clips in Videos/Clips). The reply holds only those
Pentad could not write to and why: a "link" to a place that is not there (a disk that is not
connected), a "file" in the way, or a folder that is "readonly". Nothing is created to find out.
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # appended so stdlib wins
import pentad_doctor as doctor  # noqa: E402

FOLDERS = {"screenshots": ("PICTURES", "Pictures", "Pentad"), "recordings": ("PICTURES", "Pictures", "Pentad"),
           "clips": ("VIDEOS", "Videos", "Clips")}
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
        return {"reason": "link", "path": str(place), "target": os.path.realpath(place)}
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


def check(request: dict, env=os.environ) -> dict:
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
