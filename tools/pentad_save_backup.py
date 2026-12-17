#!/usr/bin/env python3
"""Back up a Steam game's saves before an update can touch them.

  pentad_save_backup.py backup APPID --reason update|proton|manual
  pentad_save_backup.py list APPID
  pentad_save_backup.py before-start APPID [TOOL_DIR]

`backup` packs what holds a game's saves into
~/.local/share/pentad/save-backups/<appid>/<date>_<reason>.tar.gz and keeps the newest KEEP per game:
Steam's own copies of cloud saves (userdata/<user>/<appid>) and, for a game run through Proton, the
Windows user folder of its prefix (compatdata/<appid>/pfx/drive_c/users/steamuser) without caches,
temporary files, links and single files over FILE_LIMIT. It prints one JSON line:
{"ok": true, "path", "bytes", "files"} or {"ok": false, "reason"}: no-saves (nothing to keep),
too-big (more than TOTAL_LIMIT) or failed. Nothing is ever restored or deleted
outside the backup folder; restoring is unpacking an archive by hand.

`list` prints the backups of a game, newest first: [{"path", "when" (unix ms), "reason", "bytes"}].
`before-start APPID [TOOL_DIR]` is what tools/pentad_play.py does as a game starts: when its build
(app manifest buildid) or its Proton (TOOL_DIR's `version` file) differs from the last start Pentad
saw (~/.local/state/pentad/game-starts.json), the saves are backed up first, because a new build or a
new Proton (which upgrades the prefix) may change them on this start. Prints the backup's JSON, or
{"ok": false, "reason": "unchanged"}.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tarfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_sources import HOME, STEAM_ROOTS, vdf  # noqa: E402

KEEP = 5
FILE_LIMIT = 256 * 1024 * 1024
TOTAL_LIMIT = 2 * 1024 * 1024 * 1024
REASONS = ('update', 'proton', 'manual')
APPID = re.compile(r'^\d{1,12}$')
NAME = re.compile(r'^(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})_(update|proton|manual)\.tar\.gz$')
# Folders inside a prefix that hold no saves, by name (compared in lower case).
SKIP_DIRS = {'temp', 'tmp', 'cache', 'caches', 'shadercache', 'gpucache', 'd3dscache', 'nvidia', 'amd',
             'webcache', 'code cache', 'crashdumps', 'crashes', 'logs', 'inetcache', 'microsoft', 'packages'}


def say(value) -> None:
    sys.stdout.write(json.dumps(value) + '\n')


def backup_root() -> Path:
    data = os.environ.get('XDG_DATA_HOME') or str(HOME / '.local' / 'share')
    return Path(data) / 'pentad' / 'save-backups'


def steam_roots() -> list[Path]:
    roots, seen = [], set()
    for name in STEAM_ROOTS:
        try:
            real = (HOME / name).resolve(strict=True)
        except OSError:
            continue
        if real not in seen:
            seen.add(real)
            roots.append(real)
    return roots


def libraries(roots: list[Path]) -> list[Path]:
    found = list(roots)
    for root in roots:
        try:
            folders = vdf((root / 'steamapps' / 'libraryfolders.vdf').read_text(errors='replace'))
        except OSError:
            continue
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


def save_places(appid: str, roots: list[Path] | None = None) -> list[tuple[Path, str]]:
    """(folder, name in the archive) for every place that may hold the game's saves."""
    roots = steam_roots() if roots is None else roots
    places = []
    for root in roots:
        try:
            users = sorted(path for path in (root / 'userdata').iterdir() if path.name.isdigit())
        except OSError:
            users = []
        for user in users:
            folder = user / appid
            if folder.is_dir() and not folder.is_symlink():
                places.append((folder, f'steam-userdata/{user.name}'))
    for library in libraries(roots):
        folder = library / 'steamapps' / 'compatdata' / appid / 'pfx' / 'drive_c' / 'users' / 'steamuser'
        if folder.is_dir() and not folder.is_symlink():
            places.append((folder, 'proton-steamuser'))
            break
    return places


def files_of(folder: Path):
    """(path, size) of the files worth keeping under `folder`."""
    for current, dirs, names in os.walk(folder, followlinks=False):
        dirs[:] = [name for name in dirs if name.lower() not in SKIP_DIRS and not (Path(current) / name).is_symlink()]
        for name in names:
            path = Path(current) / name
            try:
                if path.is_symlink() or not path.is_file():
                    continue
                size = path.stat().st_size
            except OSError:
                continue
            if size <= FILE_LIMIT:
                yield path, size


def backups(appid: str, root: Path | None = None) -> list[dict]:
    folder = (root or backup_root()) / appid
    found = []
    try:
        entries = list(folder.iterdir())
    except OSError:
        return []
    for entry in entries:
        match = NAME.match(entry.name)
        if not match or not entry.is_file():
            continue
        when = time.mktime(time.strptime(match.group(1), '%Y-%m-%d_%H-%M-%S'))
        found.append({'path': str(entry), 'when': int(when * 1000), 'reason': match.group(2), 'bytes': entry.stat().st_size})
    return sorted(found, key=lambda item: item['when'], reverse=True)


def backup(appid: str, reason: str, roots: list[Path] | None = None, root: Path | None = None, now: float | None = None) -> dict:
    now = time.time() if now is None else now
    root = root or backup_root()
    chosen, total = [], 0
    for folder, name in save_places(appid, roots):
        for path, size in files_of(folder):
            total += size
            if total > TOTAL_LIMIT:
                return {'ok': False, 'reason': 'too-big'}
            chosen.append((path, name + '/' + str(path.relative_to(folder))))
    if not chosen:
        return {'ok': False, 'reason': 'no-saves'}
    folder = root / appid
    target = folder / (time.strftime('%Y-%m-%d_%H-%M-%S', time.localtime(now)) + '_' + reason + '.tar.gz')
    partial = target.with_name(target.name + '.part')
    try:
        folder.mkdir(parents=True, exist_ok=True)
        with tarfile.open(partial, 'w:gz', compresslevel=6) as archive:
            for path, name in chosen:
                try:
                    archive.add(path, arcname=name, recursive=False)
                except OSError:
                    continue
        os.replace(partial, target)
    except OSError:
        try:
            partial.unlink()
        except OSError:
            pass
        return {'ok': False, 'reason': 'failed'}
    for old in backups(appid, root)[KEEP:]:
        try:
            Path(old['path']).unlink()
        except OSError:
            pass
    return {'ok': True, 'path': str(target), 'bytes': target.stat().st_size, 'files': len(chosen)}


def seen_file() -> Path:
    state = os.environ.get('XDG_STATE_HOME') or str(HOME / '.local' / 'state')
    return Path(state) / 'pentad' / 'game-starts.json'


def build_of(appid: str, roots: list[Path] | None = None) -> str:
    """The game's installed build (its app manifest's buildid), or ''."""
    for library in libraries(steam_roots() if roots is None else roots):
        manifest = library / 'steamapps' / f'appmanifest_{appid}.acf'
        try:
            state = vdf(manifest.read_text(errors='replace')).get('AppState') or {}
        except OSError:
            continue
        build = str(state.get('buildid', ''))
        return build if build.isdigit() else ''
    return ''


def proton_of(tool_dir: str) -> str:
    try:
        return ' '.join((Path(tool_dir) / 'version').read_text(errors='replace').split())[:200]
    except OSError:
        return ''


def changes(appid: str, build: str, proton: str, seen: Path | None = None) -> list[str]:
    """What differs from the game's last start Pentad saw: 'update' (another build) and 'proton'
    (another Proton). The current values are remembered either way; the first start is no change."""
    seen = seen or seen_file()
    try:
        data = json.loads(seen.read_text(encoding='utf-8'))
        data = data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        data = {}
    last = data.get(appid) if isinstance(data.get(appid), dict) else {}
    found = []
    if build and isinstance(last.get('build'), str) and last['build'] != build:
        found.append('update')
    if proton and isinstance(last.get('proton'), str) and last['proton'] != proton:
        found.append('proton')
    now = {'build': build or last.get('build'), 'proton': proton or last.get('proton')}
    if now != last:
        data.pop(appid, None)
        data[appid] = now
        while len(data) > 2000:
            data.pop(next(iter(data)))
        try:
            seen.parent.mkdir(parents=True, exist_ok=True)
            partial = seen.with_name(seen.name + '.part')
            partial.write_text(json.dumps(data), encoding='utf-8')
            os.replace(partial, seen)
        except OSError:
            pass
    return found


def before_start(appid: str, tool_dir: str = '') -> dict | None:
    """Called by tools/pentad_play.py as a game starts: backs the saves up when the game or its
    Proton changed since the last start; None when nothing changed."""
    found = changes(appid, build_of(appid), proton_of(tool_dir) if tool_dir else '')
    if not found:
        return None
    return backup(appid, found[0])


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog='pentad_save_backup.py')
    commands = parser.add_subparsers(dest='command', required=True)
    make = commands.add_parser('backup')
    make.add_argument('appid')
    make.add_argument('--reason', choices=REASONS, default='manual')
    listing = commands.add_parser('list')
    listing.add_argument('appid')
    start = commands.add_parser('before-start')
    start.add_argument('appid')
    start.add_argument('tool_dir', nargs='?', default='')
    args = parser.parse_args(argv)
    if not APPID.match(args.appid):
        say({'ok': False, 'reason': 'bad-appid'})
        return 2
    if args.command == 'backup':
        result = backup(args.appid, args.reason)
        say(result)
        return 0 if result['ok'] or result['reason'] == 'no-saves' else 1
    if args.command == 'list':
        say(backups(args.appid))
        return 0
    result = before_start(args.appid, args.tool_dir)
    say(result or {'ok': False, 'reason': 'unchanged'})
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
