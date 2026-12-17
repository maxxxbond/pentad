"""Worker and one-shot regressions with private inputs, process pipes and injected failures."""
import io
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

from tools import pentad_worker as worker

core = worker.core
media = sys.modules['pentad_tool_media']


class ProgressPipeTests(unittest.TestCase):
    def test_timeout_includes_stdin_when_the_tool_does_not_read(self):
        with self.assertRaises(core.ToolError) as failure:
            core.run([sys.executable, '-c', 'import time; time.sleep(1)'], None, 0.2,
                     stdin=b'x' * (2 * 1024 * 1024), on_line=lambda line: None)
        self.assertEqual(failure.exception.reason, 'timeout')

    def test_timeout_includes_pipe_eof_after_the_leader_exits(self):
        # Hold the write end here as a helper's descendant could. No orphan process.
        read_fd, write_fd = os.pipe()
        with os.fdopen(read_fd, 'rb') as reader, os.fdopen(write_fd, 'wb') as writer:
            err_fd, err_writer = os.pipe()
            os.close(err_writer)
            with os.fdopen(err_fd, 'rb') as errors:
                process = mock.Mock(stdout=reader, stderr=errors, stdin=None)
                release = threading.Timer(0.5, writer.close)
                release.start()
                try:
                    with self.assertRaises(subprocess.TimeoutExpired):
                        core._communicate_lines(process, None, 0.1, lambda line: None)
                finally:
                    release.cancel()
                    release.join(1)

    def test_progress_preserves_both_streams_and_last_unterminated_line(self):
        lines = []
        script = ("import sys; sys.stderr.buffer.write(b'e' * 100000); "
                  "sys.stdout.buffer.write(sys.stdin.buffer.read())")
        data = b'line\n' + b'x' * 100000 + b'\nlast'
        result = core.run([sys.executable, '-c', script], None, 5, stdin=data, on_line=lines.append)
        self.assertEqual(result, (0, data, b'e' * 100000))
        self.assertEqual(lines, ['line', 'x' * 100000, 'last'])


class MediaJobTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.source = self.root / 'notes.pdf'
        self.source.write_bytes(b'%PDF-1.4\n')
        self.scope = self.enterContext(core.bind_scope(core.CancelScope()))
        self.ctx = mock.Mock(cache=worker.WorkerCache(self.root / 'cache'), check=self.scope.check)

    def execute(self, operation, **options):
        return worker.file_tool.execute({'operation': operation, 'inputs': [self.source.as_uri()], 'options': options})

    def test_cancellation_during_result_description_rolls_back_the_job(self):
        def describe(path):
            self.scope.cancel()
            return core.describe(path)

        def render(job, argv):
            job.scratch(argv[-1]).write_bytes(b'new image')

        with mock.patch.object(worker.image, '_magick', render), mock.patch.object(worker.file_tool, 'describe', describe):
            with self.assertRaises(core.Cancelled):
                self.execute('image.convert')
        self.assertEqual(sorted(p.name for p in self.root.iterdir()), ['cache', 'notes.pdf'])

    def test_failed_batch_never_discards_a_replacement_at_a_published_path(self):
        job = core.Job([self.source])
        self.addCleanup(job.cleanup)
        for name in ('first', 'second'):
            result = job.scratch(name)
            result.write_bytes(b'generated')
            job.publish(result, name, '.png')
        replacement = self.root / 'replacement.png'
        replacement.write_bytes(b'other file')
        replacement.replace(self.root / 'first.png')
        job.discard_outputs()
        self.assertFalse((self.root / 'second.png').exists())
        self.assertEqual((self.root / 'first.png').read_bytes(), b'other file')

    def test_no_output_is_published_after_cancellation(self):
        job = core.Job([self.source])
        self.addCleanup(job.cleanup)
        result = job.scratch('out.png')
        result.write_bytes(b'new image')
        self.scope.cancel()
        with self.assertRaises(core.Cancelled):
            job.publish(result, 'notes', '.png')
        self.assertFalse((self.root / 'notes.png').exists())

    def test_input_bytes_belong_to_the_input_not_a_later_file_at_the_same_path(self):
        def render(job, argv):
            job.scratch(argv[-1]).write_bytes(b'new image')
            self.source.unlink()

        with mock.patch.object(worker.image, '_magick', render):
            result = self.execute('image.convert')
        self.assertEqual(result['inputBytes'], len(b'%PDF-1.4\n'))
        self.assertEqual((self.root / 'notes.jpg').read_bytes(), b'new image')

    def test_folder_description_excludes_links_and_stops_on_cancel(self):
        folder = self.root / 'pages'
        folder.mkdir()
        (folder / 'page.png').write_bytes(b'1234')
        (folder / 'link').symlink_to(self.source)
        self.assertEqual(core.describe(folder)['sizeBytes'], 4)
        self.scope.cancel()
        with self.assertRaises(core.Cancelled):
            core.describe(folder)

    def test_page_ranges_are_ordered_unique_and_cancellable(self):
        self.assertEqual(core.parse_pages('5-1, 3-6, 1, z', 8), [5, 4, 3, 2, 1, 6, 8])
        self.scope.cancel()
        with self.assertRaises(core.Cancelled):
            core.parse_pages('1-z', 4000)

    def test_text_extraction_reads_in_chunks_and_counts_words_across_boundaries(self):
        text = 'x' * (core.MAX_TEXT + 1) + ' two\nthree \f'
        self.enterContext(mock.patch.object(worker.pdf, '_plain_pdf', return_value='input.pdf'))

        def extract(argv, cwd, timeout):
            with open(cwd / 'out.txt', 'w', encoding='utf-8') as target:
                target.write(text)

        class LimitedReader(io.StringIO):
            def read(self, size=-1):
                if not 0 < size <= core.MAX_TEXT + 1:
                    raise AssertionError('unbounded text read')
                return super().read(size)

        with mock.patch.object(worker.pdf, 'run', extract), mock.patch.object(Path, 'open', return_value=LimitedReader(text)):
            result = self.execute('pdf.text')
        self.assertEqual(result['summary'], '3 words (preview truncated)')
        self.assertEqual(result['text'], text[:core.MAX_TEXT])
        self.assertEqual((self.root / 'notes.txt').read_text(), text)

    def test_worker_reads_only_the_preview_and_one_extra_character(self):
        text = 'A' * (core.MAX_TEXT + 100)
        original_open = Path.open
        preview = io.StringIO(text)
        read = self.enterContext(mock.patch.object(preview, 'read', wraps=preview.read))

        def open_text(path, *args, **kwargs):
            return preview if path.name == 'out.txt' else original_open(path, *args, **kwargs)

        self.enterContext(mock.patch.object(worker, 'engine_version', return_value='test'))
        self.enterContext(mock.patch.object(worker.pdf, '_plain_pdf', return_value='input.pdf'))
        self.enterContext(mock.patch.object(worker.pdf, 'run'))
        self.enterContext(mock.patch.object(worker, 'run'))
        with mock.patch.object(Path, 'open', open_text):
            result = worker.op_pdf_text({'uri': self.source.as_uri()}, self.ctx)
        self.assertEqual(result['value'], {'text': text[:core.MAX_TEXT], 'truncated': True})
        read.assert_called_once_with(core.MAX_TEXT + 1)

    def test_pdf_unlock_keeps_engine_errors_separate_from_wrong_password(self):
        self.enterContext(mock.patch.object(worker.pdf, '_encrypted', return_value=True))
        for reason in ('timeout', 'unavailable', 'io'):
            message = 'invalid password' if reason == 'io' else 'qpdf failed'
            with self.subTest(reason=reason), mock.patch.object(worker.pdf, 'run', side_effect=core.ToolError(message, reason=reason)):
                with self.assertRaises(core.ToolError) as error:
                    self.execute('pdf.unlock', password='example')
                self.assertEqual(error.exception.reason, reason)
                self.assertEqual(str(error.exception), 'Wrong password' if reason == 'io' else message)

    @unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'), 'FFmpeg is required')
    def test_trim_beyond_eof_never_publishes_an_empty_container_or_the_last_keyframe(self):
        self.source = self.root / 'short.mp4'
        subprocess.run(['ffmpeg', '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=s=64x64:r=5:d=1',
                        '-c:v', 'mpeg4', str(self.source)], check=True, timeout=10)
        for precise in ('yes', 'no'):
            with self.subTest(precise=precise), self.assertRaises(core.ToolError):
                self.execute('media.trim', start='30', precise=precise)
        self.assertEqual(list(self.root.glob('*trimmed*')), [])
        self.assertTrue(self.execute('media.trim', start='0.1', end='0.8')['ok'])

    def test_audio_probe_failure_is_not_a_single_track_and_silence_is_valid(self):
        job = mock.Mock(work=self.root)
        with mock.patch.object(media, 'run', return_value=(0, b'', b'')):
            self.assertEqual(media._audio_tracks(job, 'silent.mp4'), 0)
        with mock.patch.object(media, 'run', side_effect=core.ToolError('slow probe', reason='timeout')):
            with self.assertRaises(core.ToolError) as error:
                media._audio_tracks(job, 'multi.mp4')
            self.assertEqual(error.exception.reason, 'timeout')
            self.assertEqual(media._duration(job, 'optional.mp4'), 0)

    def test_program_and_global_stream_listings_are_not_double_counted(self):
        job = mock.Mock(work=self.root)
        with mock.patch.object(media, 'run', return_value=(0, b'1\n2\n\n1\n2\n', b'')):
            self.assertEqual(media._audio_tracks(job, 'program.ts'), 2)
        with mock.patch.object(media, 'run', return_value=(0, b'N/A\n', b'')), self.assertRaises(core.ToolError):
            media._audio_tracks(job, 'broken.ts')

    def test_failed_reel_probe_is_not_silently_treated_as_a_short_clip(self):
        job = mock.Mock(inputs=[self.source, self.source], work=self.root)
        with mock.patch.object(media, 'run', side_effect=core.ToolError('probe stopped', reason='timeout')):
            with self.assertRaises(core.ToolError) as error:
                media.media_reel(job, {})
        self.assertEqual(error.exception.reason, 'timeout')

    def test_language_cannot_change_between_cache_key_and_ocr(self):
        self.enterContext(mock.patch.object(worker, 'engine_version', return_value='test engine'))
        for words in (False, True):
            with self.subTest(words=words), mock.patch.object(worker.image, 'ocr_languages', side_effect=[['ukr'], ['eng']]), \
                    mock.patch.object(worker.image, 'run', return_value=(0, b'', b'')) as run:
                payload = {'uri': self.source.as_uri(), 'language': 'ukr', 'words': words}
                worker.op_image_ocr(payload, self.ctx)
                command = run.call_args.args[0]
                self.assertEqual(command[command.index('-l') + 1], 'ukr')

    def test_cancelled_compute_is_not_cached_or_reported_as_success(self):
        def compute(job):
            self.scope.cancel()
            return {'text': 'partial'}

        with self.assertRaises(core.Cancelled):
            worker._cached(self.ctx, 'pdf.text', {}, {'uri': self.source.as_uri()}, 'fake', compute)
        self.assertEqual(self.ctx.cache.stats()['stores'], 0)

    def test_cancel_during_cache_lookup_is_not_a_success(self):
        def lookup(key):
            self.scope.cancel()
            return {'text': 'hit'}

        with mock.patch.object(self.ctx.cache, 'get', lookup), self.assertRaises(core.Cancelled):
            worker._cached(self.ctx, 'pdf.text', {}, {'uri': self.source.as_uri()}, 'fake', self.fail)

    def test_cancelled_folder_keeps_the_entire_tree_if_any_descendant_changed(self):
        for kind in ('edit', 'new', 'link', 'missing'):
            with self.subTest(kind=kind):
                job = core.Job([self.source])
                self.addCleanup(job.cleanup)
                folder = job.scratch('folder')
                (folder / 'inner').mkdir(parents=True)
                (folder / 'keep').write_bytes(b'owned')
                (folder / 'inner/file').write_bytes(b'generated')
                result = job.publish(folder, kind)
                if kind == 'edit':
                    (result / 'inner/file').write_bytes(b'user edit')
                elif kind == 'new':
                    (result / 'inner/new').write_bytes(b'user file')
                elif kind == 'link':
                    (result / 'inner/link').symlink_to(self.root)
                else:
                    (result / 'inner/file').unlink()
                job.discard_outputs()
                self.assertEqual((result / 'keep').read_bytes(), b'owned')
                if kind == 'new':
                    self.assertEqual((result / 'inner/new').read_bytes(), b'user file')
                if kind == 'edit':
                    self.assertEqual((result / 'inner/file').read_bytes(), b'user edit')
                self.assertTrue(self.source.exists())

    def test_unchanged_folder_rollback_unlinks_symlinks_without_following_them(self):
        job = core.Job([self.source])
        self.addCleanup(job.cleanup)
        folder = job.scratch('folder')
        (folder / 'inner').mkdir(parents=True)
        (folder / 'inner/file').write_bytes(b'generated')
        (folder / 'inner/link').symlink_to(self.root)
        (folder / 'broken').symlink_to('gone')
        result = job.publish(folder, 'output')
        self.scope.cancel()
        job.discard_outputs()
        self.assertFalse(result.exists())
        self.assertEqual(self.source.read_bytes(), b'%PDF-1.4\n')

    def test_publish_never_replaces_a_file_created_after_a_reservation(self):
        job = core.Job([self.source])
        self.addCleanup(job.cleanup)
        result = job.scratch('result')
        result.write_bytes(b'generated')
        original_replace = os.replace

        def late_file(src, dst):
            # If an implementation reserves a placeholder then replaces it, a
            # concurrent writer can claim the path between the two syscalls.
            Path(dst).write_bytes(b'user file')
            original_replace(src, dst)

        with mock.patch.object(os, 'replace', side_effect=late_file) as replace:
            published = job.publish(result, 'result')
        self.assertFalse(replace.called)
        self.assertEqual(published.read_bytes(), b'generated')
        another = job.scratch('more')
        another.write_bytes(b'second')
        self.assertEqual(job.publish(another, 'result').name, 'result (2)')
        self.assertEqual(published.read_bytes(), b'generated')


class ProgressDeadlineTests(unittest.TestCase):
    def test_slow_progress_consumer_cannot_release_later_records_after_the_deadline(self):
        seen = []

        def slow(line):
            seen.append(line)
            if line == 'first':
                threading.Event().wait(0.6)

        with self.assertRaises(core.ToolError) as failure:
            core.run([sys.executable, '-c', 'print("first"); print("second")'], None, 0.5, on_line=slow)
        self.assertEqual(failure.exception.reason, 'timeout')
        self.assertEqual(seen, ['first'])


class ArchiveRollbackTests(unittest.TestCase):
    def test_hardlinked_output_is_left_whole_before_any_name_is_unlinked(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        source = root / 'archive.tar'
        source.touch()
        job = core.Job([source])
        self.addCleanup(job.cleanup)
        folder = job.scratch('archive')
        (folder / 'subfolder').mkdir(parents=True)
        (folder / 'subfolder/original').write_bytes(b'payload')
        os.link(folder / 'subfolder/original', folder / 'alias')
        (folder / 'subfolder/other').write_bytes(b'keep')
        result = job.publish(folder, 'archive')
        job.discard_outputs()
        self.assertEqual((result / 'subfolder/other').read_bytes(), b'keep')
        self.assertEqual((result / 'alias').read_bytes(), b'payload')
        self.assertTrue((result / 'alias').samefile(result / 'subfolder/original'))
