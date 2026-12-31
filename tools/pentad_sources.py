#!/usr/bin/env python3
"""Spotlight's built-in result sources. `pentad_sources.py NAME` prints a JSON list of items in the
source protocol (see packages/widget-api/v1/README.md, "Spotlight sources"):

  ssh       hosts named in ~/.ssh/config and the files it includes
  vscode    folders and workspaces recently opened in VS Code, VSCodium or Cursor
  tmux      running tmux sessions
  obsidian  notes in the Obsidian vaults the app knows
  captures  saved screenshots, found by the text recognised in them
  games     games installed through Steam, Epic's own launcher, Heroic (Epic, GOG, Amazon) and Lutris,
            with their art

A source that finds nothing (the program is not installed, no config) prints an empty list.
"""
import calendar
import glob
import hashlib
import json
import re
import os
import shutil
import sqlite3
import subprocess
import sys
import time
from contextlib import closing
from pathlib import Path
from urllib.parse import quote, unquote, urlparse

MAX_ITEMS = 500
HOME = Path.home()
CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or HOME / '.config')
STATE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state')
DATA = Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share')
CACHE = Path(os.environ.get('XDG_CACHE_HOME') or HOME / '.cache')


def tilde(path):
    text = str(path)
    home = str(HOME)
    return '~' + text[len(home):] if text == home or text.startswith(home + '/') else text


def ssh_config_files(path, seen, depth=0):
    if depth > 4 or path in seen or len(seen) > 64:
        return
    seen.add(path)
    try:
        lines = path.read_text(errors='replace').splitlines()[:5000]
    except OSError:
        return
    yield path, lines
    for line in lines:
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and parts[0].lower() == 'include':
            for pattern in parts[1].split():
                pattern = os.path.expanduser(pattern)
                if not os.path.isabs(pattern):
                    pattern = str(HOME / '.ssh' / pattern)
                for match in sorted(glob.glob(pattern))[:64]:
                    yield from ssh_config_files(Path(match), seen, depth + 1)


def ssh():
    hosts = {}
    for _, lines in ssh_config_files(HOME / '.ssh' / 'config', set()):
        current = []
        for line in lines:
            parts = line.strip().split(None, 1)
            if len(parts) != 2 or parts[0].startswith('#'):
                continue
            key, value = parts[0].lower(), parts[1].strip()
            if key == 'host':
                current = [name for name in value.split() if not any(c in name for c in '*?!')]
                for name in current:
                    hosts.setdefault(name, {})
            elif key == 'match':
                current = []
            elif key in ('hostname', 'user') and current:
                for name in current:
                    hosts[name].setdefault(key, value)
    items = []
    for name, info in list(hosts.items())[:MAX_ITEMS]:
        target = info.get('hostname', '')
        if info.get('user'):
            target = info['user'] + '@' + (target or name)
        items.append(dict(id=name, title=name, subtitle=target, keywords=['ssh'],
                          actions=[dict(label='Connect', terminal=['ssh', '--', name]),
                                   dict(label='Copy command', copy='ssh ' + name)]))
    return items


EDITORS = (('Code', 'code'), ('Code - OSS', 'code-oss'), ('VSCodium', 'codium'), ('Cursor', 'cursor'))


def readonly_database(database):
    # SQLite connection context managers commit or roll back, but do not close.
    # Read-only, immutable, and short-lived: never take a lock in the owner's app.
    uri = 'file:' + quote(str(database)) + '?mode=ro&immutable=1'
    return closing(sqlite3.connect(uri, uri=True, timeout=1))


def recent_paths(database):
    try:
        with readonly_database(database) as connection:
            row = connection.execute("SELECT value FROM ItemTable WHERE key = 'history.recentlyOpenedPathsList'").fetchone()
    except sqlite3.Error:
        return []
    try:
        entries = json.loads(row[0]).get('entries', []) if row else []
    except (ValueError, AttributeError):
        return []
    found = []
    for entry in entries[:MAX_ITEMS] if isinstance(entries, list) else []:
        if not isinstance(entry, dict):
            continue
        uri = entry.get('folderUri') or (entry.get('workspace') or {}).get('configPath')
        if not isinstance(uri, str):
            continue
        parsed = urlparse(uri)
        if parsed.scheme == 'file':
            found.append(Path(unquote(parsed.path)))
    return found


def vscode():
    items, seen = [], set()
    for folder, program in EDITORS:
        database = CONFIG / folder / 'User' / 'globalStorage' / 'state.vscdb'
        cli = shutil.which(program)
        if not database.is_file() or not cli:
            continue
        for path in recent_paths(database):
            if str(path) in seen or not path.exists():
                continue
            seen.add(str(path))
            name = path.name[:-len('.code-workspace')] if path.name.endswith('.code-workspace') else path.name
            items.append(dict(id=str(path), title=name or str(path), subtitle=tilde(path.parent), keywords=[folder],
                              actions=[dict(label='Open in ' + ('VS Code' if folder == 'Code' else folder), run=[cli, str(path)]),
                                       dict(label='Copy path', copy=str(path))]))
    return items[:MAX_ITEMS]


def tmux():
    if not shutil.which('tmux'):
        return []
    try:
        output = subprocess.run(['tmux', 'list-sessions', '-F', '#{session_name}\t#{session_windows}\t#{session_attached}'],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=2, text=True).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    items = []
    for line in output.splitlines()[:MAX_ITEMS]:
        parts = line.split('\t')
        if len(parts) != 3 or not parts[0]:
            continue
        name, windows, attached = parts
        windows = int(windows) if windows.isdigit() else 0
        subtitle = ('1 window' if windows == 1 else f'{windows} windows') + (' · attached' if attached not in ('', '0') else '')
        items.append(dict(id=name, title=name, subtitle=subtitle, keywords=['tmux', 'session'],
                          actions=[dict(label='Attach', terminal=['tmux', 'attach-session', '-t', name]),
                                   dict(label='Copy name', copy=name)]))
    return items


def obsidian_vaults():
    for config in (CONFIG / 'obsidian' / 'obsidian.json',
                   HOME / '.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json'):
        try:
            vaults = json.loads(config.read_text()).get('vaults', {})
        except (OSError, ValueError, AttributeError):
            continue
        for vault in vaults.values() if isinstance(vaults, dict) else []:
            path = vault.get('path') if isinstance(vault, dict) else None
            if isinstance(path, str) and os.path.isdir(path):
                yield Path(path)


def obsidian():
    notes = []
    for vault in obsidian_vaults():
        for folder, folders, files in os.walk(vault):
            folders[:] = [name for name in folders if not name.startswith('.')][:256]
            for name in files:
                if name.endswith('.md') and not name.startswith('.'):
                    path = Path(folder) / name
                    try:
                        notes.append((path.stat().st_mtime, vault, path))
                    except OSError:
                        pass
            if len(notes) > 20000:
                break
    notes.sort(key=lambda note: -note[0])
    items = []
    for _, vault, path in notes[:MAX_ITEMS]:
        relative = path.relative_to(vault)
        link = 'obsidian://open?vault=' + quote(vault.name, safe='') + '&file=' + quote(str(relative.with_suffix('')), safe='')
        items.append(dict(id=str(path), title=path.stem, subtitle=vault.name + (' · ' + str(relative.parent) if str(relative.parent) != '.' else ''),
                          keywords=['note', vault.name],
                          actions=[dict(label='Open in Obsidian', open=link), dict(label='Open file', open=str(path)),
                                   dict(label='Copy path', copy=str(path))]))
    return items


def captures():
    # The capture history the screenshot overlay keeps: paths and the text recognised in each.
    try:
        history = json.loads((STATE / 'pentad' / 'captures.json').read_text())
    except (OSError, ValueError):
        return []
    entries = history.get('entries') if isinstance(history, dict) and history.get('version') == 1 else None
    items = []
    for entry in entries if isinstance(entries, list) else []:
        path = entry.get('path') if isinstance(entry, dict) else None
        if not isinstance(path, str) or not path.startswith('/') or not os.path.isfile(path):
            continue
        text = entry.get('text') if isinstance(entry.get('text'), str) else ''
        stamp = entry.get('time') if isinstance(entry.get('time'), (int, float)) else 0
        day = time.strftime('%Y-%m-%d %H:%M', time.localtime(stamp / 1000)) if stamp > 0 else ''
        words = ' '.join(text.split())[:400]
        items.append(dict(id=path, title=Path(path).name, subtitle=' · '.join(part for part in (day, words) if part),
                          keywords=['screenshot', 'capture'],
                          actions=[dict(label='Open', open=path), dict(label='Copy path', copy=path)]))
        if len(items) >= MAX_ITEMS:
            break
    return items


# Games. Each launcher keeps its own list of installed games; the art it already downloaded is used
# as is and nothing is fetched. Every game opens through its launcher's link, so the launcher handles
# Proton, Wine and sign-in exactly as it would from its own window.

def read_json(path):
    try:
        with open(path, encoding='utf-8') as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return None


def vdf(text):
    """Steam's KeyValues text format (libraryfolders.vdf, appmanifest_*.acf) as nested dicts."""
    tokens = re.findall(r'"((?:[^"\\]|\\.)*)"|([{}])', text)
    root, stack, key = {}, [], None
    current = root
    for quoted, brace in tokens:
        if brace == '{':
            child = {}
            if key is not None:
                current[key] = child
            stack.append(current)
            current, key = child, None
        elif brace == '}':
            if not stack:
                break
            current, key = stack.pop(), None
        elif key is None:
            key = quoted.replace('\\\\', '\\')
        else:
            current[key] = quoted.replace('\\\\', '\\')
            key = None
    return root


def first_file(*paths):
    for path in paths:
        if path and path.is_file():
            return path
    return None


STEAM_ROOTS = ('.local/share/Steam', '.steam/steam', '.var/app/com.valvesoftware.Steam/.local/share/Steam')
# Runtimes and compatibility tools Steam installs as apps; they are not games.
STEAM_TOOLS = re.compile(r'^(?:Proton\b|Steam Linux Runtime|Steamworks Common Redistributables|Steam Runtime)', re.I)


def steam_art(cache, appid, *, cover_or_wide_only=False):
    """Wide art for the preview and the small square icon, from Steam's library cache."""
    folders = [cache / appid]
    try:
        folders += sorted(path for path in (cache / appid).iterdir() if path.is_dir())[:16]
    except OSError:
        pass
    def find(*names):
        return first_file(*[folder / name for name in names for folder in folders],
                          *[cache / f'{appid}_{name}' for name in names])
    wide_names = ('header.jpg', 'library_header.jpg', 'library_hero.jpg', 'library_600x900.jpg')
    cover_names = ('library_600x900.jpg', 'library_600x900_2x.jpg', 'library_capsule.jpg')
    if cover_or_wide_only:
        # The download island needs only the cover or its existing wide fallback.
        cover = find(*cover_names)
        wide = None if cover else find(*wide_names)
        return wide, None, cover, None, None
    wide = find(*wide_names)
    # The game hub's library: the tall cover and the wide banner behind the title.
    cover = find(*cover_names)
    hero = find('library_hero_2x.jpg', 'library_hero.jpg')
    # The game's logo (transparent), which the game hub shows in place of the title.
    logo = find('logo.png', 'logo_2x.png')
    icon = None
    try:
        icon = next((path for path in (cache / appid).iterdir()
                     if re.fullmatch(r'[0-9a-f]{40}\.jpg', path.name) and path.is_file()), None)
    except OSError:
        pass
    return wide, icon or first_file(cache / f'{appid}_icon.jpg'), cover, hero, logo


def steam_roots(names=STEAM_ROOTS) -> list[Path]:
    """Existing Steam installations in preference order, resolving native/Flatpak aliases."""
    roots, seen = [], set()
    for name in names:
        try:
            real = (HOME / name).resolve(strict=True)
        except OSError:
            continue
        if real not in seen:
            seen.add(real)
            roots.append(real)
    return roots



def steam(roots=STEAM_ROOTS):
    games = []
    for real in steam_roots(roots):
        libraries = [real]
        try:
            folders = vdf((real / 'steamapps' / 'libraryfolders.vdf').read_text(errors='replace'))
        except OSError:
            folders = {}
        for entry in (folders.get('libraryfolders') or {}).values():
            if isinstance(entry, dict) and isinstance(entry.get('path'), str) and entry['path'].startswith('/'):
                libraries.append(Path(entry['path']))
        cache = real / 'appcache' / 'librarycache'
        seen_libraries = set()
        for library in libraries[:32]:
            try:
                library = library.resolve(strict=True)
                if library in seen_libraries:
                    continue
                manifests = sorted((library / 'steamapps').glob('appmanifest_*.acf'))[:4096]
            except OSError:
                continue
            seen_libraries.add(library)
            for manifest in manifests:
                try:
                    state = vdf(manifest.read_text(errors='replace')).get('AppState') or {}
                except OSError:
                    continue
                appid, title = state.get('appid', ''), state.get('name', '').strip()
                flags = int(state['StateFlags']) if str(state.get('StateFlags', '')).isdigit() else 0
                if not appid.isdigit() or not title or STEAM_TOOLS.match(title) or appid == '228980' or not flags & 4:
                    continue
                wide, icon, cover, hero, logo = steam_art(cache, appid)
                folder = library / 'steamapps' / 'common' / state.get('installdir', '') if state.get('installdir') else None
                played = int(state['LastPlayed']) if str(state.get('LastPlayed', '')).isdigit() else 0
                games.append(dict(key='steam-' + appid, title=title, store='Steam', played=played,
                                  launch=dict(open='steam://rungameid/' + appid), image=wide, icon=icon,
                                  cover=cover, hero=hero, logo=logo,
                                  folder=folder, extra=[dict(label='Show in Steam', open='steam://nav/games/details/' + appid)]))
    return games


HEROIC_LIBRARIES = (('store_cache/legendary_library.json', 'library'), ('store_cache/gog_library.json', 'games'),
                    ('store_cache/nile_library.json', 'library'), ('sideload_apps/library.json', 'games'))
HEROIC_STORES = dict(legendary='Epic Games', gog='GOG', nile='Amazon')


def heroic_image(config, url):
    """Heroic caches each picture it shows under the SHA-256 of its address."""
    if not isinstance(url, str) or not url:
        return None
    if url.startswith('/'):
        return first_file(Path(url))
    if url.startswith('file://'):
        return first_file(Path(unquote(urlparse(url).path)))
    return first_file(config / 'images-cache' / hashlib.sha256(url.encode()).hexdigest())


def heroic_played(value):
    if not isinstance(value, str):
        return 0
    try:
        return calendar.timegm(time.strptime(value[:19], '%Y-%m-%dT%H:%M:%S'))
    except ValueError:
        return 0


def heroic():
    games, seen = [], set()
    for config in (CONFIG / 'heroic', HOME / '.var/app/com.heroicgameslauncher.hgl/config/heroic'):
        config = config.resolve()
        if config in seen or not config.is_dir():
            continue
        seen.add(config)
        times = read_json(config / 'store' / 'timestamp.json')
        times = times if isinstance(times, dict) else {}
        for path, key in HEROIC_LIBRARIES:
            library = read_json(config / path)
            entries = library.get(key) if isinstance(library, dict) else None
            for game in entries[:4096] if isinstance(entries, list) else []:
                if not isinstance(game, dict) or game.get('is_installed') is not True:
                    continue
                app, title, runner = game.get('app_name'), game.get('title'), game.get('runner')
                if not isinstance(app, str) or not app or not isinstance(title, str) or not title.strip() \
                        or runner not in ('legendary', 'gog', 'nile', 'sideload'):
                    continue
                install = game.get('install') if isinstance(game.get('install'), dict) else {}
                folder = install.get('install_path') or game.get('folder_name')
                store = HEROIC_STORES.get(runner)
                stamp = times.get(app) if isinstance(times.get(app), dict) else {}
                games.append(dict(key=f'heroic-{runner}-{app}', title=title.strip(),
                                  store=store + ' · Heroic' if store else 'Heroic',
                                  played=heroic_played(stamp.get('lastPlayed')),
                                  launch=dict(open='heroic://launch?appName=' + quote(app, safe='') + '&runner=' + runner),
                                  image=heroic_image(config, game.get('art_cover')) or heroic_image(config, game.get('art_square')),
                                  icon=heroic_image(config, game.get('art_square')),
                                  cover=heroic_image(config, game.get('art_square')),
                                  hero=heroic_image(config, game.get('art_background')) or heroic_image(config, game.get('art_cover')),
                                  logo=heroic_image(config, game.get('art_logo')),
                                  folder=Path(folder) if isinstance(folder, str) and folder.startswith('/') else None, extra=[]))
    return games


EPIC_SCHEME = 'com.epicgames.launcher://apps/'


def epic_shortcuts():
    """Link -> (name, icon) from the shortcuts Epic's Linux launcher writes for its games."""
    found = {}
    for folder in (DATA / 'applications', HOME / 'Desktop'):
        for path in sorted(folder.glob('*.desktop'))[:2000]:
            try:
                lines = path.read_text(encoding='utf-8', errors='replace')[:16384].splitlines()
            except OSError:
                continue
            entry = dict(line.split('=', 1) for line in reversed(lines) if '=' in line)
            link = entry.get('X-Epic-Games-Launcher-Link', '').split('?')[0]
            if link.startswith(EPIC_SCHEME) and entry.get('Name', '').strip():
                icon = Path(entry.get('Icon', ''))
                found[unquote(link)] = (entry['Name'].strip(), icon if icon.is_absolute() and icon.is_file() else None)
    return found


def epic_linux():
    """Games of Epic's launcher for Linux. It appends one JSON record per change to installations.jsonl,
    so the last record of an installation counts. The records carry no title: the game's shortcut has
    it, otherwise the artifact's name, or the folder's where that is only an id."""
    try:
        lines = (DATA / 'com.epicgames.eglv2/installations.jsonl').read_text(encoding='utf-8').splitlines()
    except (OSError, UnicodeDecodeError):
        return []
    records = {}
    for line in lines[-20000:]:
        try:
            record = json.loads(line)
        except ValueError:
            continue
        if isinstance(record, dict) and isinstance(record.get('installationId'), str):
            records[record['installationId']] = record
    games, shortcuts = [], epic_shortcuts()
    for record in records.values():
        parts = [record.get(name) for name in ('namespace', 'itemId', 'artifactId')]
        folder = record.get('dir')
        if record.get('complete') is not True or not all(isinstance(part, str) and part for part in parts) \
                or not isinstance(folder, str) or not folder.startswith('/') or not Path(folder).is_dir():
            continue
        name, icon = shortcuts.get(EPIC_SCHEME + ':'.join(parts), ('', None))
        title = name or (Path(folder).name if re.fullmatch(r'[0-9a-f]{32}', parts[2]) else parts[2])
        target = EPIC_SCHEME + ':'.join(quote(part, safe='') for part in parts) + '?action=launch'
        games.append(dict(key=f'epic-{parts[2]}', title=title, store='Epic Games', played=0, launch=dict(open=target),
                          image=None, icon=icon, cover=None, hero=None, logo=None, folder=Path(folder), extra=[]))
    return games


def epic_manifest_dirs():
    """Where Epic's Windows launcher keeps one `.item` manifest per installed game (Data/Manifests)."""
    folders = []
    for base in (CONFIG, DATA):
        for root in sorted(base.glob('Epic*'))[:8]:
            folders += sorted(root.glob('**/Data/Manifests'))[:8] + sorted(root.glob('Manifests'))
    return folders


def epic():
    games, seen = [], set()
    for folder in epic_manifest_dirs():
        for path in sorted(folder.glob('*.item'))[:1024]:
            item = read_json(path)
            if not isinstance(item, dict):
                continue
            app, title = item.get('AppName'), item.get('DisplayName')
            namespace, catalog = item.get('CatalogNamespace') or item.get('MainGameCatalogNamespace'), \
                item.get('CatalogItemId') or item.get('MainGameCatalogItemId')
            if not all(isinstance(value, str) and value for value in (app, title, namespace, catalog)) \
                    or not title.strip() or app in seen or item.get('bIsIncompleteInstall') is True:
                continue
            seen.add(app)
            target = EPIC_SCHEME + quote(f'{namespace}:{catalog}:{app}', safe='') + '?action=launch&silent=true'
            folder_path = item.get('InstallLocation')
            games.append(dict(key=f'epic-{app}', title=title.strip(), store='Epic Games', played=0,
                              launch=dict(open=target), image=None, icon=None, cover=None, hero=None, logo=None,
                              folder=Path(folder_path) if isinstance(folder_path, str) and folder_path.startswith('/') else None,
                              extra=[]))
    return games


def lutris_rows(database):
    try:
        with readonly_database(database) as connection:
            columns = {row[1] for row in connection.execute('PRAGMA table_info(games)')}
            hidden = ' AND (hidden IS NULL OR hidden = 0)' if 'hidden' in columns else ''
            played = 'lastplayed' if 'lastplayed' in columns else '0'
            rows = connection.execute(f'SELECT id, name, slug, runner, directory, {played} FROM games '
                                      f'WHERE installed = 1{hidden} LIMIT 4096').fetchall()
            try:
                # Newer Lutris hides a game by putting it in the ".hidden" category.
                hidden_ids = {row[0] for row in connection.execute(
                    "SELECT gc.game_id FROM games_categories gc JOIN categories c ON c.id = gc.category_id WHERE c.name = '.hidden'")}
            except sqlite3.Error:
                hidden_ids = set()
    except sqlite3.Error:
        return []
    return [row for row in rows if row[0] not in hidden_ids]


def lutris():
    games, seen = [], set()
    for data, icons in ((DATA / 'lutris', DATA / 'icons'),
                        (HOME / '.var/app/net.lutris.Lutris/data/lutris', HOME / '.var/app/net.lutris.Lutris/data/icons')):
        database = data / 'pga.db'
        if not database.is_file() or data.resolve() in seen:
            continue
        seen.add(data.resolve())
        cache = CACHE / 'lutris' if data.parent == DATA else data.parent.parent / 'cache' / 'lutris'
        for game_id, title, slug, runner, directory, played in lutris_rows(database):
            if not isinstance(title, str) or not title.strip() or not isinstance(slug, str) or '/' in slug or runner == 'steam':
                continue
            pictures = [folder / f'{slug}.{suffix}' for folder in (data / 'coverart', cache / 'coverart', data / 'banners', cache / 'banners')
                        for suffix in ('jpg', 'png')]
            covers = [folder / f'{slug}.{suffix}' for folder in (data / 'coverart', cache / 'coverart') for suffix in ('jpg', 'png')]
            banners = [folder / f'{slug}.{suffix}' for folder in (data / 'banners', cache / 'banners') for suffix in ('jpg', 'png')]
            games.append(dict(key=f'lutris-{game_id}', title=title.strip(), store='Lutris',
                              played=played if isinstance(played, int) else 0,
                              launch=dict(open=f'lutris:rungameid/{game_id}'), image=first_file(*pictures),
                              cover=first_file(*covers), hero=first_file(*banners),
                              icon=first_file(icons / 'hicolor' / '128x128' / 'apps' / f'lutris_{slug}.png'),
                              folder=Path(directory) if isinstance(directory, str) and directory.startswith('/') else None, extra=[]))
    return games


PLAY_TIME = STATE / 'pentad' / 'play-time.json'


def play_time(path=None, today=None):
    """Hours played per game from the shell's record (quickshell/logic/game-hub.mjs):
    {key: (today, week)} in seconds, the week being the last seven days."""
    import datetime
    try:
        data = json.loads((path or PLAY_TIME).read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {}
    day = today or datetime.date.today()
    first = (day - datetime.timedelta(days=6)).isoformat()
    totals = {}
    for key, game in (data.get('games') or {}).items() if isinstance(data, dict) else ():
        days = game.get('days') if isinstance(game, dict) else None
        if not isinstance(days, dict):
            continue
        week = sum(value for stamp, value in days.items() if isinstance(value, (int, float)) and first <= stamp <= day.isoformat())
        today_value = days.get(day.isoformat(), 0)
        totals[key] = (int(today_value) if isinstance(today_value, (int, float)) else 0, int(week))
    return totals


def hours(seconds):
    minutes = seconds // 60
    if minutes < 60:
        return f'{minutes} min'
    return f'{minutes // 60} h {minutes % 60} min' if minutes % 60 else f'{minutes // 60} h'


def games():
    found = []
    played = play_time()
    for listing in (steam, heroic, epic_linux, epic, lutris):
        try:
            found += listing()
        except Exception:  # one broken launcher must not hide the others' games
            pass
    found.sort(key=lambda game: (-game['played'], game['title'].lower()))
    items, seen = [], set()
    for game in found:
        if game['key'] in seen:
            continue
        seen.add(game['key'])
        actions = [dict(label='Play game', **game['launch'])] + game['extra']
        if game['folder'] and game['folder'].is_dir():
            actions.append(dict(label='Open folder', open=str(game['folder'])))
        today, week = played.get(game['key'], (0, 0))
        times = ([f'{hours(today)} today'] if today >= 60 else []) + ([f'{hours(week)} this week'] if week >= 60 else [])
        item = dict(id=game['key'], title=game['title'], subtitle=' · '.join([game['store']] + times),
                    keywords=['game', game['store'].split(' · ')[0]], actions=actions)
        if game['icon']:
            item['icon'] = str(game['icon'])
        if game['image']:
            item['image'] = str(game['image'])
        for name in ('cover', 'hero', 'logo'):
            if game.get(name):
                item[name] = str(game[name])
        items.append(item)
        if len(items) >= MAX_ITEMS:
            break
    return items


SOURCES = dict(ssh=ssh, vscode=vscode, tmux=tmux, obsidian=obsidian, captures=captures, games=games)


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in SOURCES:
        print('Usage: pentad_sources.py ' + '|'.join(SOURCES), file=sys.stderr)
        return 2
    try:
        items = SOURCES[sys.argv[1]]()
    except Exception:  # a broken config must not break Spotlight; the source is just empty
        items = []
    json.dump(items, sys.stdout, ensure_ascii=False)
    return 0


if __name__ == '__main__':
    sys.exit(main())
