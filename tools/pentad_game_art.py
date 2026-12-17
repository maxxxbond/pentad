#!/usr/bin/env python3
"""Art and progress for a game's page in the game hub (quickshell/services/GameLaunch.qml).

  pentad_game_art.py status             {"cutouts": true|false}: whether the cut-out model is here.
  pentad_game_art.py setup              downloads the cut-out model into Pentad's own folder (a
                                        Python environment with rembg and the ISNet model, about
                                        400 MB); prints {"progress": 0..1} lines, then {"done": true}.
  pentad_game_art.py cutout PICTURE     the characters of a game's wide art with the background taken
                                        away, as a PNG in Pentad's cache: {"cutout": "/path.png"}, or
                                        {"cutout": "", "reason": "missing"|"poor"|"failed"}.
  pentad_game_art.py achievements APPID the Steam achievements of that game as Steam keeps them on this
                                        PC: {"total": 52, "unlocked": 23, "progress": [{"name", "value",
                                        "max"}]} (the locked ones that count towards a number, nearest
                                        first), or {} when Steam has nothing for it.

The cut-out runs once per picture and is kept; a picture whose cut-out would not stand out of the
frame (nothing at the bottom edge, nothing near the top, almost all or almost nothing kept) is
marked poor and the hub shows the art inside its frame. Achievements are read from Steam's own
stats cache (appcache/stats), with no account key and nothing sent anywhere.
"""
import hashlib
import json
import locale
import os
import struct
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
CACHE = Path(os.environ.get('XDG_CACHE_HOME') or HOME / '.cache') / 'pentad' / 'game-art'
DATA = Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share') / 'pentad' / 'cutout'
VENV_PYTHON = DATA / 'venv' / 'bin' / 'python3'
MODELS = DATA / 'models'
MODEL = 'isnet-general-use'
REMBG = 'rembg[cpu]>=2.0.60,<3'
STEAM_ROOTS = ('.local/share/Steam', '.steam/steam', '.steam/root',
               '.var/app/com.valvesoftware.Steam/.local/share/Steam')
MAX_STATS_BYTES = 8 * 1024 * 1024
# Steam's language names for the locales Pentad has translations or users for; English otherwise.
STEAM_LANGUAGES = {
    'uk': 'ukrainian', 'de': 'german', 'fr': 'french', 'es': 'spanish', 'it': 'italian',
    'pl': 'polish', 'pt': 'portuguese', 'ru': 'russian', 'ja': 'japanese', 'ko': 'koreana',
    'zh': 'schinese', 'tr': 'turkish', 'cs': 'czech', 'nl': 'dutch', 'sv': 'swedish',
}


def emit(value):
    print(json.dumps(value, ensure_ascii=False), flush=True)


# ---- cut-outs ----

def has_model():
    # rembg keeps a model in <home>/models/<name>/ (older versions: right in <home>).
    try:
        return VENV_PYTHON.is_file() and any(MODELS.rglob(f'{MODEL}.onnx'))
    except OSError:
        return False


def cache_path(picture):
    stat = picture.stat()
    key = hashlib.sha1(f'{picture.resolve()}|{stat.st_size}|{int(stat.st_mtime)}'.encode()).hexdigest()[:20]
    return CACHE / f'{key}.png', CACHE / f'{key}.poor'


def judge(alpha, width, height):
    """Whether a cut-out mask (bytes, one per pixel) stands out of a frame: why not, or ''."""
    solid = [value >= 128 for value in alpha]
    kept = sum(solid) / max(1, len(solid))
    if kept < 0.02 or kept > 0.6:
        return 'poor'
    # The frame cuts the characters at its bottom edge, so they must stand on it.
    bottom = sum(solid[(height - 1) * width:])
    if bottom < width * 0.01:
        return 'poor'
    # And they must reach up into the top third, or nothing rises over the frame.
    top_rows = max(1, height // 3)
    if not any(solid[:top_rows * width]):
        return 'poor'
    return ''


def run_cut(source, target):
    """In the model's environment: cut `source` out to `target`; prints '' or why not."""
    os.environ.setdefault('U2NET_HOME', str(MODELS))
    from PIL import Image  # pylint: disable=import-outside-toplevel
    from rembg import new_session, remove  # pylint: disable=import-outside-toplevel
    picture = Image.open(source).convert('RGB')
    # The model sees about 1024 px; a 3840 px hero is cut at half size and the mask scaled back.
    work = picture if picture.width <= 1920 else picture.resize((1920, round(picture.height * 1920 / picture.width)))
    cut = remove(work, session=new_session(MODEL))
    mask = cut.getchannel('A')
    small = mask.resize((160, max(1, round(160 * mask.height / mask.width))))
    reason = judge(small.tobytes(), small.width, small.height)
    if reason:
        print(reason)
        return
    if work is not picture:
        mask = mask.resize(picture.size, Image.LANCZOS)
    picture.putalpha(mask)
    box = mask.getbbox()
    # Kept the size of the art, so the cut-out lies exactly over it.
    picture.save(target, optimize=False)
    print('' if box else 'poor')


def cutout(path):
    picture = Path(path)
    if not picture.is_file():
        return {'cutout': '', 'reason': 'failed'}
    target, poor = cache_path(picture)
    if target.is_file():
        return {'cutout': str(target)}
    if poor.is_file():
        return {'cutout': '', 'reason': 'poor'}
    if not has_model():
        return {'cutout': '', 'reason': 'missing'}
    CACHE.mkdir(parents=True, exist_ok=True)
    partial = target.with_suffix('.part.png')
    env = dict(os.environ, U2NET_HOME=str(MODELS), OMP_NUM_THREADS='2')
    try:
        done = subprocess.run([str(VENV_PYTHON), '-I', str(Path(__file__).resolve()), '_cut', str(picture), str(partial)],
                              capture_output=True, text=True, timeout=180, env=env, check=False)
    except (OSError, subprocess.SubprocessError):
        return {'cutout': '', 'reason': 'failed'}
    reason = done.stdout.strip().splitlines()[-1] if done.stdout.strip() else ('failed' if done.returncode else '')
    if done.returncode == 0 and reason == '' and partial.is_file():
        partial.replace(target)
        return {'cutout': str(target)}
    partial.unlink(missing_ok=True)
    if reason == 'poor':
        poor.touch()
        return {'cutout': '', 'reason': 'poor'}
    return {'cutout': '', 'reason': 'failed'}


def setup():
    DATA.mkdir(parents=True, exist_ok=True)
    steps = [
        ([sys.executable, '-m', 'venv', str(DATA / 'venv')], 0.1),
        ([str(VENV_PYTHON), '-m', 'pip', 'install', '--quiet', '--disable-pip-version-check', REMBG], 0.7),
        ([str(VENV_PYTHON), '-c', f'from rembg import new_session; new_session({MODEL!r})'], 1.0),
    ]
    env = dict(os.environ, U2NET_HOME=str(MODELS))
    for command, progress in steps:
        if command[0] == sys.executable and VENV_PYTHON.is_file():
            emit({'progress': progress})
            continue
        try:
            done = subprocess.run(command, capture_output=True, text=True, timeout=1800, env=env, check=False)
        except (OSError, subprocess.SubprocessError):
            emit({'done': False, 'error': 'failed'})
            return 1
        if done.returncode != 0:
            network = any(word in done.stderr.lower() for word in ('connection', 'resolve', 'network', 'timed out'))
            emit({'done': False, 'error': 'network' if network else 'failed'})
            return 1
        emit({'progress': progress})
    emit({'done': has_model()})
    return 0 if has_model() else 1


# ---- Steam achievements ----

def read_kv(data):
    """Steam's binary KeyValues: nested dicts of str/int/float."""
    position = 0

    def text():
        nonlocal position
        end = data.index(b'\0', position)
        value = data[position:end].decode('utf-8', 'replace')
        position = end + 1
        return value

    def table(depth):
        nonlocal position
        if depth > 32:
            raise ValueError('too deep')
        out = {}
        while position < len(data):
            kind = data[position]
            position += 1
            if kind in (0x08, 0x0B):
                return out
            key = text()
            if kind == 0x00:
                out[key] = table(depth + 1)
            elif kind == 0x01:
                out[key] = text()
            elif kind in (0x02, 0x04, 0x06):
                out[key] = struct.unpack_from('<i', data, position)[0]
                position += 4
            elif kind == 0x03:
                out[key] = struct.unpack_from('<f', data, position)[0]
                position += 4
            elif kind in (0x07, 0x0A):
                out[key] = struct.unpack_from('<q', data, position)[0]
                position += 8
            else:
                raise ValueError(f'unknown type {kind}')
        return out

    return table(0)


def number(value, default=0):
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def language():
    for name in ('LC_ALL', 'LC_MESSAGES', 'LANG'):
        value = os.environ.get(name, '')
        if value and value not in ('C', 'POSIX'):
            return STEAM_LANGUAGES.get(value.split('_')[0].split('.')[0].lower(), 'english')
    code = (locale.getlocale()[0] or 'en').split('_')[0].lower()
    return STEAM_LANGUAGES.get(code, 'english')


def localized(value, wanted):
    if isinstance(value, dict):
        for key in (wanted, 'english'):
            if isinstance(value.get(key), str) and value[key].strip():
                return value[key].strip()
        return next((entry.strip() for entry in value.values() if isinstance(entry, str) and entry.strip()), '')
    return value.strip() if isinstance(value, str) else ''


def stats_folders():
    seen = []
    for name in STEAM_ROOTS:
        folder = HOME / name / 'appcache' / 'stats'
        try:
            real = folder.resolve()
        except OSError:
            continue
        if real.is_dir() and real not in seen:
            seen.append(real)
    return seen


def load(path):
    try:
        if path.stat().st_size > MAX_STATS_BYTES:
            return {}
        return read_kv(path.read_bytes())
    except (OSError, ValueError, struct.error, IndexError):
        return {}


def summarize(schema, user, wanted='english'):
    """The achievements of one game from its schema and the player's stats (both read_kv output)."""
    game = next((entry for entry in schema.values() if isinstance(entry, dict) and isinstance(entry.get('stats'), dict)), None)
    if not game:
        return {}
    cache = user.get('cache', user) if isinstance(user, dict) else {}
    # The player's numbers by the stat's API name, for the achievements that count towards one.
    values = {}
    for stat_id, stat in game['stats'].items():
        if isinstance(stat, dict) and number(stat.get('type_int', stat.get('type'))) in (1, 2):
            data = cache.get(stat_id)
            if isinstance(stat.get('name'), str):
                values[stat['name']] = data.get('data', 0) if isinstance(data, dict) else 0
    total = unlocked = 0
    progress, locked = [], []
    for stat_id, stat in game['stats'].items():
        if not isinstance(stat, dict) or number(stat.get('type_int', stat.get('type'))) not in (4, 5):
            continue
        bits = stat.get('bits')
        if not isinstance(bits, dict):
            continue
        data = cache.get(stat_id)
        mask = number(data.get('data')) if isinstance(data, dict) else 0
        for bit_key, bit in bits.items():
            if not isinstance(bit, dict):
                continue
            total += 1
            index = number(bit.get('bit', bit_key), -1)
            if 0 <= index < 32 and mask & (1 << index):
                unlocked += 1
                continue
            display = bit.get('display') if isinstance(bit.get('display'), dict) else {}
            name = localized(display.get('name'), wanted) or str(bit.get('name') or '')
            # A hidden achievement keeps its name until it is unlocked, as in Steam.
            if not name or number(display.get('hidden')):
                continue
            rule = bit.get('progress')
            target = number(rule.get('max_val')) if isinstance(rule, dict) else 0
            operand = rule.get('value', {}).get('operand1') if isinstance(rule, dict) and isinstance(rule.get('value'), dict) else None
            if target > 0 and operand in values:
                value = max(0, min(target, number(values[operand])))
                progress.append({'name': name, 'value': value, 'max': target})
            else:
                locked.append({'name': name, 'description': localized(display.get('desc'), wanted)})
    if not total:
        return {}
    progress.sort(key=lambda entry: (-entry['value'] / entry['max'], entry['name']))
    # Achievements that Steam keeps no count for: in the game's own order.
    return {'total': total, 'unlocked': unlocked, 'progress': progress[:3], 'locked': locked[:3]}


def achievements(appid):
    if not appid.isdigit():
        return {}
    for folder in stats_folders():
        schema = load(folder / f'UserGameStatsSchema_{appid}.bin')
        if not schema:
            continue
        players = sorted(folder.glob(f'UserGameStats_*_{appid}.bin'), key=lambda path: path.stat().st_mtime, reverse=True)
        return summarize(schema, load(players[0]) if players else {}, language())
    return {}


def main(argv):
    if len(argv) == 2 and argv[1] == 'status':
        emit({'cutouts': has_model()})
        return 0
    if len(argv) == 2 and argv[1] == 'setup':
        return setup()
    if len(argv) == 3 and argv[1] == 'cutout':
        emit(cutout(argv[2]))
        return 0
    if len(argv) == 3 and argv[1] == 'achievements':
        emit(achievements(argv[2]))
        return 0
    if len(argv) == 4 and argv[1] == '_cut':
        run_cut(argv[2], argv[3])
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
