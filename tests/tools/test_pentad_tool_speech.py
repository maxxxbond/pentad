import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock
from urllib.parse import quote

from tools import pentad_file_tool  # noqa: F401  (puts the helper's own directory on sys.path)
from tools.pentad_file_tool import ToolError, execute

speech = sys.modules['pentad_tool_speech']

# whisper-ctranslate2 stand-in: writes <output_dir>/<input stem>.json with the words given in $FAKE_WORDS
# (a JSON list of [word, start, end]) and records its arguments.
FAKE_WHISPER = r'''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ['FAKE_LOG'], 'a') as log:
    log.write(json.dumps(['whisper'] + args) + '\n')
source = args[0]
folder = args[args.index('--output_dir') + 1]
words = json.loads(os.environ.get('FAKE_WORDS', '[]'))
segment = {'start': 0, 'end': 9, 'text': '', 'words': [{'word': w, 'start': s, 'end': e, 'probability': 0.9} for w, s, e in words]}
stem = os.path.splitext(os.path.basename(source))[0]
with open(os.path.join(folder, stem + '.json'), 'w') as out:
    json.dump({'text': '', 'segments': [segment] if words else [], 'language': 'en'}, out)
'''
# auto-editor stand-in: copies the input to -o and records its arguments.
FAKE_AUTO_EDITOR = r'''#!/usr/bin/env python3
import json, os, shutil, sys
args = sys.argv[1:]
with open(os.environ['FAKE_LOG'], 'a') as log:
    log.write(json.dumps(['auto-editor'] + args) + '\n')
shutil.copyfile(args[0], args[args.index('-o') + 1])
'''
WORDS = [[' Hello', 0.5, 0.9], [' there,', 1.0, 1.4], [' this', 3.0, 3.2], [' is', 3.25, 3.4], [' Pentad.', 3.5, 4.0]]


def uri(path):
    return 'file://' + quote(str(path), safe='/')


class PureSpeechTests(unittest.TestCase):
    def test_reads_only_well_formed_timed_words(self):
        result = {'segments': [{'words': [{'word': ' a', 'start': 0, 'end': 1}, {'word': ' b', 'start': 2, 'end': 1},
                                          {'word': 3, 'start': 0, 'end': 1}, {'word': ' c', 'start': True, 'end': 2},
                                          None, {'word': ' d', 'start': 1.5, 'end': 2.0}]}, 'oops']}
        self.assertEqual([w['word'] for w in speech.words_of(result)], [' a', ' d'])
        self.assertEqual(speech.words_of({'segments': None}), [])
        self.assertEqual(speech.words_of([]), [])

    def test_cues_hold_at_most_the_chosen_number_of_words(self):
        words = [{'word': w, 'start': s, 'end': e} for w, s, e in WORDS]
        self.assertEqual(speech.cues(words, 2), [(0.5, 1.4, 'Hello there,'), (3.0, 3.4, 'this is'), (3.5, 4.0, 'Pentad.')])

    def test_writes_srt_and_webvtt_times(self):
        lines = [(0.5, 61.25, 'Hi'), (3661.0, 3662.5, 'Later')]
        self.assertEqual(speech.subtitle_text(lines, 'srt'),
                         '1\n00:00:00,500 --> 00:01:01,250\nHi\n\n2\n01:01:01,000 --> 01:01:02,500\nLater\n')
        self.assertTrue(speech.subtitle_text(lines, 'vtt').startswith('WEBVTT\n\n00:00:00.500 --> 00:01:01.250\nHi\n'))

    def test_keeps_every_word_with_padding_and_merges_overlaps(self):
        words = [{'word': w, 'start': s, 'end': e} for w, s, e in WORDS]
        self.assertEqual(speech.keep_spans(words, 0.12), [[0.38, 1.52], [2.88, 4.12]])
        self.assertEqual(speech.keep_spans([{'word': 'a', 'start': 0.05, 'end': 0.2}], 0.12)[0][0], 0.0)


class SpeechOperationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.log = self.root / 'log'
        self.log.write_text('')
        for name, body in (('whisper-ctranslate2', FAKE_WHISPER), ('auto-editor', FAKE_AUTO_EDITOR)):
            (self.bin / name).write_text(body)
            (self.bin / name).chmod(0o755)
        self.media = self.root / 'media'
        self.media.mkdir()
        self.env = mock.patch.dict(os.environ, {'PATH': f'{self.bin}:{os.environ.get("PATH", "")}', 'FAKE_LOG': str(self.log),
                                                'FAKE_WORDS': json.dumps(WORDS)})
        self.env.start()

    def tearDown(self):
        self.env.stop()
        self.directory.cleanup()

    def calls(self, program):
        return [json.loads(line)[1:] for line in self.log.read_text().splitlines() if json.loads(line)[0] == program]

    def run_tool(self, operation, path, options=None):
        return execute({'operation': operation, 'inputs': [uri(path)], 'options': options or {}})

    def test_subtitles_are_written_next_to_the_video(self):
        video = self.media / 'My talk.mp4'
        video.write_bytes(b'not really a video')
        result = self.run_tool('media.subtitles', video, {'words': '5', 'language': 'uk'})
        self.assertTrue(result['ok'], result)
        srt = self.media / 'My talk.srt'
        self.assertEqual(srt.read_text(), '1\n00:00:00,500 --> 00:00:04,000\nHello there, this is Pentad.\n')
        (args,) = self.calls('whisper')
        self.assertTrue(args[0].startswith('input-'), 'the file name never reaches the CLI')
        for pair in (['--model', 'small'], ['--output_format', 'json'], ['--word_timestamps', 'True'], ['--language', 'uk']):
            self.assertIn(pair, [args[i:i + 2] for i in range(len(args) - 1)])

    def test_webvtt_and_detected_language(self):
        video = self.media / 'clip.mkv'
        video.write_bytes(b'x')
        self.assertTrue(self.run_tool('media.subtitles', video, {'format': 'vtt'})['ok'])
        self.assertTrue((self.media / 'clip.vtt').read_text().startswith('WEBVTT'))
        self.assertNotIn('--language', self.calls('whisper')[0])

    def test_no_speech_publishes_nothing(self):
        os.environ['FAKE_WORDS'] = '[]'
        video = self.media / 'quiet.mp4'
        video.write_bytes(b'x')
        with self.assertRaises(ToolError) as caught:
            self.run_tool('media.subtitles', video)
        self.assertIn('No speech found', str(caught.exception))
        with self.assertRaises(ToolError):
            self.run_tool('media.silence', video)
        self.assertEqual(sorted(path.name for path in self.media.iterdir()), ['quiet.mp4'])
        self.assertEqual(self.calls('auto-editor'), [])

    def test_missing_program_says_how_to_install_it(self):
        (self.bin / 'whisper-ctranslate2').unlink()
        video = self.media / 'clip.mp4'
        video.write_bytes(b'x')
        with mock.patch.dict(os.environ, {'PATH': str(self.bin)}), self.assertRaises(ToolError) as caught:
            self.run_tool('media.subtitles', video)
        self.assertEqual(caught.exception.reason, 'unavailable')
        self.assertIn('pipx install whisper-ctranslate2', str(caught.exception))
        self.assertNotIn('AUR', str(caught.exception))

    def test_trim_silence_keeps_padded_words_and_can_add_subtitles(self):
        video = self.media / 'take.MP4'
        video.write_bytes(b'x')
        self.assertTrue(self.run_tool('media.silence', video, {'padding': 'normal', 'subtitles': 'yes'})['ok'])
        (args,) = self.calls('auto-editor')
        spans = args[args.index('--add-in') + 1:args.index('-o')]
        self.assertEqual(spans, ['0.380sec,1.520sec', '2.880sec,4.120sec'])
        self.assertIn('--no-open', args)
        self.assertEqual(sorted(path.name for path in self.media.iterdir()), ['take-cut.mp4', 'take-cut.srt', 'take.MP4'])
        # The second pass reads the cut file, in the language the first pass detected.
        second = self.calls('whisper')[1]
        self.assertTrue(second[0].endswith('.cut.mp4'))
        self.assertEqual(second[second.index('--language') + 1], 'en')

    def test_trim_silence_takes_one_file(self):
        first, second = self.media / 'a.mp4', self.media / 'b.mp4'
        first.write_bytes(b'x')
        second.write_bytes(b'x')
        with self.assertRaises(ToolError):
            execute({'operation': 'media.silence', 'inputs': [uri(first), uri(second)], 'options': {}})

    @unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'), 'ffmpeg missing')
    def test_burns_subtitles_into_the_picture(self):
        video = self.media / 'real clip.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=size=320x240:rate=10',
                        '-f', 'lavfi', '-i', 'sine=frequency=440', '-t', '4', '-shortest', '-pix_fmt', 'yuv420p', str(video)],
                       check=True)
        self.assertTrue(self.run_tool('media.subtitles', video, {'burn': 'yes'})['ok'])
        out = self.media / 'real clip-subtitled.mp4'
        probe = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'stream=codec_type', '-of', 'csv=p=0', str(out)],
                               capture_output=True, text=True, check=True)
        self.assertEqual(sorted(probe.stdout.split()), ['audio', 'video'])
        self.assertFalse((self.media / 'real clip.srt').exists())


if __name__ == '__main__':
    unittest.main()
