"""Bounded resource checks and optional desktop entry launches for Modes.

No document writes: services/Modes.qml owns the journal through Config.
"""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))
from pentad_i18n import Text


def payload(args):
    args = [arg for arg in args if arg != '--json']
    if len(args) > 1:
        raise ValueError('Usage: pentad mode [list|NAME|off|retry]')
    name = args[0] if args else 'list'
    if not name or len(name) > 64 or any(ord(char) < 32 for char in name):
        raise ValueError('Usage: pentad mode [list|NAME|off|retry]')
    return {'action': name if name in ('list', 'off', 'retry') else 'on',
            **({'name': name} if name not in ('list', 'off', 'retry') else {})}


def show(text, as_json=False):
    t = Text.from_env(os.environ)
    try:
        reply = json.loads(text)
    except ValueError:
        reply = {'ok': False}
    if as_json:
        print(json.dumps(reply, ensure_ascii=False))
    elif reply.get('ok') is not True:
        print(t('Modes unavailable'), file=sys.stderr)
    elif 'modes' in reply:
        for mode in reply['modes']:
            print((' * ' if mode['id'] == reply.get('activeId') else '   ') + mode['name'] + ' (' + mode['id'] + ')')
        if reply.get('error'):
            print(reply['error'], file=sys.stderr)
        for item in reply.get('skipped', []):
            print(t('Skipped {part}: {name}', part=t({'apps': 'Apps', 'layout': 'Layout', 'wallpaper': 'Wallpaper', 'dnd': 'Do not disturb'}.get(item['part'], item['part'])), name=item['value']), file=sys.stderr)
    else:
        print(t('Switching modes…'))
    return 0 if reply.get('ok') is True else 1


def request(value):
    if value.get("operation") == "picture":
        path = value.get("path")
        if not isinstance(path, str) or len(path) > 4096 or not path.startswith(("/", "~/")):
            return {"ok": False}
        return {"ok": os.path.isfile(os.path.expanduser(path)) and os.access(os.path.expanduser(path), os.R_OK)}
    if value.get("operation") == "launch":
        ids = value.get("apps")
        if not isinstance(ids, list) or len(ids) > 12 or not all(isinstance(item, str) and
                re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,176}\.desktop", item) for item in ids):
            return {"ok": False}
        skipped = []
        launcher = shutil.which("gtk-launch")
        for desktop_id in ids:
            if not launcher:
                skipped.append(desktop_id)
                continue
            try:
                result = subprocess.run([launcher, "--", desktop_id], stdin=subprocess.DEVNULL,
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
                if result.returncode:
                    skipped.append(desktop_id)
            except (OSError, subprocess.TimeoutExpired):
                skipped.append(desktop_id)
        return {"ok": True, "skipped": skipped}
    return {"ok": False}


if __name__ == "__main__":
    if len(sys.argv) > 1:
        if sys.argv[1] == 'payload':
            if '--help' in sys.argv[2:]:
                print('Usage: pentad mode [list|NAME|off|retry] [--json]')
                sys.exit(0)
            try:
                print(json.dumps(payload(sys.argv[2:])))
                sys.exit(0)
            except ValueError as error:
                print(error, file=sys.stderr)
                sys.exit(2)
        if sys.argv[1] == 'show':
            sys.exit(show(sys.stdin.read(65536), '--json' in sys.argv[2:]))
        sys.exit(2)
    def interrupted(signum, frame):
        raise InterruptedError('Mode request stopped')

    signal.signal(signal.SIGTERM, interrupted)
    try:
        value = json.loads(sys.stdin.readline(65537))
        reply = request(value) if isinstance(value, dict) else {"ok": False}
    except (ValueError, OSError):
        reply = {"ok": False}
    print(json.dumps(reply))
