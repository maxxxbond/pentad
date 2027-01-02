#!/usr/bin/env python3
"""Native Spotlight ports; argv-only clipboard actions and the existing history.

One request on stdin by default. With --serve the helper stays alive and answers
line-delimited JSON (`{"id": n, "request": {...}}` -> `{"id": n, "result": {...}}`)
until stdin closes, so a Spotlight session pays for one interpreter start and one
emoji bundle parse instead of one per request.
"""
import argparse
import base64
import gzip
import json
import os
import re
import shutil
import stat
import subprocess
import threading
import sys
import time
from pathlib import Path
from urllib.parse import quote, unquote_to_bytes

from pentad_files import StoreError, _locked, _read, _root, _write_locked

REQUEST_LIMIT = 1024 * 1024
REPLY_LIMIT = 32 * 1024 * 1024

MAX_RECENT = 200

def remembered(value):
    """Results whose use counts for ranking (frecency): apps, commands, source items and files."""
    return (isinstance(value, str) and len(value) < 512 and re.match(r'(?:app|cmd|src|file)-', value) is not None
            and value not in ('cmd-run', 'cmd-run-terminal'))

def history_value(text):
    empty = {"version": 1, "pinned": [], "recent": []}
    try:
        value = json.loads(text or '{}')
    except ValueError:
        return empty
    if not isinstance(value, dict) or value.get('version') != 1:
        return empty
    valid = lambda value: isinstance(value, str) and value.startswith('app-') and len(value) < 512
    pinned = list(dict.fromkeys(v for v in value.get('pinned', []) if valid(v)))[:40] if isinstance(value.get('pinned'), list) else []
    recent = {}
    for item in value.get('recent', []) if isinstance(value.get('recent'), list) else []:
        if (isinstance(item, dict) and remembered(item.get('id')) and type(item.get('count')) is int
                and item['count'] > 0 and type(item.get('used')) in (int, float) and 0 <= item['used'] < 1e16):
            recent[item['id']] = dict(id=item['id'], count=min(10000, item['count']), used=item['used'])
    return dict(version=1, pinned=pinned, recent=sorted(recent.values(), key=lambda v: -v['used'])[:MAX_RECENT])

def command(argv, data=None):
    result = subprocess.run(argv, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=3, check=True)
    if len(result.stdout) > 8 * 1024 * 1024:
        raise ValueError('Response is too large')
    return result.stdout

def clipboard_watch_present():
    """Only report the presence of a same-user watcher, never its arguments."""
    try:
        for entry in Path('/proc').iterdir():
            if not entry.name.isdigit():
                continue
            try:
                if entry.stat().st_uid != os.getuid():
                    continue
                with (entry / 'cmdline').open('rb') as stream:
                    argv = stream.read(16384).split(b'\0')
                if argv and argv[0].rsplit(b'/', 1)[-1] == b'wl-paste' and any(
                        arg in (b'--watch', b'-w') for arg in argv[1:]):
                    return True
            except (OSError, ValueError):
                continue
    except OSError:
        return None
    return False


def clipboard_empty():
    missing = [name for name in ('wl-copy', 'wl-paste') if shutil.which(name) is None]
    if missing:
        return dict(ok=False, reason='clipboard-missing', missing=['wl-clipboard'])
    return dict(ok=True, text='', reason='clipboard-empty', watcher=clipboard_watch_present())


def clipboard_list():
    try:
        text = command(['cliphist', 'list']).decode('utf-8', errors='replace')[:1024 * 1024]
    except FileNotFoundError:
        return dict(ok=False, reason='clipboard-missing', missing=['cliphist'])
    except subprocess.TimeoutExpired:
        return dict(ok=False, reason='clipboard-timeout')
    except PermissionError:
        return dict(ok=False, reason='clipboard-permission')
    except subprocess.CalledProcessError as error:
        # Cliphist uses this exact message before the first item has been stored.
        # Do not expose stderr (which may contain paths or clipboard-related data).
        detail = (error.stderr or b'').lower().strip()
        if detail in (b'please store something first', b'opening db: please store something first'):
            return clipboard_empty()
        if b'permission denied' in detail:
            return dict(ok=False, reason='clipboard-permission')
        if detail.endswith(b'timeout') or b'database is locked' in detail:
            return dict(ok=False, reason='clipboard-timeout')
        return dict(ok=False, reason='clipboard-read-failed')
    except (OSError, ValueError):
        return dict(ok=False, reason='clipboard-read-failed')
    return dict(ok=True, text=text) if text.strip() else clipboard_empty()


def copy_to_clipboard(data):
    # wl-copy forks a child that serves the selection; with a stdout pipe that child keeps it open,
    # so run() would wait for EOF until the timeout and report a copy that succeeded as failed.
    subprocess.run(['wl-copy'], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3, check=True)

STEAM_ROOTS = ('.local/share/Steam', '.steam/steam', '.var/app/com.valvesoftware.Steam/.local/share/Steam')

def steam_icons():
    # Steam keeps each game's 32x32 client icon in its library cache as <40 hex digits>.jpg.
    icons = {}
    for root in STEAM_ROOTS:
        cache = Path.home() / root / 'appcache' / 'librarycache'
        try:
            games = [game for game in cache.iterdir() if game.name.isdigit()][:4096]
        except OSError:
            continue
        for game in games:
            if game.name in icons:
                continue
            try:
                icon = next((path for path in game.iterdir()
                             if re.fullmatch(r'[0-9a-f]{40}\.jpg', path.name) and path.is_file()), None)
            except OSError:
                continue
            if icon:
                icons[game.name] = str(icon)
    return icons

def image_mime(data):
    if data.startswith(b'\x89PNG\r\n\x1a\n'):
        return 'image/png'
    if data.startswith(b'\xff\xd8\xff'):
        return 'image/jpeg'
    if data.startswith((b'GIF87a', b'GIF89a')):
        return 'image/gif'
    if data.startswith(b'BM'):
        return 'image/bmp'
    if data.startswith((b'II*\x00', b'MM\x00*')):
        return 'image/tiff'
    if len(data) >= 12 and data[:4] == b'RIFF' and data[8:12] == b'WEBP':
        return 'image/webp'
    if len(data) >= 12 and data[4:8] == b'ftyp' and data[8:12] in (b'avif', b'avis'):
        return 'image/avif'
    return ''

USER_DIRS = ('DESKTOP', 'DOCUMENTS', 'DOWNLOAD', 'MUSIC', 'PICTURES', 'VIDEOS')
USER_DIR_DEFAULTS = ('Desktop', 'Documents', 'Downloads', 'Music', 'Pictures', 'Videos')
MAX_FILES = 60

def user_dirs(home, config_home):
    """XDG user directories from user-dirs.dirs, never the home directory itself."""
    found = {}
    try:
        text = (Path(config_home) / 'user-dirs.dirs').read_text(errors='replace')
    except OSError:
        text = ''
    for line in text.splitlines()[:200]:
        match = re.fullmatch(r'\s*XDG_([A-Z]+)_DIR="([^"]*)"\s*', line)
        if match and match.group(1) in USER_DIRS:
            found[match.group(1)] = match.group(2).replace('$HOME', str(home), 1)
    paths = [Path(found.get(key) or Path(home) / name) for key, name in zip(USER_DIRS, USER_DIR_DEFAULTS)]
    return list(dict.fromkeys(str(path) for path in paths if path != Path(home) and path.is_dir()))

def search_paths(argv):
    """NUL-separated paths from a search tool; a missing tool or no match is an empty list."""
    try:
        result = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=2)
    except subprocess.TimeoutExpired as error:
        output = error.stdout or b''
    except OSError:
        return []
    else:
        output = result.stdout
    return [path for path in output[:4 * 1024 * 1024].decode('utf-8', errors='replace').split('\0') if path]

def visible_under(path, home):
    try:
        parts = Path(path).relative_to(home).parts
    except ValueError:
        return False
    return bool(parts) and not any(part.startswith('.') for part in parts)

def find_files(query, home, config_home):
    terms = [term.casefold() for term in query.split()][:8]
    if not terms or len(query) > 256 or len(''.join(terms)) < 2:
        raise ValueError('Invalid file query')
    roots = user_dirs(home, config_home)
    candidates = []
    if roots:
        candidates = search_paths(['fd', '--ignore-case', '--fixed-strings', '--max-depth', '6', '--max-results', '400',
                                   '--absolute-path', '--print0', '--color', 'never', '--', terms[0], *roots])
        if not candidates and not shutil.which('fd'):
            pattern = '*' + re.sub(r'([*?\[\]\\])', r'\\\1', terms[0]) + '*'
            candidates = search_paths(['find', *roots, '-maxdepth', '6', '-not', '-path', '*/.*', '-iname', pattern, '-print0'])[:400]
    candidates += search_paths(['plocate', '--ignore-case', '--basename', '--limit', '400', '--null', '--', *terms])
    files = []
    for path in dict.fromkeys(candidates):
        name = Path(path).name
        if not visible_under(path, home) or not all(term in name.casefold() for term in terms):
            continue
        try:
            info = os.stat(path)
        except OSError:
            continue
        parent = Path(path).parent.relative_to(home)
        files.append(dict(path=path, name=name, folder='~' if str(parent) == '.' else '~/' + str(parent),
                          directory=stat.S_ISDIR(info.st_mode), size=info.st_size, modified=int(info.st_mtime * 1000)))
        if len(files) >= MAX_FILES:
            break
    return files

# Explicit operator queries use a bounded, local metadata walk. Unlike the name-only
# fallback, all predicates apply before ranking/capping. A scan that hits its budget is
# marked partial rather than silently pretending to cover the home directory.
ADVANCED_KINDS = {
    'image': 'png jpg jpeg gif webp bmp svg avif tif tiff ico',
    'video': 'mp4 mkv webm mov avi m4v', 'audio': 'mp3 flac ogg opus wav m4a aac',
    'pdf': 'pdf', 'archive': 'zip tar gz xz zst 7z rar bz2',
    'text': 'txt md json csv log conf ini toml yaml yml xml html css js mjs ts py sh qml c h cpp rs go java lua',
    'document': 'odt doc docx rtf ods xls xlsx odp ppt pptx epub',
}
ADVANCED_SUFFIXES = {ext: kind for kind, extensions in ADVANCED_KINDS.items() for ext in extensions.split()}
ADVANCED_SKIP = {'node_modules', '__pycache__'}
ADVANCED_REMOTE = {'nfs', 'nfs4', 'cifs', 'smb3', 'smbfs', '9p', 'afs', 'ceph', 'coda', 'davfs', 'autofs', 'fuse'}
ADVANCED_SCAN_LIMIT = 100_000
ADVANCED_SECONDS = 1.2


def advanced_mounts():
    """Never touch explicitly mounted remote/automount trees, including FUSE."""
    blocked = []
    with open('/proc/self/mountinfo', encoding='utf-8', errors='surrogateescape') as mounts:
        for line in mounts:
            fields, _, fs = line.partition(' - ')
            fs = fs.partition(' ')[0]
            parts = fields.split()
            if len(parts) < 5 or not (fs.startswith('fuse.') or fs in ADVANCED_REMOTE):
                continue
            blocked.append(re.sub(r'\\([0-7]{3})', lambda m: chr(int(m[1], 8)), parts[4]))
    return blocked


def under(path, parent):
    return path == parent or path.startswith(parent.rstrip('/') + '/')


def visible_home_folders(home, limit=40):
    """Offer real, visible first-level folders; localized names stay unchanged."""
    home = os.path.abspath(home)
    blocked = advanced_mounts()
    if any(under(home, point) for point in blocked):
        return []
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
    result = []
    fd = os.open(home, flags)
    try:
        with os.scandir(fd) as entries:
            for index, entry in enumerate(entries):
                if index >= 10000:
                    break
                name = entry.name
                if name.startswith('.') or name in ADVANCED_SKIP or any(ord(ch) < 32 or ord(ch) == 127 for ch in name) or len(name) > 192:
                    continue
                if any(under(home + '/' + name, point) for point in blocked):
                    continue
                try:
                    if entry.is_dir(follow_symlinks=False):
                        result.append(name)
                except OSError:
                    continue
    finally:
        os.close(fd)
    return sorted(result, key=lambda value: (value.casefold(), value))[:limit]


def advanced_filter_spec(filters):
    if not isinstance(filters, list) or not 1 <= len(filters) <= 16:
        raise ValueError('Invalid file filters')
    result = []
    for item in filters:
        if not isinstance(item, dict) or set(item) != {'key', 'value', 'negate'} or type(item['negate']) is not bool:
            raise ValueError('Invalid file filter')
        key, value, negate = item['key'], item['value'], item['negate']
        if key in ('term', 'name', 'in', 'kind'):
            if not isinstance(value, str) or not 1 <= len(value) <= 192 or any(ord(c) < 32 or ord(c) == 127 for c in value):
                raise ValueError('Invalid text filter')
            value = value.casefold()
            if key == 'kind' and value not in {*ADVANCED_KINDS, 'file', 'folder', 'other'}:
                raise ValueError('Invalid file kind')
            if key == 'in' and any(not part or part.startswith('.') or part in ADVANCED_SKIP for part in value.split('/')):
                raise ValueError('Invalid folder scope')
        elif key == 'ext':
            if not isinstance(value, list) or not 1 <= len(value) <= 12 or not all(isinstance(ext, str) and re.fullmatch(r'[a-z0-9][a-z0-9+_-]{0,15}', ext) for ext in value):
                raise ValueError('Invalid extension')
        elif key == 'size':
            if not isinstance(value, dict) or set(value) != {'op', 'bytes'} or value['op'] not in ('<', '<=', '>', '>=', '=') or type(value['bytes']) is not int or not 0 <= value['bytes'] <= 2**53 - 1:
                raise ValueError('Invalid size filter')
        elif key == 'modified':
            if not isinstance(value, dict) or not value or not set(value) <= {'min', 'max'} or not all(type(v) is int and 0 <= v <= 2**53 - 1 for v in value.values()) or ('min' in value and 'max' in value and value['min'] >= value['max']):
                raise ValueError('Invalid date filter')
        else:
            raise ValueError('Unknown file filter')
        result.append((key, value, negate))
    return result


def advanced_find_files(filters, home, *, seconds=ADVANCED_SECONDS, entry_limit=ADVANCED_SCAN_LIMIT):
    import operator
    spec = advanced_filter_spec(filters)
    home = os.path.abspath(home)
    blocked = advanced_mounts()  # fail closed when mount information cannot be read
    if any(under(home, point) for point in blocked):
        return dict(ok=True, files=[], partial=False, total=0)
    # Scope is relative to home; only descend into matching path components for positive `in:`.
    positive_folders = [value for key, value, negate in spec if key == 'in' and not negate]
    negative_folders = [value for key, value, negate in spec if key == 'in' and negate]
    if positive_folders and any(not under(a, b) and not under(b, a) for a in positive_folders for b in positive_folders):
        return dict(ok=True, files=[], partial=False, total=0)
    compare = {'<': operator.lt, '<=': operator.le, '>': operator.gt, '>=': operator.ge, '=': operator.eq}
    matches = []
    needs_extension = any(key == 'ext' or (key == 'kind' and value not in ('file', 'folder')) for key, value, _ in spec)
    words = [value for key, value, negate in spec if key in ('name', 'term') and not negate]
    # Keep only the best candidate window while traversing; the total is independent of
    # the result cap, and every encountered candidate still receives all predicates.
    def order(item):
        name = item['name'].casefold()
        return (-sum(3 if name == word else 2 if name.startswith(word) else 1 if word in name else 0 for word in words),
                -item['modified'], item['path'].casefold(), item['path'])
    total = seen = 0
    partial = False
    deadline = time.monotonic() + seconds
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC

    def limit_hit():
        return seen >= entry_limit or time.monotonic() >= deadline

    def walk(fd, relative='', depth=0):
        nonlocal seen, partial, total
        if depth >= 64:
            partial = True
            return
        try:
            with os.scandir(fd) as entries:
                for entry in entries:
                    if limit_hit():
                        partial = True
                        return
                    seen += 1
                    name = entry.name
                    if name.startswith('.') or name in ADVANCED_SKIP or any(ord(ch) < 32 or ord(ch) == 127 for ch in name):
                        continue
                    rel = relative + '/' + name if relative else name
                    path = home + '/' + rel
                    if any(under(path, point) for point in blocked):
                        continue
                    folded = rel.casefold()
                    if any(under(folded, folder) for folder in negative_folders):
                        continue
                    if positive_folders and not all(under(folded, folder) or under(folder, folded) for folder in positive_folders):
                        continue
                    # No symlink follow, no special files; open directories relative to the already pinned parent.
                    try:
                        info = entry.stat(follow_symlinks=False)
                    except OSError:
                        partial = True
                        continue
                    directory = stat.S_ISDIR(info.st_mode)
                    if not directory and not stat.S_ISREG(info.st_mode):
                        continue
                    parent = relative.casefold()
                    extension = Path(name).suffix[1:].casefold() if needs_extension and not directory else ''
                    kind = 'folder' if directory else ADVANCED_SUFFIXES.get(extension, 'other')
                    matches_all = True
                    for key, value, negate in spec:
                        if key == 'term':
                            match = value in folded
                        elif key == 'name':
                            match = value in name.casefold()
                        elif key == 'kind':
                            match = not directory if value == 'file' else kind == value
                        elif key == 'ext':
                            match = not directory and extension in value
                        elif key == 'in':
                            match = under(parent, value)
                        elif key == 'size':
                            if directory:
                                matches_all = False
                                break
                            match = compare[value['op']](info.st_size, value['bytes'])
                        else:
                            modified = int(info.st_mtime * 1000)
                            match = value.get('min', 0) <= modified < value.get('max', 2**53 - 1)
                        if match == negate:
                            matches_all = False
                            break
                    if matches_all:
                        total += 1
                        matches.append(dict(path=path, name=name, folder='~/' + relative if relative else '~', directory=directory,
                                            size=info.st_size, modified=int(info.st_mtime * 1000)))
                        if len(matches) >= 2 * MAX_FILES:
                            matches.sort(key=order)
                            del matches[MAX_FILES:]
                    if directory:
                        # Reopen by name with no-follow. If it changed into a link it cannot escape.
                        try:
                            child = os.open(name, flags, dir_fd=fd)
                        except OSError:
                            partial = True
                            continue
                        try:
                            current = os.fstat(child)
                            if (current.st_dev, current.st_ino) == (info.st_dev, info.st_ino):
                                walk(child, rel, depth + 1)
                            else:
                                partial = True
                        finally:
                            os.close(child)
        except OSError:
            partial = True

    fd = os.open(home, flags)
    try:
        walk(fd)
    finally:
        os.close(fd)
    matches.sort(key=order)
    return dict(ok=True, files=[dict(item, score=MAX_FILES - index) for index, item in enumerate(matches[:MAX_FILES])], partial=partial, total=total)

SOURCE_OUTPUT_LIMIT = 4 * 1024 * 1024

def valid_argv(argv):
    if (not isinstance(argv, list) or not 0 < len(argv) <= 64
            or not all(isinstance(part, str) and len(part) <= 4096 and '\0' not in part for part in argv) or not argv[0]):
        raise ValueError('Invalid command')
    return argv

def run_source(argv, cwd):
    """Runs a result source's list command and returns what it printed: a JSON array (or an object
    with `items`), or one JSON object per line. Spotlight validates every item it gets."""
    argv = valid_argv(argv)
    if cwd is not None and (not isinstance(cwd, str) or not os.path.isabs(cwd) or not os.path.isdir(cwd)):
        raise ValueError('Invalid folder')
    try:
        result = subprocess.run(argv, cwd=cwd or str(Path.home()), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, timeout=5)
    except subprocess.TimeoutExpired as error:
        raise ValueError('Source timed out') from error
    output = result.stdout[:SOURCE_OUTPUT_LIMIT].decode('utf-8', errors='replace').strip()
    if not output:
        return []
    try:
        value = json.loads(output)
    except ValueError:
        value = []
        for line in output.splitlines()[:1000]:
            try:
                value.append(json.loads(line))
            except ValueError:
                continue
    if isinstance(value, dict):
        value = value.get('items', [])
    return value[:1000] if isinstance(value, list) else []

# How each terminal takes a command to run; `--` ends their own options where they have them.
TERMINALS = (('kitty', ['--']), ('foot', ['--']), ('alacritty', ['-e']), ('ghostty', ['-e']),
             ('wezterm', ['start', '--']), ('konsole', ['-e']), ('gnome-terminal', ['--']), ('ptyxis', ['--']),
             ('kgx', ['--']), ('xfce4-terminal', ['-x']), ('tilix', ['-e']), ('xterm', ['-e']))

def terminal_command(argv):
    """argv wrapped for the user's terminal: xdg-terminal-exec when present (it honours the user's
    choice), then $TERMINAL when it is one we know how to call, then the first known one installed."""
    if shutil.which('xdg-terminal-exec'):
        return ['xdg-terminal-exec', *argv]
    preferred = os.path.basename(os.environ.get('TERMINAL', '').split(' ')[0])
    known = dict(TERMINALS)
    order = ([preferred] if preferred in known else []) + [name for name, _ in TERMINALS]
    for name in order:
        path = shutil.which(name)
        if path:
            return [path, *known[name], *argv]
    raise ValueError('No terminal found')

def spawn(argv):
    """Starts a program detached from Spotlight, with its output discarded."""
    subprocess.Popen(argv, cwd=str(Path.home()), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)

def emoji_records(emoji_path, languages, cache=None):
    """Decode the requested locales. A serving helper passes its own `cache` dict, which keeps the
    parsed bundle and the decoded locales until the bundle file changes on disk."""
    if cache is None:
        locales, decoded = json.loads(Path(emoji_path).read_text())['locales'], {}
    else:
        info = Path(emoji_path).stat()
        key = (str(emoji_path), info.st_ino, info.st_size, info.st_mtime_ns)
        if cache.get('key') != key:
            cache.clear()
            cache.update(key=key, locales=json.loads(Path(emoji_path).read_bytes())['locales'], decoded={})
        locales, decoded = cache['locales'], cache['decoded']
    records = {}
    for lang in languages:
        if isinstance(lang, str) and lang in locales:
            if lang not in decoded:
                decoded[lang] = json.loads(gzip.decompress(base64.b64decode(locales[lang])))
            records[lang] = decoded[lang]
    return records

# This port is deliberately reveal-only: the FileManager1 ShowItems contract selects
# the URI in its parent, even when it is a directory. Never use OpenURI, ShowFolders,
# xdg-open, an arbitrary launcher or a shell fallback for these saved references.
_LOCATION_CONTROLS = re.compile(r'[\x00-\x1f\x7f-\x9f\u061c\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]')


def saved_location_path(uri):
    if (not isinstance(uri, str) or len(uri) > 4096 or not re.fullmatch(r'file:///[^/].*', uri)
            or _LOCATION_CONTROLS.search(uri) or any(c.isspace() for c in uri)
            or any(c in uri for c in '\\?#') or re.search(r'%2f', uri, re.I)):
        return None
    try:
        path = unquote_to_bytes(uri[len('file://'):]).decode('utf-8', 'strict')
        if (_LOCATION_CONTROLS.search(path) or '\\' in path
                or any(part in ('', '.', '..') for part in path[1:].split('/'))):
            return None
        # The QML model canonicalizes with encodeURIComponent for each path segment.
        if 'file://' + quote(path, safe="/!~*'()") != uri:
            return None
        return path
    except (ValueError, UnicodeError):
        return None


def show_saved_location(uri):
    if not os.environ.get('DBUS_SESSION_BUS_ADDRESS'):
        return False
    try:
        import gi
        gi.require_version('Gio', '2.0')
        from gi.repository import Gio, GLib
    except (ImportError, ValueError):
        return False
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        bus.call_sync('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1',
                      'org.freedesktop.FileManager1', 'ShowItems', GLib.Variant('(ass)', ([uri], '')),
                      GLib.VariantType('()'), Gio.DBusCallFlags.NONE, 1500, None)
        return True
    except (GLib.Error, OSError, ValueError):
        return False


def reveal_saved_location(kind, uri):
    """Read only the explicit target's metadata, then request file-manager selection.
    No file contents, history, file URLs in argv, extra processes or automatic retry.
    Replacing a regular file after lstat cannot change the D-Bus method into execution.
    """
    if kind not in ('reveal-file', 'reveal-folder'):
        return dict(ok=False, reason='invalid-location')
    path = saved_location_path(uri)
    if path is None:
        return dict(ok=False, reason='invalid-location')
    try:
        mode = os.lstat(path).st_mode
    except OSError:
        return dict(ok=False, reason='location-unavailable')
    if not (stat.S_ISDIR(mode) if kind == 'reveal-folder' else stat.S_ISREG(mode)):
        return dict(ok=False, reason='location-unavailable')
    if not show_saved_location(uri):
        return dict(ok=False, reason='file-manager-unavailable')
    return dict(ok=True)


def handle(request, state_root, emoji_path, cache=None):
    operation = request.get('operation')
    if operation == 'reveal-saved-location':
        return reveal_saved_location(request.get('kind'), request.get('uri'))
    if operation in ('history', 'record', 'pin'):
        root = _root(state_root, create=operation != 'history')
        if operation == 'history':
            text, _ = _read(root / 'spotlight.json')
            return dict(ok=True, history=history_value(text))
        identity = request.get('id')
        if not remembered(identity) or (operation == 'pin' and not identity.startswith('app-')):
            raise ValueError('Invalid result identity')
        with _locked(root):
            text, revision = _read(root / 'spotlight.json')
            history = history_value(text)
            if operation == 'pin':
                history['pinned'] = ([v for v in history['pinned'] if v != identity] if identity in history['pinned']
                                     else (history['pinned'] + [identity])[-40:])
            else:
                count = next((v['count'] for v in history['recent'] if v['id'] == identity), 0)
                history['recent'] = [dict(id=identity, count=min(10000, count + 1), used=int(time.time() * 1000))] + [v for v in history['recent'] if v['id'] != identity][:MAX_RECENT - 1]
            _write_locked(root, 'spotlight', json.dumps(history, ensure_ascii=False), revision)
        return dict(ok=True, history=history)
    if operation == 'emoji':
        languages = request.get('languages', [])
        if not isinstance(languages, list) or len(languages) > 28:
            raise ValueError('Invalid languages')
        return dict(ok=True, records=emoji_records(emoji_path, languages, cache))
    if operation == 'keyboard-layouts':
        layouts = []
        try:
            devices = json.loads(command(['hyprctl', '-j', 'devices']))
            layouts = [item.get('layout', item.get('xkb_layout', ''))
                       for item in devices.get('keyboards', [])[:64] if isinstance(item, dict)]
        except (ValueError, OSError, subprocess.SubprocessError):
            pass
        layouts = list(dict.fromkeys(layout for layout in layouts if isinstance(layout, str) and layout.strip()))
        if not layouts:
            try:
                option = json.loads(command(['hyprctl', '-j', 'getoption', 'input:kb_layout']))
                layout = option.get('str', '') if isinstance(option, dict) else ''
                if isinstance(layout, str) and layout.strip():
                    layouts = [layout]
            except (ValueError, OSError, subprocess.SubprocessError):
                pass
        return dict(ok=True, layouts=layouts)
    if operation == 'folder-choices':
        return dict(ok=True, folders=visible_home_folders(Path.home()))
    if operation == 'files-advanced':
        return advanced_find_files(request.get('filters'), Path.home())
    if operation == 'files':
        query = request.get('query')
        if not isinstance(query, str):
            raise ValueError('Invalid file query')
        home = Path.home()
        config_home = os.environ.get('XDG_CONFIG_HOME') or str(home / '.config')
        return dict(ok=True, files=find_files(query, home, config_home))
    if operation == 'source':
        return dict(ok=True, items=run_source(request.get('list'), request.get('cwd')))
    if operation == 'spawn':
        argv = valid_argv(request.get('argv'))
        if request.get('terminal') is True:
            argv = terminal_command(argv)
        spawn(argv)
        return dict(ok=True)
    if operation == 'steam-icons':
        return dict(ok=True, icons=steam_icons())
    if operation == 'clipboard-list':
        return clipboard_list()
    if operation == 'copy-text':
        text = request.get('text')
        if not isinstance(text, str) or len(text.encode()) > 1024 * 1024:
            raise ValueError('Invalid text')
        copy_to_clipboard(text.encode())
        return dict(ok=True)
    if operation in ('copy-clip', 'delete-clip', 'preview-clip', 'text-clip', 'tool-clip'):
        identity = request.get('id')
        if not isinstance(identity, str) or not re.fullmatch(r'\d{1,20}', identity):
            raise ValueError('Invalid clipboard identity')
        if operation == 'tool-clip':
            limit = request.get('maxBytes')
            if type(limit) is not int or not 1 <= limit <= 262144:
                raise ValueError('Invalid text limit')
            # Decode only on explicit action. Do not reuse the lossy 4096-character
            # preview or silently truncate, even for multiline or Unicode content.
            data = command(['cliphist', 'decode', identity])
            if not data or len(data) > limit or b'\0' in data:
                return dict(ok=False, reason='invalid-tool-text')
            try:
                return dict(ok=True, text=data.decode('utf-8'))
            except UnicodeDecodeError:
                return dict(ok=False, reason='invalid-tool-text')
        if operation == 'delete-clip':
            command(['cliphist', 'delete', identity])
        else:
            data = command(['cliphist', 'decode', identity])
            if operation == 'copy-clip':
                copy_to_clipboard(data)
            elif operation == 'text-clip':
                # cliphist list folds an entry into one 100-character line; the preview pane shows the
                # real text, cut to a screenful. Counts describe the whole entry.
                text = data.decode('utf-8', errors='replace')
                return dict(ok=True, text=text[:4096], length=len(text), lines=len(text.splitlines()))
            else:
                mime = image_mime(data)
                if not mime:
                    raise ValueError('Unsupported image')
                return dict(ok=True, image='data:' + mime + ';base64,' + base64.b64encode(data).decode())
        return dict(ok=True)
    raise ValueError('Unsupported operation')

SOURCE_WORKERS = 4

def serve(state_root, emoji_path, stdin, stdout):
    """Answer one JSON line per request line until stdin closes. Requests run in order, except
    result sources: their programs may take seconds, so up to SOURCE_WORKERS of them run beside
    the rest and answer when they finish. A bad request fails alone and never ends the loop.
    Replies echo the request id, so the client matches them in any order and drops one it no
    longer waits for."""
    cache = {}
    writing = threading.Lock()
    slots = threading.Semaphore(SOURCE_WORKERS)
    workers = []

    def answer(request):
        try:
            return handle(request, state_root, emoji_path, cache)
        except Exception as error:  # one broken request must not end the session
            return dict(ok=False, reason='io', message=type(error).__name__)

    def send(identity, result):
        try:
            reply = json.dumps(dict(id=identity, result=result), ensure_ascii=False).encode()
        except ValueError as error:  # e.g. a lone surrogate read from a damaged state file
            reply = json.dumps(dict(id=identity, result=dict(ok=False, reason='io', message=type(error).__name__))).encode()
        if len(reply) > REPLY_LIMIT:
            reply = json.dumps(dict(id=identity, result=dict(ok=False, reason='io', message='TooLarge'))).encode()
        with writing:
            try:
                stdout.write(reply + b'\n')
                stdout.flush()
            except (BrokenPipeError, ValueError):
                return False
        return True

    def run_beside(identity, request):
        with slots:
            send(identity, answer(request))

    try:
        while True:
            line = stdin.readline(REQUEST_LIMIT + 1)
            if not line:
                return
            identity = None
            if len(line) > REQUEST_LIMIT and not line.endswith(b'\n'):
                # Oversized: recover the id the client writes first, then skip to the next line.
                match = re.match(rb'\{"id":(\d{1,15})[,}]', line)
                identity = int(match.group(1)) if match else None
                while line and not line.endswith(b'\n'):
                    line = stdin.readline(REQUEST_LIMIT + 1)
                result = dict(ok=False, reason='io', message='ValueError')
            elif not line.strip():
                continue
            else:
                try:
                    message = json.loads(line)
                    if not isinstance(message, dict):
                        raise ValueError('Invalid message')
                    if type(message.get('id')) is int:
                        identity = message['id']
                    if identity is None or not isinstance(message.get('request'), dict):
                        raise ValueError('Invalid request')
                    if message['request'].get('operation') == 'source':
                        workers[:] = [worker for worker in workers if worker.is_alive()]
                        worker = threading.Thread(target=run_beside, args=(identity, message['request']), daemon=True)
                        workers.append(worker)
                        worker.start()
                        continue
                    result = answer(message['request'])
                except ValueError as error:
                    result = dict(ok=False, reason='io', message=type(error).__name__)
            if not send(identity, result):
                return
    finally:
        # Sources still running answer before the helper goes; each is bounded by its timeout.
        for worker in workers:
            worker.join()

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--state-root', required=True)
    parser.add_argument('--emoji-data', required=True)
    parser.add_argument('--serve', action='store_true')
    args = parser.parse_args()
    if args.serve:
        serve(args.state_root, args.emoji_data, sys.stdin.buffer, sys.stdout.buffer)
        return
    try:
        raw = sys.stdin.buffer.read(1024 * 1024 + 1)
        if len(raw) > 1024 * 1024:
            raise ValueError('Request is too large')
        request = json.loads(raw)
        if not isinstance(request, dict):
            raise ValueError('Invalid request')
        result = handle(request, args.state_root, args.emoji_data)
    except (ValueError, OSError, StoreError, subprocess.SubprocessError) as error:
        result = dict(ok=False, reason='io', message=type(error).__name__)
    print(json.dumps(result, ensure_ascii=False))

if __name__ == '__main__':
    main()
