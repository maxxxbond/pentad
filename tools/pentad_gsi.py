#!/usr/bin/env python3
"""Counter-Strike 2's Game State Integration for automatic highlights (quickshell/services/GameHub.qml).

  pentad_gsi.py install          put gamestate_integration_pentad.cfg into CS2's cfg folder (every
                                 Steam library is searched) and print {"state": "installed" | "missing"
                                 | "error", "path": …, "token": …}. An existing file keeps its token.
  pentad_gsi.py remove           take the file out again: {"state": "removed" | "missing" | "error"}.
  pentad_gsi.py serve PORT TOKEN listen on 127.0.0.1:PORT and print every state CS2 posts with this
                                 token as one JSON line; anything else gets 403 and is not printed.

CS2 reads the config when it starts and posts the local player's round, kills and MVPs to this
computer only. Valve allows it in matchmaking: it is the same interface tournament overlays use.
Nothing leaves the computer.
"""
import json
import re
import secrets
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_game_downloads import libraries  # noqa: E402
from pentad_sources import vdf  # noqa: E402

APPID = '730'
NAME = 'gamestate_integration_pentad.cfg'
MAX_BODY = 256 * 1024
TOKEN = re.compile(r'"token"\s+"([A-Za-z0-9]{16,64})"')


def config(port, token):
    return '\n'.join([
        '"Pentad highlights"',
        '{',
        f'  "uri"        "http://127.0.0.1:{int(port)}/"',
        '  "timeout"    "1.0"',
        '  "buffer"     "0.1"',
        '  "throttle"   "0.1"',
        '  "heartbeat"  "30.0"',
        f'  "auth" {{ "token" "{token}" }}',
        '  "data"',
        '  {',
        '    "provider"            "1"',
        '    "map"                 "1"',
        '    "round"               "1"',
        '    "player_id"           "1"',
        '    "player_state"        "1"',
        '    "player_match_stats"  "1"',
        '  }',
        '}',
        '',
    ])


def cfg_folders(found=None):
    """CS2's cfg folder in each Steam library that has it installed."""
    folders = []
    for library in (libraries() if found is None else found):
        manifest = library / 'steamapps' / f'appmanifest_{APPID}.acf'
        try:
            state = vdf(manifest.read_text(errors='replace')).get('AppState') or {}
        except OSError:
            continue
        folder = str(state.get('installdir') or 'Counter-Strike Global Offensive')
        if '/' in folder or folder in ('', '.', '..'):
            continue
        cfg = library / 'steamapps' / 'common' / folder / 'game' / 'csgo' / 'cfg'
        if cfg.is_dir():
            folders.append(cfg)
    return folders


def install(port, found=None):
    folders = cfg_folders(found)
    if not folders:
        return dict(state='missing', path='', token='')
    target = folders[0] / NAME
    try:
        old = target.read_text(errors='replace') if target.is_file() else ''
        match = TOKEN.search(old)
        token = match.group(1) if match else secrets.token_hex(16)
        text = config(port, token)
        if old != text:
            target.write_text(text)
        return dict(state='installed', path=str(target), token=token)
    except OSError as error:
        return dict(state='error', path=str(target), token='', reason=str(error)[:200])


def remove(found=None):
    removed = False
    for folder in cfg_folders(found):
        try:
            (folder / NAME).unlink()
            removed = True
        except FileNotFoundError:
            continue
        except OSError as error:
            return dict(state='error', reason=str(error)[:200])
    return dict(state='removed' if removed else 'missing')


def accepted(body, token):
    """The posted state when it carries the token, else None."""
    try:
        data = json.loads(body)
    except ValueError:
        return None
    if not isinstance(data, dict) or not isinstance(data.get('auth'), dict) or data['auth'].get('token') != token:
        return None
    return data


def serve(port, token, out=sys.stdout):
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):  # noqa: N802 - http.server's name
            length = int(self.headers.get('Content-Length') or 0)
            data = accepted(self.rfile.read(length), token) if 0 < length <= MAX_BODY else None
            self.send_response(200 if data else 403)
            self.end_headers()
            if data:
                out.write(json.dumps(data, separators=(',', ':')) + '\n')
                out.flush()

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


def main(argv):
    if argv[:1] == ['install'] and len(argv) <= 2:
        print(json.dumps(install(int(argv[1]) if len(argv) == 2 and argv[1].isdigit() else 31377)))
        return 0
    if argv == ['remove']:
        print(json.dumps(remove()))
        return 0
    if len(argv) == 3 and argv[0] == 'serve' and argv[1].isdigit() and re.fullmatch(r'[A-Za-z0-9]{16,64}', argv[2]):
        try:
            return serve(int(argv[1]), argv[2])
        except OSError as error:
            print(f'pentad_gsi: cannot listen on port {argv[1]}: {error}', file=sys.stderr)
            return 3
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
