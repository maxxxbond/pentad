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


def steam_processes(proc):
    """Read each process name once and inspect cmdline only for shader workers."""
    running, workers = False, []
    try:
        for entry in proc.iterdir():
            if not entry.name.isdigit():
                continue
            try:
                name = (entry / 'comm').read_text(errors='replace').strip()
            except OSError:
                continue  # The process can exit between listing and reading it.
            if name in STEAM_NAMES:
                running = True
            elif name == SHADER_PROCESS:
                workers.append(entry)
    except OSError:
        return False, []
    if not running:
        return False, []
    appids = []
    for worker in workers:
        try:
            command = (worker / 'cmdline').read_bytes().replace(b'\0', b' ').decode('utf-8', 'replace')
        except OSError:
            continue
        match = SHADER_CACHE.search(command)
        if match and match.group(1) not in appids:
            appids.append(match.group(1))
            if len(appids) == 8:
                break
    return True, appids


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
        entries = folders.get('libraryfolders')
        for entry in entries.values() if isinstance(entries, dict) else ():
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


def library_activity(shader_appids):
    """Use the same manifest snapshot for download progress and shader titles."""
    games, shader_titles = [], dict.fromkeys(shader_appids)
    for library in libraries():
        try:
            manifests = sorted((library / 'steamapps').glob('appmanifest_*.acf'))[:4096]
        except OSError:
            continue
        for manifest in manifests:
            try:
                state = vdf(manifest.read_text(errors='replace')).get('AppState')
            except OSError:
                state = None
            if not isinstance(state, dict):
                state = {}
            title = str(state.get('name', '')).strip()
            if shader_titles:
                manifest_id = manifest.stem.removeprefix('appmanifest_')
                # Keep the first library's answer, including a missing or unreadable title.
                if manifest_id in shader_titles and shader_titles[manifest_id] is None:
                    shader_titles[manifest_id] = title
            appid, flags = str(state.get('appid', '')), number(state, 'StateFlags')
            if not appid.isdigit() or STEAM_TOOLS.match(title) or flags & UPDATE_PAUSED or not flags & BUSY:
                continue
            games.append(dict(appid=appid, title=title, art=art(appid), **progress(state, flags)))
    return games, [dict(appid=appid, title=title or '') for appid, title in shader_titles.items()]


def art(appid):
    """The game's cover (or its wide header) from Steam's library cache, or "" when there is none."""
    for name in STEAM_ROOTS:
        try:
            cache = (HOME / name).resolve(strict=True) / 'appcache' / 'librarycache'
        except OSError:
            continue
        if not cache.is_dir():
            continue
        wide, _icon, cover, _hero, _logo = steam_art(cache, appid, cover_or_wide_only=True)
        if cover or wide:
            return str(cover or wide)
    return ''


def number(state, key):
    value = str(state.get(key, ''))
    try:
        return int(value) if value.isdecimal() else 0
    except ValueError:
        return 0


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


def main(proc=Path('/proc')):
    running, shader_appids = steam_processes(proc)
    downloads, shaders = library_activity(shader_appids) if running else ([], [])
    print(json.dumps(dict(steam=running, downloading=downloads, shaders=shaders)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
