#!/usr/bin/env python3
"""Blurs what was private out of a saved clip or recording (quickshell/services/InstantReplay.qml).

  pentad_redact.py PATH BOXES   BOXES is a JSON list of {"from", "to", "x", "y", "width", "height"}
                                in seconds and the video's pixels: notification popups and password
                                prompts that showed while the clip was recorded. The picture is
                                encoded again with those boxes blurred while they showed, the sound
                                tracks are copied, and the result replaces PATH. Prints {"ok": true}
                                or {"ok": false, "reason": …}; on failure PATH is left as it was.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pentad_tool_media import redact_graph  # noqa: E402

FFMPEG = ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error']


def size(path, run=subprocess.run):
    out = run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height', '-of', 'csv=p=0', str(path)],
              capture_output=True, text=True, timeout=30).stdout.strip()
    width, height = (int(value) for value in out.split(',')[:2])
    return width, height


def redact(path, boxes, run=subprocess.run):
    path = Path(path)
    try:
        width, height = size(path, run)
    except (OSError, ValueError, subprocess.SubprocessError):
        return dict(ok=False, reason='unreadable')
    graph, last = redact_graph(boxes, width, height)
    if not graph:
        return dict(ok=False, reason='nothing')
    handle, temporary = tempfile.mkstemp(prefix='.pentad-private-', suffix=path.suffix, dir=path.parent)
    os.close(handle)
    try:
        result = run([*FFMPEG, '-y', '-i', str(path), '-filter_complex', graph, '-map', last, '-map', '0:a?',
                      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p', '-c:a', 'copy',
                      '-movflags', '+faststart', temporary], capture_output=True, text=True, timeout=3600)
        if result.returncode != 0:
            return dict(ok=False, reason=(result.stderr or 'ffmpeg failed').strip()[:200])
        os.replace(temporary, path)
        return dict(ok=True)
    except (OSError, subprocess.SubprocessError) as error:
        return dict(ok=False, reason=str(error)[:200])
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main(argv):
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        boxes = json.loads(argv[1])
    except ValueError:
        boxes = None
    result = redact(argv[0], boxes) if isinstance(boxes, list) else dict(ok=False, reason='invalid boxes')
    print(json.dumps(result))
    return 0 if result['ok'] else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
