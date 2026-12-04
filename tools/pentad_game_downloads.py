#!/usr/bin/env python3
"""Whether Steam is downloading a game, for game mode (quickshell/services/GameMode.qml).

Prints one JSON object: {"steam": true|false, "downloading": [{"appid": "620", "title": "Portal 2"}]}.
`steam` says whether the Steam client runs; the library is read only then. A game counts while its
app manifest says an update or download is running and not paused. Nothing is changed and nothing is
fetched; without Steam the answer is {"steam": false, "downloading": []}.
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_sources import HOME, STEAM_ROOTS, STEAM_TOOLS, vdf  # noqa: E402

# Steam's AppState StateFlags bits.
UPDATE_RUNNING = 256
UPDATE_PAUSED = 512
UPDATE_STARTED = 1024
DOWNLOADING = 1048576
STAGING = 2097152
COMMITTING = 4194304
BUSY = UPDATE_RUNNING | UPDATE_STARTED | DOWNLOADING | STAGING | COMMITTING
STEAM_NAMES = ('steam', 'steamwebhelper')


def steam_running(proc=Path('/proc')):
    try:
        entries = list(proc.iterdir())
    except OSError:
        return False
    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            if (entry / 'comm').read_text(errors='replace').strip() in STEAM_NAMES:
                return True
        except OSError:
            continue
    return False


def libraries():
    seen_roots, found = set(), []
    for name in STEAM_ROOTS:
        try:
            real = (HOME / name).resolve(strict=True)
        except OSError:
            continue
        if real in seen_roots:
            continue
        seen_roots.add(real)
        found.append(real)
        listing = real / 'steamapps' / 'libraryfolders.vdf'
        try:
            folders = vdf(listing.read_text(errors='replace')) if listing.is_file() else {}
        except OSError:
            folders = {}
        for entry in (folders.get('libraryfolders') or {}).values():
            if isinstance(entry, dict) and isinstance(entry.get('path'), str) and entry['path'].startswith('/'):
                found.append(Path(entry['path']))
    unique, seen = [], set()
    for library in found[:32]:
        try:
            library = library.resolve(strict=True)
        except OSError:
            continue
        if library not in seen:
            seen.add(library)
            unique.append(library)
    return unique


def downloading():
    games = []
    for library in libraries():
        try:
            manifests = sorted((library / 'steamapps').glob('appmanifest_*.acf'))[:4096]
        except OSError:
            continue
        for manifest in manifests:
            try:
                state = vdf(manifest.read_text(errors='replace')).get('AppState') or {}
            except OSError:
                continue
            appid, title = str(state.get('appid', '')), str(state.get('name', '')).strip()
            flags = int(state['StateFlags']) if str(state.get('StateFlags', '')).isdigit() else 0
            if not appid.isdigit() or STEAM_TOOLS.match(title) or flags & UPDATE_PAUSED or not flags & BUSY:
                continue
            games.append(dict(appid=appid, title=title))
    return games


def main():
    running = steam_running()
    print(json.dumps(dict(steam=running, downloading=downloading() if running else [])))
    return 0


if __name__ == '__main__':
    sys.exit(main())
