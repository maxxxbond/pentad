#!/usr/bin/env python3
"""Local replay editor audio probe and leased, seekable preview (no original is modified).

probe ABSOLUTE_CLIP -> one JSON reply. preview ABSOLUTE_CLIP MIX_JSON [SOURCE_ID] -> a ready
JSON URI. Keep stdin open for the entire preview; close it (or SIGTERM) to cancel, including
while FFmpeg is still working. All temporary outputs stay out of the capture library.
"""
import contextlib
import fcntl
import json
import os
import re
import signal
import shutil
import stat
import sys
import tempfile
import time
from pathlib import Path

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.append(_HERE)

from pentad_tool_core import Cancelled, ToolError, _cancel, run
from pentad_tool_media import FFMPEG, REPLAY_INPUT, check_audio_source, replay_tracks, selected_audio_graph


def _clip(name):
    path = Path(name)
    if not path.is_absolute() or path.suffix.lower() not in {'.mp4', '.mkv', '.mov', '.webm', '.flv'}:
        raise ToolError('Choose a local replay or recording.')
    if not path.is_file():
        raise ToolError('The clip is no longer available.')
    return path.resolve(strict=True)


def probe(path):
    ident = check_audio_source(path, None)
    tracks = replay_tracks(path)
    # Metadata from the actual capture session, if this is still the exact finalized file.
    try:
        from pentad_capture_audio_roles import capture_audio_roles
    except ModuleNotFoundError as error:
        if error.name != 'pentad_capture_audio_roles':
            raise
    else:
        roles = capture_audio_roles(path, len(tracks))
        if len(roles) == len(tracks):
            for track, role in zip(tracks, roles):
                if role in ('game', 'system', 'mic'):
                    track['role'] = role
    check_audio_source(path, ident)
    return {'ok': True, 'tracks': tracks, 'sourceId': ident}


def _cache_folder():
    root = Path(os.environ.get('XDG_CACHE_HOME') or Path.home() / '.cache')
    if not root.is_absolute():
        root = Path.home() / '.cache'
    folder = root / 'pentad' / 'replay-preview'
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = folder.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ToolError('The replay preview cache is not private.')
    return folder


def _reap_abandoned(folder):
    # Ordinary EOF/SIGTERM removes immediately. A hard-killed app cannot run finally; only reap
    # our old regular files, never a live lease (even one paused overnight), symlink, or user clip.
    cutoff = time.time() - 600
    for path in folder.glob('mix-*.mkv'):
        if not re.fullmatch(r'mix-[a-zA-Z0-9_]{8}\.mkv', path.name):
            continue
        try:
            with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb') as handle:
                info = os.fstat(handle.fileno())
                if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1
                        or info.st_mtime >= cutoff):
                    continue
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                if os.path.samestat(info, path.lstat()):
                    path.unlink()
        except OSError:
            pass


@contextlib.contextmanager
def _leased_mix():
    folder = _cache_folder()
    _reap_abandoned(folder)
    fd, filename = tempfile.mkstemp(prefix='mix-', suffix='.mkv', dir=folder)
    path = Path(filename)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield path
    finally:
        try:
            if os.path.samestat(os.fstat(fd), path.lstat()):
                path.unlink()
        except FileNotFoundError:
            pass
        finally:
            os.close(fd)


def _reply(response):
    print(json.dumps(response, ensure_ascii=False, separators=(',', ':')), flush=True)


def preview(path, raw, expected):
    if len(raw) > 8192:
        raise ToolError('Invalid audio mix')
    ident = check_audio_source(path, expected)
    release = sys.stdin.fileno()
    graph = selected_audio_graph(json.loads(raw), replay_tracks(path, cancel_fd=release))
    if not graph:
        raise ToolError('No audible tracks were selected.')  # the editor plays the original muted
    with _leased_mix() as output:
        # Long high-bitrate replays can be several GiB. Never start a full remux on an almost
        # full volume; a solo native track or muted playback still needs no temporary storage.
        if shutil.disk_usage(output.parent).free < path.stat().st_size + 64 * 1024 * 1024:
            raise ToolError('Not enough space for a mixed preview. Play one track or free some space.')
        # One player and one timeline, including seeking. Copy compressed video packets directly;
        # encode only selected audio, into the sole/default stream. Never open the original for write.
        run([*FFMPEG, *REPLAY_INPUT, '-i', str(path), '-map', '0:v:0', '-filter_complex', graph,
             '-map', '[a]', '-map_metadata', '-1', '-map_chapters', '-1', '-c:v', 'copy', '-c:a', 'aac',
             '-b:a', '160k', '-disposition:a:0', 'default', '-f', 'matroska', '-y', str(output)],
            None, 3600, cancel_fd=release)
        check_audio_source(path, ident)
        _reply({'ok': True, 'uri': output.as_uri()})
        os.read(release, 1)  # EOF or explicit release; this process owns the file until then.


def main(argv):
    signal.signal(signal.SIGTERM, _cancel)
    signal.signal(signal.SIGINT, _cancel)
    try:
        if len(argv) == 2 and argv[0] == 'probe':
            _reply(probe(_clip(argv[1])))
        elif len(argv) in (3, 4) and argv[0] == 'preview':
            preview(_clip(argv[1]), argv[2], argv[3] if len(argv) == 4 else None)
        else:
            raise ToolError('Invalid replay audio request.')
    except (Cancelled, BrokenPipeError):
        return 0
    except (ToolError, ValueError, OSError) as error:
        _reply({'ok': False, 'reason': str(error)[:300] or 'Could not prepare replay audio.'})
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
