"""Synthetic, local-only proof: inspect decoded sound, not simply the number of streams."""
import contextlib
import hashlib
import json
import math
import os
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from urllib.parse import unquote, urlsplit
from unittest import mock

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
if str(TOOLS) not in sys.path:
    sys.path.append(str(TOOLS))
import pentad_replay_audio as audio
from pentad_file_tool import execute
from pentad_tool_core import ToolError
from pentad_tool_media import selected_audio_graph


class MixRules(unittest.TestCase):
    def test_explicit_mute_and_invalid_selections(self):
        tracks = [{'index': 0}, {'index': 2}]
        for selection in ([], [{'index': 2, 'gain': 0}]):
            self.assertEqual(selected_audio_graph(selection, tracks), '')
        for selection in (None, {}, [None], [{'index': 1, 'gain': 1}], [{'index': True, 'gain': 1}],
                          [{'index': '2', 'gain': 0.5}], [{'index': 2, 'gain': '0.5'}],
                          [{'index': 0, 'gain': 0}] * 2, [{'index': 2, 'gain': True}],
                          [{'index': 2, 'gain': math.nan}], [{'index': 2, 'gain': 1.01}], [{'index': 2, 'gain': -1}]):
            with self.subTest(selection=selection), self.assertRaises(ToolError):
                selected_audio_graph(selection, tracks)

    def test_abandoned_cache_cleanup_does_not_touch_a_live_lease_or_an_unrelated_file(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, {'XDG_CACHE_HOME': tmp}):
            with audio._leased_mix() as live:
                dead, user = live.parent / 'mix-zzzzzzzz.mkv', live.parent / 'my-video.mkv'
                for path in (live, dead, user):
                    path.write_bytes(b'clip')
                    os.utime(path, (time.time() - 1500,) * 2)
                (live.parent / 'mix-linkaaaa.mkv').symlink_to(user)
                audio._reap_abandoned(live.parent)
                self.assertTrue(live.exists())
                self.assertFalse(dead.exists())
                self.assertEqual(user.read_bytes(), b'clip')
            self.assertFalse(live.exists())


@unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'), 'ffmpeg and ffprobe required')
class RealReplay(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tmp.cleanup)
        cls.root = Path(cls.tmp.name)
        cls.source = cls.root / 'Replay #1, \u2605.mkv'
        cls.unknown = cls.root / 'Untagged original.mp4'
        # Put a video between the two audio streams, and delay mic onset by 0.4 seconds. Audio
        # ordinal 1 is *not* absolute index 1. The two tones let us verify gain, privacy and sync.
        cls.ff('-f', 'lavfi', '-i', 'color=c=black:s=160x90:r=8:d=2',
               '-f', 'lavfi', '-i', 'sine=frequency=400:sample_rate=48000:duration=2',
               '-itsoffset', '0.4', '-f', 'lavfi', '-i', 'sine=frequency=1000:sample_rate=48000:duration=1.6',
               '-map', '1:a', '-map', '0:v', '-map', '2:a', '-metadata:s:a:0', 'title=Game audio',
               '-metadata:s:a:1', 'title=Microphone', '-disposition:a:0', '0', '-disposition:a:1', 'default', '-c:v', 'mpeg4', '-c:a', 'aac', str(cls.source))
        cls.ff('-i', str(cls.source), '-map', '0:v', '-map', '0:a:1', '-map_metadata', '-1',
               '-metadata:s:a:0', 'handler_name=SoundHandler', '-c', 'copy', str(cls.unknown))
        cls.silent = cls.root / 'Silent.mp4'
        cls.ff('-i', str(cls.source), '-map', '0:v', '-c:v', 'copy', '-an', str(cls.silent))
        cls.env = dict(os.environ, XDG_CACHE_HOME=str(cls.root / 'cache'), XDG_STATE_HOME=str(cls.root / 'state'))

    @staticmethod
    def ff(*args):
        return subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-threads', '1', *args],
                              capture_output=True, check=True, timeout=60).stdout

    @classmethod
    def tone(cls, path, start=0.75):
        data = cls.ff('-i', str(path), '-ss', str(start), '-t', '0.12', '-map', '0:a:0',
                      '-ac', '1', '-ar', '8000', '-f', 'f32le', '-')
        samples = [v for (v,) in struct.iter_unpack('<f', data)]
        if len(samples) < 800:
            raise AssertionError('not enough audio at that time')
        return [2 * math.hypot(sum(x * math.sin(2 * math.pi * freq * n / 8000) for n, x in enumerate(samples)),
                               sum(x * math.cos(2 * math.pi * freq * n / 8000) for n, x in enumerate(samples))) / len(samples)
                for freq in (400, 1000)]

    @classmethod
    def probe(cls, path):
        v = subprocess.run([sys.executable, '-I', str(TOOLS / 'pentad_replay_audio.py'), 'probe', str(path)],
                           capture_output=True, env=cls.env, timeout=15, check=True)
        return json.loads(v.stdout)

    @classmethod
    def start_preview(cls, mix, *extra):
        return subprocess.Popen([sys.executable, '-I', str(TOOLS / 'pentad_replay_audio.py'), 'preview', str(cls.source),
                                 json.dumps(mix), *extra], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, env=cls.env)

    @contextlib.contextmanager
    def lease(self, mix, *extra):
        with self.start_preview(mix, *extra) as child:
            try:
                self.assertTrue(select.select([child.stdout], [], [], 30)[0], 'preview timed out')
                line = child.stdout.readline()
                self.assertTrue(line, 'preview process exited without a result')
                record = json.loads(line)
                self.assertTrue(record['ok'], record)
                yield child, Path(unquote(urlsplit(record['uri']).path))
            finally:
                if not child.stdin.closed:
                    child.stdin.close()
                if child.poll() is None:
                    child.wait(timeout=5)

    @staticmethod
    def save(kind, path, **options):
        result = execute({'operation': kind, 'inputs': [path.as_uri()], 'options': options})
        return Path(unquote(urlsplit(result['outputs'][0]['uri']).path))

    def test_actual_roles_and_generic_single_and_no_audio(self):
        info = self.probe(self.source)
        self.assertEqual([(r['index'], r['ordinal'], r['role']) for r in info['tracks']], [(0, 0, 'game'), (2, 1, 'mic')])
        self.assertEqual([r['default'] for r in info['tracks']], [False, True])
        self.assertTrue(info['sourceId'])
        rows = self.probe(self.unknown)['tracks']
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['role'], '', 'an old lone track cannot be called game or microphone')
        self.assertEqual(self.probe(self.silent)['tracks'], [])

    def test_provenance_requires_matching_file_identity(self):
        from pentad_capture_audio_roles import note_capture_audio
        clip = self.root / 'Known mic only.mp4'
        shutil.copyfile(self.unknown, clip)
        with mock.patch.dict(os.environ, {'XDG_STATE_HOME': self.env['XDG_STATE_HOME']}):
            self.assertTrue(note_capture_audio(clip, ['mic']))
        self.assertEqual(self.probe(clip)['tracks'][0]['role'], 'mic')
        info = clip.stat()
        os.utime(clip, ns=(info.st_atime_ns, info.st_mtime_ns + 2_000_000_000))
        self.assertEqual(self.probe(clip)['tracks'][0]['role'], '')

    def test_preview_mixed_frequencies_delayed_mic_video_copy_and_cleanup(self):
        fingerprint = hashlib.sha256(self.source.read_bytes()).digest()
        with self.lease([{'index': 0, 'gain': 1}, {'index': 2, 'gain': 0.5}], self.probe(self.source)['sourceId']) as (child, path):
            self.assertNotEqual(path.parent, self.source.parent)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(path.parent.stat().st_mode), 0o700)
            self.assertEqual(len(self.probe(path)['tracks']), 1)
            game, mic = self.tone(path)
            self.assertGreater(game, 0.04)
            self.assertAlmostEqual(mic / game, 0.5, delta=0.06)
            self.assertLess(self.tone(path, 0.08)[1], 0.003, 'a late mic must not start early')
            # Video packets are copied, not re-encoded. Input and preview's decoded video have identical bytes.
            video = lambda name: self.ff('-i', str(name), '-map', '0:v:0', '-an', '-f', 'hash', '-hash', 'md5', '-')
            self.assertEqual(video(self.source), video(path))
            self.assertIsNone(child.poll())
        self.assertFalse(path.exists())
        self.assertEqual(hashlib.sha256(self.source.read_bytes()).digest(), fingerprint)

    def test_actual_export_sound_through_every_editor_format(self):
        # Inverse selections ensure the encoded result respects the mix rather than a default track.
        for kind, gains, fit in (('media.trim', (0, 1), ''), ('media.fit', (1, 0), ''),
                                 ('media.vertical', (0, 1), 'crop'), ('media.vertical', (1, 0.25), 'blur')):
            with self.subTest(kind=kind, fit=fit):
                mix = [{'index': 0, 'gain': gains[0]}, {'index': 2, 'gain': gains[1]}]
                out = self.save(kind, self.source, audioMix=json.dumps(mix), audioSourceId=self.probe(self.source)['sourceId'],
                                start='0.5', end='1.5', precise='yes', fit=fit)
                try:
                    self.assertEqual(len(self.probe(out)['tracks']), 1)
                    game, mic = self.tone(out, 0.20)
                    if gains[0] == 0:
                        self.assertLess(game, 0.003); self.assertGreater(mic, 0.04)
                    elif gains[1] == 0:
                        self.assertGreater(game, 0.04); self.assertLess(mic, 0.003)
                    else:
                        self.assertAlmostEqual(mic / game, gains[1], delta=0.06)
                finally:
                    out.unlink()

    def test_mute_all_no_default_audio_and_silent_input_stays_silent(self):
        for source, kind in ((self.source, 'media.trim'), (self.source, 'media.fit'),
                             (self.source, 'media.vertical'), (self.silent, 'media.trim')):
            with self.subTest(source=source.name, kind=kind):
                out = self.save(kind, source, audioMix=[], start='0.1', end='0.5')
                try:
                    self.assertEqual(self.probe(out)['tracks'], [])
                finally:
                    out.unlink()
        # Explicitly selected, actual single audio can still be exported and heard.
        track = self.probe(self.unknown)['tracks'][0]
        out = self.save('media.trim', self.unknown, audioMix=[{'index': track['index'], 'gain': 1}])
        self.assertGreater(self.tone(out)[1], 0.04)

    def test_changed_source_and_missing_track_fail_without_publishing(self):
        before = set(self.root.glob('*trimmed*'))
        for options in ({'audioMix': [], 'audioSourceId': 'stale'}, {'audioMix': [{'index': 100, 'gain': 1}]}, {'audioMix': 'oops'}):
            with self.subTest(options=options), self.assertRaises(ToolError):
                self.save('media.trim', self.source, **options)
        self.assertEqual(before, set(self.root.glob('*trimmed*')))
        with self.start_preview([{'index': 2, 'gain': 1}], 'stale') as child:
            self.assertFalse(json.loads(child.stdout.readline())['ok'])
            child.wait(timeout=10)

    def test_close_lease_while_real_ffmpeg_is_still_encoding(self):
        # Throttle only this test's actual FFmpeg reader so this is not a racy pre-/post-job cancel.
        marker = self.root / 'encoding.pid'
        code = """
import sys
from pathlib import Path
sys.path.append(sys.argv[1])
import pentad_replay_audio as h
import pentad_tool_core as core
original_spawn = core.subprocess.Popen
def spawn(argv, *args, **kwargs):
    process = original_spawn(argv, *args, **kwargs)
    if argv[0] == 'ffmpeg':
        Path(sys.argv[2]).write_text(str(process.pid))
    return process
core.subprocess.Popen = spawn
h.FFMPEG = [*h.FFMPEG, '-readrate', '0.05']
sys.exit(h.main(sys.argv[3:]))
"""
        args = [sys.executable, '-I', '-c', code, str(TOOLS), str(marker), 'preview', str(self.source),
                json.dumps([{'index': 0, 'gain': 1}, {'index': 2, 'gain': 1}])]
        cache = self.root / 'cache' / 'pentad' / 'replay-preview'
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env) as child:
            try:
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline and child.poll() is None:
                    if marker.is_file() and marker.stat().st_size:
                        break
                    time.sleep(0.01)
                self.assertTrue(marker.exists(), 'the real encoder was not started')
                encoder = int(marker.read_text())
                os.kill(encoder, 0)  # alive during the hold
                self.assertEqual(len(list(cache.glob('mix-*.mkv'))), 1)
                child.stdin.close()
                self.assertEqual(child.wait(timeout=5), 0)
                self.assertEqual(child.stdout.read(), b'')
                with self.assertRaises(ProcessLookupError):
                    os.kill(encoder, 0)
                self.assertEqual(list(cache.glob('mix-*.mkv')), [])
            finally:
                if child.poll() is None:
                    child.terminate()

    def test_cancel_before_readiness_and_after_ready(self):
        mix = [{'index': 0, 'gain': 1}, {'index': 2, 'gain': 1}]
        with self.start_preview(mix) as child:
            child.stdin.close()
            self.assertEqual(child.wait(timeout=10), 0)
            self.assertEqual(child.stdout.read(), b'')
        with self.lease(mix) as (child, path):
            child.send_signal(signal.SIGTERM)
            self.assertEqual(child.wait(timeout=5), 0)
            self.assertFalse(path.exists())
        self.assertEqual(list((self.root / 'cache' / 'pentad' / 'replay-preview').glob('mix-*.mkv')), [])
