"""Interruption, recovery and ownership checks for the one-shot file helper."""
import errno
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import contextmanager, redirect_stdout
from pathlib import Path
from unittest.mock import patch

from tools import pentad_files as files
from tools import pentad_lyrics_cache as lyrics

HELPER = Path(__file__).resolve().parents[2] / "tools" / "pentad-files.py"


class RecoveryTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.command = [str(HELPER), "--config-root", str(self.root),
                        "--state-root", str(self.root), "--cache-root", str(self.root)]

    def request(self, raw):
        proc = subprocess.run([sys.executable, *self.command], input=raw, timeout=3,
                              capture_output=True, check=True)
        return json.loads(proc.stdout.decode("utf-8"))

    def test_checkpoint_syncs_the_new_recovery_directory_into_its_parent(self):
        files.write_document(self.root, "theme", "before", None)
        synced = []
        sync = os.fsync

        def record(fd):
            sync(fd)
            synced.append(os.fstat(fd).st_ino)

        with patch.object(os, "fsync", record):
            result = files.checkpoint_document(self.root, "theme")
        saved = self.root / ".checkpoints" / result["checkpointId"]
        self.assertEqual(synced, [path.stat().st_ino for path in (saved, saved.parent, self.root)])

    def test_cli_classifies_read_only_failures_before_a_temp_file_exists(self):
        spec = importlib.util.spec_from_file_location("file_helper", HELPER)
        helper = importlib.util.module_from_spec(spec)
        with patch.object(sys, "path", [str(HELPER.parent), *sys.path]):
            spec.loader.exec_module(helper)
        request = b'{"operation":"write","name":"theme","text":"{}","expectedRevision":null}'
        for code, reason in [(errno.EROFS, "read-only"), (errno.EACCES, "read-only"), (errno.EIO, "io")]:
            with self.subTest(code=code), patch.object(sys, "argv", self.command), \
                    patch.object(sys, "stdin", io.TextIOWrapper(io.BytesIO(request))), \
                    patch.object(helper, "write_document", side_effect=OSError(code, "unavailable")), \
                    redirect_stdout(io.StringIO()) as reply:
                self.assertEqual(helper.main(), 0)
                self.assertEqual(json.loads(reply.getvalue()), {"ok": False, "reason": reason})

    def test_cli_reports_a_bad_utf8_document_without_poisoning_its_siblings(self):
        (self.root / "theme.json").write_bytes(b"\xff")
        (self.root / "layout.json").write_text("{}", encoding="utf-8")
        result = self.request(b'{"operation":"read-many","names":["theme","layout"]}')
        self.assertEqual(result["documents"]["theme"], {"ok": False, "reason": "invalid"})
        self.assertEqual(result["documents"]["layout"]["text"], "{}")
        self.assertEqual(self.request(b'{"operation":"read","name":"theme"}'),
                         {"ok": False, "reason": "invalid"})

    def test_cache_only_requests_cannot_write_documents_in_the_working_directory(self):
        command = [sys.executable, str(HELPER), "--config-root", "", "--state-root", ""]
        for name in ("layout", "organizer"):
            data = {"operation": "write", "name": name, "expectedRevision": None, "text": "{}"}
            proc = subprocess.run(command, cwd=self.root, input=json.dumps(data),
                                  text=True, capture_output=True, timeout=3, check=True)
            self.assertEqual(json.loads(proc.stdout), {"ok": False, "reason": "invalid"})
            self.assertEqual(list(self.root.iterdir()), [])
        (self.root / "layout.json").write_text("{}", encoding="utf-8")
        proc = subprocess.run(command, cwd=self.root, input='{"operation":"read-many","names":["layout"]}',
                              text=True, capture_output=True, timeout=3, check=True)
        self.assertEqual(json.loads(proc.stdout)["documents"]["layout"], {"ok": False, "reason": "invalid"})

    def test_cli_rejects_malformed_requests_in_one_reply(self):
        for raw in (b"{}", b"{", b'{"operation":[]}', b'{"operation":"read","name":[]}',
                    b"[" * 1500 + b"]" * 1500):
            with self.subTest(length=len(raw)):
                self.assertEqual(self.request(raw), {"ok": False, "reason": "invalid"})

    def stage(self, request_id, data=b"cover"):
        path = Path(files.artwork_prepare(self.root, request_id)["path"])
        path.write_bytes(data)
        return path

    def commit(self, request_id):
        self.stage(request_id)
        return Path(files.artwork_commit(self.root, request_id)["path"])

    def test_cancel_before_commit_lock_does_not_evict_a_valid_cover(self):
        saved = self.commit(1)
        stage = self.stage(2)
        lock = files._locked

        @contextmanager
        def cancelled(root):
            # Another helper removed the pending cover while this one waited for the lock.
            stage.unlink()
            with lock(root):
                yield

        with patch.object(files, "ARTWORK_CACHE_MAX_COUNT", 1), patch.object(files, "_locked", cancelled):
            with self.assertRaises((files.InvalidDocument, FileNotFoundError)):
                files.artwork_commit(self.root, 2)
        self.assertEqual(saved.read_bytes(), b"cover")

    def test_cancellation_respects_an_active_commit_lock(self):
        stage = self.stage(1)
        with files._locked(self.root), patch.object(files, "LOCK_TIMEOUT_SECONDS", 0):
            with self.assertRaises(files.LockTimeout):
                files.artwork_remove(self.root, 1)
        self.assertTrue(stage.is_file())

    def test_failed_publish_preserves_the_previous_cover_and_other_entries(self):
        covers = [self.commit(n) for n in (1, 2)]
        stage = self.stage(2, b"new")
        with patch.object(files, "ARTWORK_CACHE_MAX_COUNT", 2), \
                patch.object(os, "replace", side_effect=OSError("interrupted")):
            with self.assertRaises(OSError):
                files.artwork_commit(self.root, 2)
        self.assertEqual([path.read_bytes() for path in covers], [b"cover", b"cover"])
        self.assertEqual(stage.read_bytes(), b"new")

    def test_replacing_a_cover_only_charges_the_difference_to_both_limits(self):
        oldest = self.commit(1)
        newest = self.commit(2)
        os.utime(oldest, (1, 1))
        self.stage(2, b"newer")
        with patch.object(files, "ARTWORK_CACHE_MAX_COUNT", 2), \
                patch.object(files, "ARTWORK_CACHE_MAX_BYTES", 10):
            result = files.artwork_commit(self.root, 2)
        self.assertEqual(result["evicted"], [])
        self.assertEqual(oldest.read_bytes(), b"cover")
        self.assertEqual(newest.read_bytes(), b"newer")

    def test_cleanup_only_deletes_files_with_canonical_request_ids(self):
        extra = [self.root / name for name in ("cover-mine.img", "cover-01.img", ".pending-test.part")]
        for path in extra:
            path.write_bytes(b"keep")
            os.utime(path, (0, 0))
        with patch.object(files, "ARTWORK_CACHE_MAX_COUNT", 1):
            self.commit(1)
        self.assertEqual([path.read_bytes() for path in extra], [b"keep"] * len(extra))

    def test_failed_local_copy_cannot_discard_an_existing_reservation(self):
        source = self.root / "source.png"
        source.write_bytes(b"second")
        stage = self.stage(1, b"first")
        with self.assertRaises(FileExistsError):
            files.artwork_copy_local(self.root, 1, source.as_uri())
        self.assertEqual(stage.read_bytes(), b"first")

    def test_failed_copy_leaves_a_new_reservation_that_reused_the_cancelled_id(self):
        source = self.root / "source.png"
        source.write_bytes(b"first")

        def replace_while_reading(*_):
            files.artwork_remove(self.root, 1)
            self.stage(1, b"new owner")
            raise OSError("source interrupted")

        with patch.object(os, "read", replace_while_reading), self.assertRaises(OSError):
            files.artwork_copy_local(self.root, 1, source.as_uri())
        self.assertEqual((self.root / ".pending-1.part").read_bytes(), b"new owner")

    def test_decoding_cancelled_before_return_never_reports_a_reused_reservation_as_its_own(self):
        def replace_while_syncing(_):
            files.artwork_remove(self.root, 1)
            self.stage(1, b"new owner")

        with patch.object(os, "fsync", replace_while_syncing), self.assertRaises(files.InvalidDocument):
            files.artwork_decode_data(self.root, 1, "data:image/png;base64,Y292ZXI=")
        self.assertEqual((self.root / ".pending-1.part").read_bytes(), b"new owner")

    def test_lyrics_reads_do_not_create_or_chmod_the_users_cache_directory(self):
        base = self.root / "cache"
        self.assertEqual(lyrics.read_lyrics_cache(str(base))["entries"], {})
        self.assertFalse(base.exists())
        base.mkdir()
        base.chmod(0o750)
        self.assertTrue(lyrics.write_lyrics_cache(str(base), {"a": {}})["ok"])
        self.assertIn("a", lyrics.read_lyrics_cache(str(base))["entries"])
        self.assertEqual(base.stat().st_mode & 0o777, 0o750)

    def test_lyrics_read_refuses_a_fifo_without_waiting_for_a_writer(self):
        directory = self.root / "pentad" / "lyrics"
        directory.mkdir(parents=True)
        os.mkfifo(directory / lyrics.FILENAME)
        self.assertEqual(self.request(b'{"operation":"lyrics-cache-read"}'), {"ok": True, "entries": {}})

    def test_corrupt_lyrics_do_not_break_json_output_or_hide_valid_songs(self):
        directory = self.root / "pentad" / "lyrics"
        directory.mkdir(parents=True)
        path = directory / lyrics.FILENAME
        path.write_bytes(b'{"version":1,"entries":{"a":{},"b":{"savedAt":NaN},"c":{"plain":"\\ud800"}}}')
        self.assertEqual(self.request(b'{"operation":"lyrics-cache-read"}'), {"ok": True, "entries": {"a": {}}})
        path.write_bytes(b"[" * 1500 + b"]" * 1500)
        self.assertEqual(self.request(b'{"operation":"lyrics-cache-read"}'), {"ok": True, "entries": {}})

    def test_lyrics_budget_includes_escaped_utf8_keys_and_the_envelope(self):
        entries = {"small": {"savedAt": 1}, '\u2603"' * 18: {"savedAt": 2}}
        with patch.object(lyrics, "MAX_BYTES", 100):
            self.assertTrue(lyrics.write_lyrics_cache(str(self.root), entries)["ok"])
            self.assertEqual(lyrics.read_lyrics_cache(str(self.root))["entries"], {"small": entries["small"]})
