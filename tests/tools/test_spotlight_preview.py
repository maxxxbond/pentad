import base64
import importlib.util
import json
import os
import select
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib
from unittest.mock import mock_open, patch


ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / 'tools' / 'pentad_shelf_preview.py'
SPEC = importlib.util.spec_from_file_location('shelf_preview', HELPER)
preview = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(preview)


@unittest.skipUnless(sys.platform == 'linux', 'Pentad uses Linux file descriptors and mountinfo')
class SpotlightPreview(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.here = Path(scratch.name).resolve()

    def helper_env(self):
        return {'PATH': os.environ.get('PATH', os.defpath), 'HOME': str(self.here),
                'XDG_CACHE_HOME': str(self.here / 'cache'),
                'DBUS_SESSION_BUS_ADDRESS': 'unix:path=' + str(self.here / 'no-session-bus')}

    def run_job(self, uri, path=None):
        env = self.helper_env()
        if path is not None:
            env['PATH'] = path
        job = subprocess.run([sys.executable, '-IB', str(HELPER)], input=json.dumps({'quickLook': uri}),
                             text=True, capture_output=True, timeout=6, env=env)
        self.assertEqual(job.returncode, 0, job.stderr)
        self.assertFalse((self.here / 'cache' / 'thumbnails').exists())
        return json.loads(job.stdout)

    def assert_preview(self, result, kind):
        self.assertTrue(result['available'])
        self.assertEqual(result['kind'], kind)
        self.assertTrue(result['image'].startswith('data:image/png;base64,'))
        image = base64.b64decode(result['image'].partition(',')[2], validate=True)
        self.assertEqual(image[:8], b'\x89PNG\r\n\x1a\n')
        self.assertLessEqual(max(struct.unpack('>II', image[16:24])), 768)

    @unittest.skipUnless(shutil.which('pdftoppm'), 'PDF renderer not installed')
    def test_pdf_page_and_missing_decoder(self):
        target = self.here / 'Q1 #3 %?.pdf'
        shutil.copyfile(ROOT / 'quickshell/tests/fixtures/shelf-preview.pdf', target)
        self.assert_preview(self.run_job(target.as_uri()), 'pdf')
        self.assertEqual(self.run_job(target.as_uri(), path=''), {'available': True, 'kind': 'pdf'})

    @unittest.skipUnless(importlib.util.find_spec('gi'), 'PyGObject not installed')
    def test_picture(self):
        def chunk(name, data):
            return struct.pack('>I', len(data)) + name + data + struct.pack('>I', zlib.crc32(name + data))

        target = self.here / 'picture.png'
        target.write_bytes(b'\x89PNG\r\n\x1a\n'
                           + chunk(b'IHDR', struct.pack('>IIBBBBB', 2, 1, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(b'\0\x00\x00\xff\xff\x00\x00'))
                           + chunk(b'IEND', b''))
        with patch.dict(os.environ, self.helper_env(), clear=True):
            import gi
            try:
                gi.require_version('GdkPixbuf', '2.0')
            except ValueError as error:
                self.skipTest(str(error))
            from gi.repository import GdkPixbuf, GLib
            try:
                GdkPixbuf.Pixbuf.new_from_file(str(target))
            except GLib.Error as error:
                if 'Operation not permitted' not in str(error):
                    raise
                self.skipTest('the sandbox denies the GdkPixbuf decoder process')
        self.assert_preview(self.run_job(target.as_uri()), 'image')

    def test_large_deleted_and_malformed(self):
        item = self.here / 'gallery.jpg'
        item.write_bytes(b'\0not a picture')
        # A .jpg suffix does not make these bytes a supported image.
        self.assertEqual(self.run_job(item.as_uri()), {'available': True, 'reason': 'unsupported-format'})
        with item.open('wb') as stream:
            stream.write(b'\xff\xd8\xff')
            stream.truncate(64_000_000)
        self.assertEqual(self.run_job(item.as_uri()), {'available': True, 'kind': 'image', 'reason': 'too-large'})
        item.unlink()
        self.assertEqual(self.run_job(item.as_uri()), {'available': False})

    def test_plain_text_and_code(self):
        for name, value in [('README', ''), ('example.py', '<b>print("Hello")</b>\n'), ('settings.txt', 'B M\n')]:
            target = self.here / name
            target.write_text(value, encoding='utf-8')
            self.assertEqual(self.run_job(target.as_uri()),
                             {'available': True, 'kind': 'text', 'text': value, 'truncated': False})
        target.write_text('First line', encoding='utf-16')
        self.assertEqual(self.run_job(target.as_uri())['text'], 'First line')

    def test_huge_text_with_split_utf8_code_point(self):
        target = self.here / 'large.log'
        beginning = b'a' * (64 * 1024 - 1)
        with target.open('wb') as stream:
            stream.write(beginning + 'é'.encode())
            stream.truncate(10 * 1024 ** 3)
        self.assertEqual(self.run_job(target.as_uri()), {
            'available': True, 'kind': 'text', 'text': beginning.decode(), 'truncated': True,
        })

    def test_binary_named_text(self):
        target = self.here / 'payload.txt'
        for data in [b'hello\0world', b'hello\x01world', b'\xfe\xfe', b'PK\x03\x04']:
            target.write_bytes(data)
            self.assertEqual(self.run_job(target.as_uri()), {'available': True, 'reason': 'unsupported-format'})

    def make_media(self, filename, arguments):
        target = self.here / filename
        subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-filter_threads', '1',
                        *arguments, '-threads', '1', str(target)],
                       check=True, capture_output=True, timeout=6)
        return target

    @unittest.skipUnless(shutil.which('ffmpeg') and importlib.util.find_spec('gi'), 'picture tools not installed')
    def test_large_photo(self):
        # The decoder's address space cap must leave room for an ordinary 4K photo.
        photo = self.make_media('photo.jpg', ['-f', 'lavfi', '-i', 'testsrc2=size=3840x2160', '-frames:v', '1'])
        self.assert_preview(self.run_job(photo.as_uri()), 'image')

    @unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'), 'media tools not installed')
    def test_video_frame_duration_size_and_missing_ffmpeg(self):
        movie = self.make_media('clip.mp4', ['-f', 'lavfi', '-i', 'color=blue:s=64x48:d=1',
                                            '-c:v', 'mpeg4'])
        result = self.run_job(movie.as_uri())
        self.assert_preview(result, 'video')
        self.assertEqual((result['duration'], result['width'], result['height'], result['size']),
                         (1, 64, 48, movie.stat().st_size))
        probe_only = self.here / 'bin'
        probe_only.mkdir()
        (probe_only / 'ffprobe').symlink_to(shutil.which('ffprobe'))
        missing_frame = self.run_job(movie.as_uri(), path=str(probe_only))
        self.assertTrue(missing_frame['playable'])
        self.assertEqual(missing_frame['duration'], 1)
        self.assertNotIn('image', missing_frame)
        frame_only = self.here / 'frame-bin'
        frame_only.mkdir()
        (frame_only / 'ffmpeg').symlink_to(shutil.which('ffmpeg'))
        still = self.run_job(movie.as_uri(), path=str(frame_only))
        self.assert_preview(still, 'video')
        self.assertNotIn('playable', still)
        self.assertEqual(self.run_job(movie.as_uri(), path=''), {'available': True, 'kind': 'video'})

    @unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'), 'media tools not installed')
    def test_audio_metadata_and_cover(self):
        cover = self.make_media('cover.png', ['-f', 'lavfi', '-i', 'color=red:s=64x64',
                                             '-frames:v', '1', '-update', '1'])
        song = self.make_media('sample.flac', ['-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=mono',
                                             '-i', str(cover), '-map', '0:a', '-map', '1:v',
                                             '-t', '1', '-c:a', 'flac', '-c:v', 'copy',
                                             '-disposition:v', 'attached_pic', '-metadata', 'title=Sample',
                                             '-metadata', 'artist=Example'])
        result = self.run_job(song.as_uri())
        self.assert_preview(result, 'audio')
        self.assertEqual((result['title'], result['artist'], result['duration']), ('Sample', 'Example', 1))
        self.assertTrue(result['playable'])

    def test_corrupted_media_is_not_playable(self):
        for filename, prefix, kind in [('broken.mp4', b'\0\0\0\x18ftypisom', 'video'),
                                       ('broken.flac', b'fLaC', 'audio')]:
            item = self.here / filename
            item.write_bytes(prefix)
            self.assertEqual(self.run_job(item.as_uri()), {'available': True, 'kind': kind})

    @unittest.skipUnless(shutil.which('ffprobe'), 'media probe not installed')
    def test_held_media_descriptor_survives_path_replacement_and_releases_on_close(self):
        import wave
        item = self.here / 'sample.wav'
        with wave.open(str(item), 'wb') as audio:
            audio.setparams((1, 2, 8000, 0, 'NONE', 'not compressed'))
            audio.writeframes(b'\0' * 16000)
        raw = item.read_bytes()
        with subprocess.Popen([sys.executable, '-IB', str(HELPER), '--hold-media'],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              env=self.helper_env()) as job:
            try:
                job.stdin.write((json.dumps({'quickLook': item.as_uri()}) + '\n').encode())
                job.stdin.flush()
                self.assertTrue(select.select([job.stdout], [], [], 5)[0], 'helper reply timed out')
                reply = json.loads(job.stdout.readline())
                pinned = Path(preview.file_path(reply['playbackUri']))
                item.unlink()
                item.write_bytes(b'replacement')
                self.assertEqual(pinned.read_bytes(), raw)
                job.stdin.close()
                self.assertEqual(job.wait(timeout=2), 0)
                self.assertFalse(pinned.exists())
            finally:
                if job.poll() is None:
                    job.kill()
                    job.wait(timeout=2)

    def test_never_open_remote_links_fifos_or_directories(self):
        fifo, link, parent = (self.here / name for name in ['fifo.jpg', 'link.jpg', 'alias'])
        os.mkfifo(fifo)
        link.symlink_to(fifo)
        parent.symlink_to(self.here)
        for uri in [fifo.as_uri(), link.as_uri(), (parent / fifo.name).as_uri(), self.here.as_uri(),
                    'file://nas/share.jpg', 'file:////nas/share.jpg', 'smb://nas/share.jpg', 'file:///tmp/%00.jpg']:
            with self.subTest(uri=uri):
                self.assertEqual(self.run_job(uri), {'available': False})

    def test_offline_mount_rejected_before_touching_the_path(self):
        table = ('1 0 0:1 / / rw - ext4 /dev/sda rw\n'
                 '2 1 0:2 / /mnt/Drive\\040A rw - nfs4 host:/share rw\n'
                 '3 1 0:3 / /mnt/ssh rw - fuse.sshfs host:/share rw\n')
        with patch('builtins.open', mock_open(read_data=table)), patch.object(preview.os, 'open') as touch:
            for uri in ['file:///mnt/Drive%20A/q.pdf', 'file:///mnt/ssh/q.pdf']:
                with self.assertRaises(ValueError):
                    preview.local_source(uri)
            touch.assert_not_called()
            self.assertFalse(preview.remote_mount('/mnt/ssh-local/q.pdf'))
