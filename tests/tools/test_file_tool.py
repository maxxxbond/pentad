import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path
from unittest import mock
from urllib.parse import quote

from tools import pentad_file_tool as tool
from tools.pentad_file_tool import ToolError, execute, page_ranges, parse_pages, parse_time, split_name

# The module instance the helper itself imported (it puts its own directory on sys.path).
core = sys.modules['pentad_tool_core']
HELPER = Path(tool.__file__).resolve()
have = shutil.which
try:
    from pentad_tools.host import HOST_PROTOCOL as FILE_OWNER_PROTOCOL
    HAS_FILE_OWNER = FILE_OWNER_PROTOCOL == 1
except ImportError:
    HAS_FILE_OWNER = False


def uri(path):
    return 'file://' + quote(str(path), safe='/')


class PureLogicTests(unittest.TestCase):
    def test_parses_page_lists_ranges_open_ends_and_last_page(self):
        self.assertEqual(parse_pages('1-3, 5, 8-', 9), [1, 2, 3, 5, 8, 9])
        self.assertEqual(parse_pages('-2,z', 4), [1, 2, 4])
        self.assertEqual(parse_pages('3-1', 3), [3, 2, 1])
        self.assertEqual(parse_pages('2,2,1-2', 3), [2, 1])
        for spec in ['', '0', '5', '1-x', 'a', '1--2']:
            with self.subTest(spec=spec), self.assertRaises(ToolError):
                parse_pages(spec, 4)

    def test_compresses_page_lists_for_qpdf(self):
        self.assertEqual(page_ranges([1, 2, 3, 7, 9, 10]), '1-3,7,9-10')
        self.assertEqual(page_ranges([3, 2]), '3,2')

    def test_reads_times_and_stacked_archive_suffixes(self):
        self.assertEqual(parse_time('75', 'Start'), 75)
        self.assertEqual(parse_time('1:15', 'Start'), 75)
        self.assertEqual(parse_time('1:00:01.5', 'Start'), 3601.5)
        self.assertIsNone(parse_time('', 'End'))
        with self.assertRaises(ToolError):
            parse_time('1m', 'Start')
        self.assertEqual(split_name('backup.tar.gz'), ('backup', '.tar.gz'))
        self.assertEqual(split_name('photo.JPG'), ('photo', '.JPG'))
        self.assertEqual(split_name('.bashrc'), ('.bashrc', ''))


class FileOperationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)

    def tearDown(self):
        self.directory.cleanup()

    def run_op(self, operation, paths, **options):
        return execute({'operation': operation, 'inputs': [uri(path) for path in paths], 'options': options})

    def assert_no_work_dirs(self):
        self.assertEqual([path.name for path in self.root.iterdir() if path.name.startswith('.pentad-tool-')], [])

    def make_pdf(self, name='doc.pdf', pages=3):
        path = self.root / name
        frames = [arg for index in range(pages) for arg in ('-size', '120x160', f'xc:gray{20 + index * 20}')]
        subprocess.run(['magick', *frames, str(path)], check=True)
        return path

    def make_image(self, name='photo.png', size='64x48'):
        path = self.root / name
        subprocess.run(['magick', '-size', size, 'gradient:red-blue', str(path)], check=True)
        return path

    def test_rejects_unknown_operations_missing_files_and_wrong_counts(self):
        with self.assertRaises(ToolError):
            execute({'operation': 'shell', 'inputs': []})
        with self.assertRaises(ToolError):
            self.run_op('pdf.merge', [self.root / 'missing.pdf'])
        with self.assertRaises(ToolError):
            execute({'operation': 'pdf.extract', 'inputs': ['https://example.test/a.pdf'], 'options': {}})

    @unittest.skipUnless(have('qpdf') and have('magick'), 'qpdf and ImageMagick are required')
    def test_pdf_page_operations_write_new_files_and_never_overwrite(self):
        pdf = self.make_pdf()
        (self.root / 'doc-pages.pdf').write_bytes(b'keep me')
        first = self.run_op('pdf.extract', [pdf], pages='3,1')
        self.assertEqual(first['outputs'][0]['name'], 'doc-pages (2).pdf')
        self.assertEqual((self.root / 'doc-pages.pdf').read_bytes(), b'keep me')
        count = lambda name: int(subprocess.run(['qpdf', '--show-npages', str(self.root / name)], capture_output=True, text=True).stdout)
        self.assertEqual(count('doc-pages (2).pdf'), 2)
        self.assertEqual(count(self.run_op('pdf.delete', [pdf], pages='2')['outputs'][0]['name']), 2)
        with self.assertRaises(ToolError):
            self.run_op('pdf.delete', [pdf], pages='1-z')
        merged = self.run_op('pdf.merge', [pdf, pdf])
        self.assertEqual(count(merged['outputs'][0]['name']), 6)
        split = self.run_op('pdf.split', [pdf], every='2')
        self.assertEqual(split['outputs'][0]['kind'], 'folder')
        self.assertEqual(sorted(path.name for path in (self.root / 'doc-split').iterdir()), ['doc 1-2.pdf', 'doc 3-3.pdf'])
        self.assertEqual(self.run_op('pdf.rotate', [pdf], angle='90')['outputs'][0]['name'], 'doc-rotated.pdf')
        self.assertTrue(pdf.exists())
        self.assert_no_work_dirs()

    @unittest.skipUnless(have('qpdf') and have('magick'), 'qpdf and ImageMagick are required')
    def test_pdf_lock_and_unlock_round_trip_without_password_in_arguments(self):
        pdf = self.make_pdf(pages=1)
        locked = self.root / self.run_op('pdf.lock', [pdf], password='two words')['outputs'][0]['name']
        self.assertEqual(subprocess.run(['qpdf', '--requires-password', str(locked)]).returncode, 0)
        with self.assertRaises(ToolError) as wrong:
            self.run_op('pdf.unlock', [locked], password='nope')
        self.assertIn('Wrong password', str(wrong.exception))
        with self.assertRaises(ToolError) as protected:
            self.run_op('pdf.compress', [locked])
        self.assertIn('password-protected', str(protected.exception))
        unlocked = self.root / self.run_op('pdf.unlock', [locked], password='two words')['outputs'][0]['name']
        self.assertEqual(subprocess.run(['qpdf', '--requires-password', str(unlocked)]).returncode, 2)
        with self.assertRaises(ToolError):
            self.run_op('pdf.lock', [pdf], password='line\nbreak')

    @unittest.skipUnless(have('pdftoppm') and have('pdftotext') and have('gs') and have('magick') and have('qpdf'), 'poppler and Ghostscript are required')
    def test_pdf_render_text_and_compress(self):
        pdf = self.make_pdf(pages=2)
        rendered = self.run_op('pdf.images', [pdf], format='png', dpi='72')
        self.assertEqual(len(list((self.root / rendered['outputs'][0]['name']).iterdir())), 2)
        text = self.run_op('pdf.text', [pdf])
        self.assertEqual(text['outputs'][0]['name'], 'doc.txt')
        compressed = self.run_op('pdf.compress', [pdf], level='screen')
        self.assertIn('summary', compressed)
        fake = self.root / 'fake.pdf'
        fake.write_bytes(self.make_image().read_bytes())
        with self.assertRaises(ToolError):
            self.run_op('pdf.text', [fake])

    @unittest.skipUnless(have('magick'), 'ImageMagick is required')
    def test_image_operations_batch_and_keep_originals(self):
        first, second = self.make_image('a.png'), self.make_image('b.png', '200x100')
        converted = self.run_op('image.convert', [first, second], format='webp')
        self.assertEqual([item['name'] for item in converted['outputs']], ['a.webp', 'b.webp'])
        self.assertEqual(self.run_op('image.convert', [first], format='webp')['outputs'][0]['name'], 'a (2).webp')
        resized = self.run_op('image.resize', [second], size='50%')['outputs'][0]
        geometry = subprocess.run(['magick', 'identify', '-format', '%wx%h', str(self.root / resized['name'])], capture_output=True, text=True).stdout
        self.assertEqual(geometry, '100x50')
        self.assertEqual(self.run_op('image.rotate', [first], transform='flip-h')['outputs'][0]['name'], 'a-rotated.png')
        self.assertEqual(self.run_op('image.strip', [first])['outputs'][0]['name'], 'a-clean.png')
        self.assertEqual(self.run_op('image.pdf', [first, second])['outputs'][0]['name'], 'a.pdf')
        with self.assertRaises(ToolError):
            self.run_op('image.convert', [first], format='exe')
        self.assertTrue(first.exists() and second.exists())
        self.assert_no_work_dirs()

    @unittest.skipUnless(have('qrencode') and have('zbarimg') and have('pentad-tools'), 'compatible Pentad Tools, qrencode and zbar are required')
    def test_reads_qr_codes_and_reports_absent_codes(self):
        code = self.root / 'code.png'
        subprocess.run(['qrencode', '-o', str(code), 'hello pentad'], check=True)
        result = self.run_op('image.barcode', [code])
        self.assertEqual(result['text'], 'hello pentad')
        self.assertEqual(result['codes'][0]['text'], 'hello pentad')
        multiline = self.root / '- Київ.png'
        subprocess.run(['qrencode', '-o', str(multiline), '--', '  line\r\nКиїв\n '], check=True)
        result = self.run_op('image.barcode', [code, multiline])
        self.assertEqual([item['text'] for item in result['codes']], ['hello pentad', '  line\r\nКиїв\n '])
        self.assertEqual([item['inputIndex'] for item in result['codes']], [0, 1])
        self.assert_no_work_dirs()
        if have('magick'):
            self.assertEqual(self.run_op('image.barcode', [self.make_image()])['summary'], 'No QR code or barcode found')

    @unittest.skipUnless(have('ffmpeg'), 'ffmpeg is required')
    def test_media_operations(self):
        video = self.root / 'clip.mkv'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=160x120:rate=10',
                        '-f', 'lavfi', '-i', 'sine=duration=2', '-shortest', '-c:v', 'libx264', '-c:a', 'aac', str(video)], check=True)
        self.assertEqual(self.run_op('media.gif', [video], width='320', fps='10')['outputs'][0]['name'], 'clip.gif')
        self.assertEqual(self.run_op('media.audio', [video], format='opus')['outputs'][0]['name'], 'clip.opus')
        self.assertEqual(self.run_op('media.video', [video], quality='small', height='480')['outputs'][0]['name'], 'clip.mp4')
        self.assertEqual(self.run_op('media.trim', [video], start='0.5', end='1:01')['outputs'][0]['name'], 'clip-trimmed.mkv')
        with self.assertRaises(ToolError):
            self.run_op('media.trim', [video], start='2', end='1')
        silent = self.root / 'silent.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=1', '-c:v', 'libx264', str(silent)], check=True)
        with self.assertRaises(ToolError) as error:
            self.run_op('media.audio', [silent])
        self.assertIn('no audio', str(error.exception))

    @unittest.skipUnless(have('ffmpeg') and have('ffprobe'), 'ffmpeg is required')
    def test_vertical_whole_picture_keeps_a_tall_video_whole(self):
        # A phone recording taller than 9:16 with a thin red band at the very top: over the blurred
        # copy the picture spans the height, so the band is still the first row in the middle.
        phone = self.root / 'phone.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=c=blue:s=180x390:d=1:r=10',
                        '-vf', 'drawbox=x=0:y=0:w=iw:h=20:color=red:t=fill', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
                        str(phone)], check=True)
        out = self.root / self.run_op('media.vertical', [phone], fit='blur')['outputs'][0]['name']
        size = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height',
                               '-of', 'csv=p=0', str(out)], capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(size, ['1080,1920'])
        pixel = subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-i', str(out), '-frames:v', '1',
                                '-vf', 'crop=2:2:540:8', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'],
                               capture_output=True, check=True).stdout
        red, green, blue = pixel[:3]
        self.assertGreater(red, 180)
        self.assertLess(blue, 80)

    @unittest.skipUnless(have('ffmpeg') and have('ffprobe'), 'ffmpeg is required')
    def test_game_clip_exports_keep_tracks_and_windows(self):
        # A replay clip as the recorder writes it: game sound and the microphone as two tracks.
        clip = self.root / 'Replay_1.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=3:size=320x180:rate=10',
                        '-f', 'lavfi', '-i', 'sine=duration=3', '-f', 'lavfi', '-i', 'sine=frequency=880:duration=3',
                        '-map', '0', '-map', '1', '-map', '2', '-shortest', '-c:v', 'libx264', '-c:a', 'aac', str(clip)], check=True)

        def probe(path, *entries):
            return subprocess.run(['ffprobe', '-v', 'error', *entries, '-of', 'csv=p=0', str(path)],
                                  capture_output=True, text=True, check=True).stdout.split()

        trimmed = self.run_op('media.trim', [clip], start='0.5', end='1.5', precise='yes')['outputs'][0]
        self.assertEqual(trimmed['name'], 'Replay_1-trimmed.mp4')
        self.assertEqual(len(probe(self.root / trimmed['name'], '-select_streams', 'a', '-show_entries', 'stream=index')), 2)
        self.assertAlmostEqual(float(probe(self.root / trimmed['name'], '-show_entries', 'format=duration')[0]), 1.0, delta=0.15)
        vertical = self.run_op('media.vertical', [clip], start='1', end='2')['outputs'][0]
        self.assertEqual(vertical['name'], 'Replay_1-vertical.mp4')
        self.assertEqual(probe(self.root / vertical['name'], '-select_streams', 'v:0', '-show_entries', 'stream=width,height'),
                         ['1080,1920'])
        self.assertEqual(len(probe(self.root / vertical['name'], '-select_streams', 'a', '-show_entries', 'stream=index')), 1)
        whole = self.run_op('media.vertical', [clip], start='1', end='2', fit='blur')['outputs'][0]
        self.assertNotEqual(whole['name'], vertical['name'])
        self.assertEqual(probe(self.root / whole['name'], '-select_streams', 'v:0', '-show_entries', 'stream=width,height'),
                         ['1080,1920'])
        with self.assertRaises(ToolError):
            self.run_op('media.vertical', [clip], fit='stretch')
        # Marked (when pycairo is there; without it the same video, unmarked) and still one picture, one sound.
        for brand in ('hallmark', 'edge'):
            marked = self.run_op('media.vertical', [clip], start='1', end='2', fit='blur', brand=brand, game='A game')['outputs'][0]
            self.assertEqual(probe(self.root / marked['name'], '-select_streams', 'v:0', '-show_entries', 'stream=width,height'),
                             ['1080,1920'])
            self.assertEqual(len(probe(self.root / marked['name'], '-select_streams', 'a', '-show_entries', 'stream=index')), 1)
        titled = self.run_op('media.vertical', [clip], start='1', end='2', brand='off', title='Ace on Mirage')['outputs'][0]
        self.assertEqual(probe(self.root / titled['name'], '-select_streams', 'v:0', '-show_entries', 'stream=width,height'),
                         ['1080,1920'])
        with self.assertRaises(ToolError):
            self.run_op('media.vertical', [clip], brand='gold')
        # The person's own layout from interface.json, or nothing at all.
        config = self.root / 'config'
        (config / 'pentad').mkdir(parents=True)
        (config / 'pentad' / 'interface.json').write_text('{"replayBrand": "edge"}')
        with mock.patch.dict(os.environ, {'XDG_CONFIG_HOME': str(config)}):
            for marks in ('on', 'off'):
                laid = self.run_op('media.vertical', [clip], start='1', end='2', fit='blur', marks=marks, title='Ace')['outputs'][0]
                self.assertEqual(probe(self.root / laid['name'], '-select_streams', 'v:0', '-show_entries', 'stream=width,height'),
                                 ['1080,1920'])
        with self.assertRaises(ToolError):
            self.run_op('media.vertical', [clip], marks='maybe')
        gif = self.run_op('media.gif', [clip], start='0', end='1', width='320', fps='10')['outputs'][0]
        self.assertEqual(gif['name'], 'Replay_1.gif')
        with self.assertRaises(ToolError):
            self.run_op('media.vertical', [clip], start='2', end='1')
        fitted = self.run_op('media.fit', [clip], size='8', start='0', end='2')['outputs'][0]
        self.assertEqual(fitted['name'], 'Replay_1-8mb.mp4')
        self.assertLessEqual((self.root / fitted['name']).stat().st_size, 8_000_000)
        self.assertEqual(len(probe(self.root / fitted['name'], '-select_streams', 'a', '-show_entries', 'stream=index')), 1)
        self.assertAlmostEqual(float(probe(self.root / fitted['name'], '-show_entries', 'format=duration')[0]), 2.0, delta=0.2)

    @unittest.skipUnless(have('ffmpeg') and have('ffprobe'), 'ffmpeg is required')
    def test_highlights_of_the_day_join_clips_with_a_crossfade(self):
        first, second, silent = self.root / 'Replay_1.mp4', self.root / 'Replay_2.mp4', self.root / 'Replay_3.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=30',
                        '-f', 'lavfi', '-i', 'sine=duration=2', '-f', 'lavfi', '-i', 'sine=frequency=880:duration=2',
                        '-map', '0', '-map', '1', '-map', '2', '-shortest', '-c:v', 'libx264', '-c:a', 'aac', str(first)], check=True)
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=640x360:rate=60',
                        '-f', 'lavfi', '-i', 'sine=duration=2', '-shortest', '-c:v', 'libx264', '-c:a', 'aac', str(second)], check=True)
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=30',
                        '-c:v', 'libx264', str(silent)], check=True)
        reel = self.run_op('media.reel', [first, second, silent], name='Highlights_2026-12-05')['outputs'][0]
        self.assertEqual(reel['name'], 'Highlights_2026-12-05.mp4')
        out = self.root / reel['name']

        def probe(*entries):
            return subprocess.run(['ffprobe', '-v', 'error', *entries, '-of', 'csv=p=0', str(out)],
                                  capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(probe('-select_streams', 'v:0', '-show_entries', 'stream=width,height'), ['320,180'])
        self.assertEqual(len(probe('-select_streams', 'a', '-show_entries', 'stream=index')), 1)
        self.assertAlmostEqual(float(probe('-show_entries', 'format=duration')[0]), 5.0, delta=0.3)
        with self.assertRaises(ToolError):
            self.run_op('media.reel', [first, second], name='../x')

    @unittest.skipUnless(have('ffmpeg') and have('ffprobe'), 'ffmpeg is required')
    def test_private_boxes_are_blurred_in_place(self):
        import pentad_redact
        clip = self.root / 'Replay_9.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=10',
                        '-f', 'lavfi', '-i', 'sine=duration=2', '-f', 'lavfi', '-i', 'sine=frequency=880:duration=2',
                        '-map', '0', '-map', '1', '-map', '2', '-shortest', '-c:v', 'libx264', '-c:a', 'aac', str(clip)], check=True)
        before = clip.read_bytes()
        self.assertEqual(pentad_redact.redact(clip, [{'from': 0.5, 'to': 1.5, 'x': 200, 'y': 0, 'width': 400, 'height': 90}]), {'ok': True})
        self.assertNotEqual(clip.read_bytes(), before)
        tracks = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'a', '-show_entries', 'stream=index', '-of', 'csv=p=0', str(clip)],
                                capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(len(tracks), 2)
        self.assertEqual(pentad_redact.redact(clip, [{'from': 1, 'to': 0.5, 'x': 0, 'y': 0, 'width': 50, 'height': 50}])['ok'], False)
        self.assertEqual(sorted(path.name for path in self.root.iterdir() if path.name.startswith('.pentad-private')), [])

    @unittest.skipUnless(have('7z') and have('tar'), '7-Zip and tar are required')
    def test_archive_round_trips_and_encrypted_archives(self):
        (self.root / 'one').mkdir()
        (self.root / 'two').mkdir()
        first, second = self.root / 'one' / 'note.txt', self.root / 'two' / 'note.txt'
        first.write_text('first')
        second.write_text('second')
        packed = self.run_op('archive.create', [first, second], format='zip')['outputs'][0]
        archive = self.root / 'one' / packed['name']
        self.assertEqual(sorted(zipfile.ZipFile(archive).namelist()), ['note (2).txt', 'note.txt'])
        extracted = self.run_op('archive.extract', [archive])['outputs'][0]
        self.assertEqual((self.root / 'one' / extracted['name'] / 'note (2).txt').read_text(), 'second')
        tarball = self.run_op('archive.create', [first], format='tar.zst')['outputs'][0]
        self.assertEqual(tarball['name'], 'note.tar.zst')
        unpacked = self.run_op('archive.extract', [self.root / 'one' / tarball['name']])['outputs'][0]
        self.assertEqual(unpacked['name'], 'note')
        secret = self.root / 'secret.7z'
        subprocess.run(['7z', 'a', '-pSecret', '-mhe=on', str(secret), str(first)], check=True, capture_output=True)
        with self.assertRaises(ToolError) as locked:
            self.run_op('archive.extract', [secret])
        self.assertIn('encrypted', str(locked.exception))
        opened = self.run_op('archive.extract', [secret], password='Secret')['outputs'][0]
        self.assertEqual((self.root / opened['name'] / 'note.txt').read_text(), 'first')
        self.assert_no_work_dirs()

    def progress_of(self, operation, paths, **options):
        seen = []
        with core.bind_progress(seen.append):
            result = self.run_op(operation, paths, **options)
        return seen, result

    def test_progress_counts_bytes_and_files(self):
        first, second = self.root / 'a.bin', self.root / 'b.bin'
        first.write_bytes(b'x' * (3 * 1024 * 1024))
        second.write_bytes(b'y' * (1024 * 1024))
        seen, result = self.progress_of('checksum', [first, second])
        self.assertEqual(len(result['text'].splitlines()), 2)
        self.assertEqual(seen, [0.25, 0.5, 0.75, 1.0])
        # Nobody listening: reports are dropped and the result is the same.
        self.assertEqual(self.run_op('checksum', [first, second])['text'], result['text'])
        steps = []
        with core.bind_progress(steps.append):
            for item in core.each(['a', 'b', 'c', 'd']):
                if item == 'b':
                    core.report(0.5)
        self.assertEqual(steps, [0.0, 0.25, 0.375, 0.5, 0.75])

    @unittest.skipUnless(have('ffmpeg'), 'ffmpeg is required')
    def test_progress_follows_the_encoded_length(self):
        video = self.root / 'clip.mkv'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=4:size=160x120:rate=10',
                        '-c:v', 'libx264', str(video)], check=True)
        seen, result = self.progress_of('media.video', [video], quality='small')
        self.assertEqual(result['outputs'][0]['name'], 'clip.mp4')
        self.assertGreater(len(seen), 1)
        self.assertEqual(seen, sorted(seen))
        self.assertTrue(all(0 <= value <= 1 for value in seen))
        self.assertGreater(seen[-1], 0.9)
        self.assert_no_work_dirs()

    def test_checksums_files_and_text_and_compares(self):
        path = self.root / 'data.bin'
        path.write_bytes(b'abc')
        sha = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
        result = self.run_op('checksum', [path], expected=sha.upper())
        self.assertEqual(result['text'], f'{sha}  data.bin')
        self.assertTrue(result['match'])
        self.assertFalse(self.run_op('checksum', [path], algorithm='md5', expected='00')['match'])
        self.assertEqual(execute({'operation': 'checksum', 'inputs': [], 'text': 'abc', 'options': {}})['text'], sha)
        with self.assertRaises(ToolError):
            self.run_op('checksum', [path], algorithm='crc')


class ProcessTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)

    def tearDown(self):
        self.directory.cleanup()

    @unittest.skipUnless(HAS_FILE_OWNER, "Requires installed Pentad Tools owner")
    def test_sigterm_stops_the_cli_and_removes_partial_work(self):
        fake = self.root / 'bin'
        fake.mkdir()
        marker = self.root / 'started'
        script = fake / 'qpdf'
        script.write_text(f'#!/bin/sh\necho $$ > {marker}\nexec sleep 30\n')
        script.chmod(0o755)
        pdf = self.root / 'doc.pdf'
        pdf.write_bytes(b'%PDF-1.4\n')
        request = json.dumps({'operation': 'pdf.extract', 'inputs': [uri(pdf)], 'options': {'pages': '1'}}).encode()
        env = dict(os.environ, PATH=f'{fake}:{os.environ.get("PATH", "")}')
        process = subprocess.Popen([sys.executable, '-I', str(HELPER)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
        try:
            process.stdin.write(request)
            process.stdin.close()
            deadline = time.monotonic() + 10
            while not marker.exists() and time.monotonic() < deadline:
                time.sleep(0.05)
            self.assertTrue(marker.exists(), 'fake CLI never started')
            child = int(marker.read_text())
            process.send_signal(signal.SIGTERM)
            result = json.loads(process.stdout.read())
            self.assertEqual(process.wait(timeout=10), 1)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            process.stdout.close()
            process.stdin.close()
        self.assertTrue(result['cancelled'])
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)
        self.assertEqual([path.name for path in self.root.iterdir() if path.name.startswith('.pentad-tool-')], [])

    def test_reports_invalid_requests_as_json(self):
        result = subprocess.run([sys.executable, '-I', str(HELPER)], input=b'not json', capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0)
        self.assertFalse(json.loads(result.stdout)['ok'])


if __name__ == '__main__':
    unittest.main()
