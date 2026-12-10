#!/usr/bin/env python3
"""Whether Steam is downloading a game, for game mode (quickshell/services/GameMode.qml).

Prints one JSON object: {"steam": true|false, "downloading": [{"appid": "620", "title": "Portal 2",
"done": 1048576, "total": 4194304, "phase": "download"|"install"|"update", "art": "/…/library_600x900.jpg"}], "shaders": [{"appid": "620",
"title": "Portal 2"}]}. `steam` says whether the Steam client runs; the library is read only then. A
game counts while its app manifest says an update or download is running and not paused; `done` and
`total` are the bytes Steam has written to its manifest so far (it does so every few seconds), and
`shaders` lists the games whose Vulkan shaders Steam is processing (fossilize_replay). Nothing is
changed and nothing is fetched; without Steam the answer is {"steam": false, "downloading": [],
"shaders": []}. Also used by the island (quickshell/services/GameHub.qml).
"""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_sources import HOME, STEAM_ROOTS, STEAM_TOOLS, steam_art, vdf  # noqa: E402

# Steam's AppState StateFlags bits.
UPDATE_RUNNING = 256
UPDATE_PAUSED = 512
UPDATE_STARTED = 1024
DOWNLOADING = 1048576
STAGING = 2097152
COMMITTING = 4194304
BUSY = UPDATE_RUNNING | UPDATE_STARTED | DOWNLOADING | STAGING | COMMITTING
STEAM_NAMES = ('steam', 'steamwebhelper')
SHADER_PROCESS = 'fossilize_repla'  # comm is cut at 15 characters
SHADER_CACHE = re.compile(r'/shadercache/(\d{1,12})(?:/|$)')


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
            games.append(dict(appid=appid, title=title, art=art(appid), **progress(state, flags)))
    return games


def art(appid):
    """The game's cover (or its wide header) from Steam's library cache, or "" when there is none."""
    for name in STEAM_ROOTS:
        try:
            cache = (HOME / name).resolve(strict=True) / 'appcache' / 'librarycache'
        except OSError:
            continue
        if not cache.is_dir():
            continue
        wide, _icon, cover, _hero, _logo = steam_art(cache, appid)
        if cover or wide:
            return str(cover or wide)
    return ''


def number(state, key):
    value = str(state.get(key, ''))
    return int(value) if value.isdigit() else 0


def progress(state, flags):
    """How far the download (then the install, which Steam calls staging) is, in bytes."""
    download = (number(state, 'BytesDownloaded'), number(state, 'BytesToDownload'))
    stage = (number(state, 'BytesStaged'), number(state, 'BytesToStage'))
    if flags & STAGING and stage[1] and download[0] >= download[1]:
        done, total, phase = stage[0], stage[1], 'install'
    else:
        done, total = download
        phase = 'update' if flags & UPDATE_RUNNING and not flags & DOWNLOADING else 'download'
    return dict(done=min(done, total), total=total, phase=phase)


def titles():
    found = {}
    for library in libraries():
        try:
            manifests = sorted((library / 'steamapps').glob('appmanifest_*.acf'))[:4096]
        except OSError:
            continue
        for manifest in manifests:
            appid = manifest.stem.removeprefix('appmanifest_')
            if appid.isdigit() and appid not in found:
                found[appid] = manifest
    return found


def shaders(proc=Path('/proc'), manifests=None):
    """Games whose shaders Steam is processing now: fossilize_replay runs on their shader cache."""
    appids = []
    try:
        entries = list(proc.iterdir())
    except OSError:
        return []
    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            if (entry / 'comm').read_text(errors='replace').strip() != SHADER_PROCESS:
                continue
            command = (entry / 'cmdline').read_bytes().replace(b'\0', b' ').decode('utf-8', 'replace')
        except OSError:
            continue
        match = SHADER_CACHE.search(command)
        if match and match.group(1) not in appids:
            appids.append(match.group(1))
    if not appids:
        return []
    manifests = titles() if manifests is None else manifests
    games = []
    for appid in appids[:8]:
        title = ''
        try:
            if appid in manifests:
                title = str((vdf(manifests[appid].read_text(errors='replace')).get('AppState') or {}).get('name', '')).strip()
        except OSError:
            pass
        games.append(dict(appid=appid, title=title))
    return games


def main():
    running = steam_running()
    print(json.dumps(dict(steam=running, downloading=downloading() if running else [], shaders=shaders() if running else [])))
    return 0


if __name__ == '__main__':
    sys.exit(main())
