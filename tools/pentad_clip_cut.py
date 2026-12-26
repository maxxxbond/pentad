#!/usr/bin/env python3
"""Cuts a saved replay clip down to the stretch chosen in the game hub (quickshell/services/InstantReplay.qml).

  pentad_clip_cut.py PATH --back S --length S --end MS

The stretch starts S seconds before the clip's end and is --length seconds long; --end is the moment it
ends, in unix ms. The streams are copied, not encoded again, so this takes a moment and loses nothing.
The result stands beside PATH under the recorder's own kind of name with the time the stretch ends
(Replay_2026-12-17_21-40-12.mp4), and that is its file time too, so the marks on the replay timeline
still find their place in it. PATH is deleted once the result is whole. Prints {"ok": true, "path": …}
or {"ok": false, "reason": …}; on failure PATH is left as it was.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FFMPEG = ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error']
# A name already taken moves on by a second, at most this often.
NAME_TRIES = 120


def duration(path, run=subprocess.run):
    out = run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', str(path)],
              capture_output=True, text=True, timeout=60).stdout.strip()
    return float(out)


def stretch(total, back, length):
    """The stretch's start and length inside a clip `total` seconds long, or None when nothing of it is there."""
    start = total - back
    end = min(total, start + length)
    start = max(0.0, start)
    return (start, end - start) if end - start >= 0.5 else None


def free_name(path, end):
    """The clip's new name: its prefix with the time the stretch ends. One taken here or in a game's
    folder beside it moves on by a second, because the clip is sorted into such a folder next."""
    prefix = path.name.split('_')[0]
    for step in range(NAME_TRIES):
        name = prefix + time.strftime('_%Y-%m-%d_%H-%M-%S', time.localtime(end + step)) + path.suffix
        if name == path.name:
            return path
        if not (path.parent / name).exists() and not any(path.parent.glob('*/' + name)):
            return path.parent / name
    return path


def cut(path, back, length, end_ms, run=subprocess.run):
    path = Path(path)
    try:
        part = stretch(duration(path, run), back, length)
    except (OSError, ValueError, subprocess.SubprocessError):
        return dict(ok=False, reason='unreadable')
    if part is None:
        return dict(ok=False, reason='gone')
    handle, temporary = tempfile.mkstemp(prefix='.pentad-cut-', suffix=path.suffix, dir=path.parent)
    os.close(handle)
    try:
        result = run([*FFMPEG, '-y', '-ss', f'{part[0]:.3f}', '-i', str(path), '-t', f'{part[1]:.3f}', '-map', '0',
                      '-map_metadata', '0', '-c', 'copy', '-movflags', '+faststart', temporary],
                     capture_output=True, text=True, timeout=3600)
        if result.returncode != 0 or os.path.getsize(temporary) == 0:
            return dict(ok=False, reason=(result.stderr or 'ffmpeg failed').strip()[:200])
        os.chmod(temporary, path.stat().st_mode & 0o777)
        os.utime(temporary, (end_ms / 1000, end_ms / 1000))
        target = free_name(path, end_ms / 1000)
        os.replace(temporary, target)
        if target != path:
            path.unlink()
        return dict(ok=True, path=str(target))
    except (OSError, subprocess.SubprocessError) as error:
        return dict(ok=False, reason=str(error)[:200])
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main(argv):
    parser = argparse.ArgumentParser(prog='pentad_clip_cut.py')
    parser.add_argument('path')
    parser.add_argument('--back', type=float, required=True)
    parser.add_argument('--length', type=float, required=True)
    parser.add_argument('--end', type=float, required=True)
    args = parser.parse_args(argv)
    result = cut(args.path, args.back, args.length, args.end)
    print(json.dumps(result))
    return 0 if result['ok'] else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
