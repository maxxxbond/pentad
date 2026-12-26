#!/usr/bin/env python3
"""Marks on the replay timeline (quickshell/logic/timeline.mjs, services/InstantReplay.qml).

A mark is one moment of play worth finding again in a clip: a highlight a game adapter caught, a
mark the player placed, a loud moment on the microphone, a voice note, a screenshot, or a stutter,
error or crash from the game diagnostics (tools/pentad_game_diag.py). Marks are lines of JSON in
$XDG_STATE_HOME/pentad/timeline/*.jsonl:

    {"t": unix ms, "kind": "player", "label": "Marked", "source": "player", "detail": {...}}

Every writer appends to a file of its own; readers take every file and pick marks by time, so a
writer never needs to know which clip a mark lands in. A clip finds its marks when it is opened,
since some (stutters) are written only after the game closed.

  pentad_timeline.py mark KIND LABEL [--detail JSON] [--at MS] [--source NAME]
        Appends a mark to marks-<local date>.jsonl; files older than KEEP_DAYS go.
  pentad_timeline.py read --from MS --to MS
        Prints the marks between the two times as a JSON array, oldest first.
  pentad_timeline.py note PATH
        Records a voice note from the default microphone into PATH (Ogg) until SIGINT; the shell
        stops it after 30 s at the latest and then writes its mark.
  pentad_timeline.py shout
        Listens to the default microphone (pw-record) while it runs and marks every moment much
        louder than the room around it. Only levels are worked out; no sound is kept.

Labels and details come from games and other programs: they are only stored and shown, never run.
"""
import argparse
import array
import json
import math
import os
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
TIMELINE = Path(os.environ.get('XDG_STATE_HOME') or HOME / '.local/state') / 'pentad' / 'timeline'
KINDS = ('highlight', 'player', 'shout', 'note', 'shot', 'stutter', 'error', 'crash', 'state')
KEEP_DAYS = 30
LABEL_MAX = 80
DETAIL_MAX = 2000
LINE_MAX = 4000
FILE_MAX = 4 * 1024 * 1024
READ_MAX = 2000

# The microphone, read as 16 kHz mono 16-bit samples in windows of 100 ms.
RATE = 16000
WINDOW = RATE // 10
# A shout: this many dB above the room (the median of the last QUIET_WINDOWS), never below FLOOR_DB,
# for at least HOLD_WINDOWS in a row; then nothing for COOLDOWN_S.
ABOVE_DB = 18.0
FLOOR_DB = -22.0
HOLD_WINDOWS = 3
QUIET_WINDOWS = 300
COOLDOWN_S = 20.0


def clean_text(value, limit):
    text = ''.join(ch for ch in str(value or '') if ch >= ' ' and ch != '\x7f').strip()
    return text[:limit]


def make_mark(kind, label, at_ms, source='', detail=None):
    if kind not in KINDS:
        raise ValueError(f'unknown kind {kind!r}')
    mark = {'t': int(at_ms), 'kind': kind, 'label': clean_text(label, LABEL_MAX) or kind.capitalize(),
            'source': clean_text(source, 40) or kind}
    if detail:
        if not isinstance(detail, dict):
            raise ValueError('detail must be an object')
        if len(json.dumps(detail)) > DETAIL_MAX:
            raise ValueError('detail is too long')
        mark['detail'] = detail
    return mark


def prune(folder, now):
    limit = now - KEEP_DAYS * 86400
    for path in Path(folder).glob('*.jsonl'):
        try:
            if path.stat().st_mtime < limit:
                path.unlink()
        except OSError:
            pass


def append(mark, folder=TIMELINE, now=None):
    now = time.time() if now is None else now
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    day = time.strftime('%Y-%m-%d', time.localtime(mark['t'] / 1000))
    path = folder / f'marks-{day}.jsonl'
    with open(path, 'a', encoding='utf-8') as handle:
        handle.write(json.dumps(mark, ensure_ascii=False) + '\n')
    prune(folder, now)
    return path


def valid(mark):
    return (isinstance(mark, dict) and isinstance(mark.get('t'), (int, float)) and not isinstance(mark.get('t'), bool)
            and math.isfinite(mark['t']) and mark.get('kind') in KINDS)


def read(start_ms, end_ms, folder=TIMELINE):
    found = []
    folder = Path(folder)
    if not folder.is_dir():
        return found
    for path in sorted(folder.glob('*.jsonl')):
        try:
            if path.stat().st_size > FILE_MAX:
                continue
            # A file last written before the stretch began holds nothing in it.
            if path.stat().st_mtime * 1000 < start_ms:
                continue
            lines = path.read_text(encoding='utf-8', errors='replace').splitlines()
        except OSError:
            continue
        for line in lines:
            if len(line) > LINE_MAX:
                continue
            try:
                mark = json.loads(line)
            except ValueError:
                continue
            if not valid(mark) or not start_ms <= mark['t'] <= end_ms:
                continue
            item = {'t': int(mark['t']), 'kind': mark['kind'], 'label': clean_text(mark.get('label'), LABEL_MAX),
                    'source': clean_text(mark.get('source'), 40)}
            if isinstance(mark.get('detail'), dict):
                item['detail'] = mark['detail']
            found.append(item)
    found.sort(key=lambda mark: mark['t'])
    return found[:READ_MAX]


def level_db(samples):
    """The loudness of a window of 16-bit samples, in dB below full scale."""
    if not samples:
        return -120.0
    power = sum(value * value for value in samples) / len(samples)
    return 10 * math.log10(power / (32768.0 * 32768.0)) if power > 0 else -120.0


class ShoutFinder:
    """Takes window levels one by one; returns the time a shout began once it has lasted long enough."""

    def __init__(self):
        self.quiet = []
        self.run = 0
        self.run_start = 0.0
        self.last = -1e9

    def room(self):
        if not self.quiet:
            return -60.0
        ordered = sorted(self.quiet)
        return ordered[len(ordered) // 2]

    def take(self, level, at):
        loud = level >= max(FLOOR_DB, self.room() + ABOVE_DB)
        found = None
        if loud:
            if self.run == 0:
                self.run_start = at
            self.run += 1
            if self.run == HOLD_WINDOWS and at - self.last >= COOLDOWN_S:
                found = self.run_start
                self.last = at
        else:
            self.run = 0
            self.quiet.append(level)
            if len(self.quiet) > QUIET_WINDOWS:
                self.quiet.pop(0)
        return found


def shout(folder=TIMELINE):
    command = ['pw-record', '--rate', str(RATE), '--channels', '1', '--format', 's16', '-']
    try:
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    except OSError:
        print(json.dumps({'ok': False, 'reason': 'missing-pw-record'}))
        return 1
    finder = ShoutFinder()
    began = time.time()
    count = 0
    try:
        while True:
            chunk = process.stdout.read(WINDOW * 2)
            if not chunk or len(chunk) < WINDOW * 2:
                break
            samples = array.array('h')
            samples.frombytes(chunk)
            if sys.byteorder == 'big':
                samples.byteswap()
            at = began + count / 10.0
            count += 1
            start = finder.take(level_db(samples), at)
            if start is not None:
                mark = make_mark('shout', 'Loud moment', start * 1000, 'microphone')
                append(mark, folder)
                # The shell takes a small picture of the moment (services/InstantReplay.qml).
                print(json.dumps(mark), flush=True)
    except KeyboardInterrupt:
        pass
    finally:
        process.terminate()
    return 0


def note(path):
    target = Path(path)
    if target.suffix != '.ogg' or not target.is_absolute():
        print(json.dumps({'ok': False, 'reason': 'bad-path'}))
        return 2
    target.parent.mkdir(parents=True, exist_ok=True)
    command = ['pw-record', '--channels', '1', '--rate', '48000', str(target)]
    try:
        os.execvp(command[0], command)
    except OSError:
        print(json.dumps({'ok': False, 'reason': 'missing-pw-record'}))
        return 127


def main(argv):
    parser = argparse.ArgumentParser(prog='pentad_timeline.py')
    sub = parser.add_subparsers(dest='command', required=True)
    mark = sub.add_parser('mark')
    mark.add_argument('kind', choices=KINDS)
    mark.add_argument('label')
    mark.add_argument('--detail', default='')
    mark.add_argument('--at', type=float, default=None)
    mark.add_argument('--source', default='')
    reader = sub.add_parser('read')
    reader.add_argument('--from', dest='start', type=float, required=True)
    reader.add_argument('--to', dest='end', type=float, required=True)
    noter = sub.add_parser('note')
    noter.add_argument('path')
    sub.add_parser('shout')
    args = parser.parse_args(argv[1:])
    if args.command == 'mark':
        try:
            detail = json.loads(args.detail) if args.detail else None
            item = make_mark(args.kind, args.label, args.at if args.at is not None else time.time() * 1000,
                             args.source, detail)
            append(item)
        except (ValueError, OSError) as error:
            print(json.dumps({'ok': False, 'reason': str(error)}))
            return 1
        print(json.dumps({'ok': True, 'mark': item}))
        return 0
    if args.command == 'read':
        print(json.dumps(read(args.start, args.end)))
        return 0
    if args.command == 'note':
        return note(args.path)
    return shout()


if __name__ == '__main__':
    sys.exit(main(sys.argv))
