#!/usr/bin/env python3
"""Spotlight's built-in result sources. `pentad_sources.py NAME` prints a JSON list of items in the
source protocol (see packages/widget-api/v1/README.md, "Spotlight sources"):

  ssh       hosts named in ~/.ssh/config and the files it includes
  vscode    folders and workspaces recently opened in VS Code, VSCodium or Cursor
  tmux      running tmux sessions
  obsidian  notes in the Obsidian vaults the app knows
  captures  saved screenshots, found by the text recognised in them

A source that finds nothing (the program is not installed, no config) prints an empty list.
"""
import glob
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote, unquote, urlparse

MAX_ITEMS = 500
HOME = Path.home()
CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or HOME / '.config')
STATE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state')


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


def recent_paths(database):
    # Read-only and immutable: the editor may hold the database open; a lock must never block it.
    uri = 'file:' + quote(str(database)) + '?mode=ro&immutable=1'
    try:
        with sqlite3.connect(uri, uri=True, timeout=1) as connection:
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


SOURCES = dict(ssh=ssh, vscode=vscode, tmux=tmux, obsidian=obsidian, captures=captures)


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
