import os
import shutil
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_capture_audio_roles as roles


class CaptureAudioProvenanceTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        env = patch.dict(os.environ, {'XDG_STATE_HOME': str(self.root / 'state')})
        env.start()
        self.addCleanup(env.stop)
        self.clip = self.root / 'Replay_1.mp4'
        self.clip.write_bytes(b'unchanged capture')

    def test_completed_file_keeps_ordinal_roles_but_only_for_an_exact_count(self):
        self.assertEqual(roles.capture_audio_roles(self.clip, 2), ())
        self.assertFalse(roles._database().exists(), 'reading unknown media is read-only')
        before = self.clip.stat()
        self.assertTrue(roles.note_capture_audio(self.clip, ('game', 'mic')))
        self.assertEqual(roles.capture_audio_roles(self.clip, 2), ('game', 'mic'))
        for wrong in (True, '2', 0, 1, 3):
            self.assertEqual(roles.capture_audio_roles(self.clip, wrong), ())
        self.assertEqual(self.clip.read_bytes(), b'unchanged capture')
        self.assertEqual(self.clip.stat().st_mtime_ns, before.st_mtime_ns)
        db = roles._database()
        self.assertEqual(stat.S_IMODE(db.stat().st_mode), 0o600)
        self.assertNotIn(self.clip.name.encode(), db.read_bytes())

    def test_role_of_a_single_track_is_not_inferred_from_its_index(self):
        for layout in (('mic',), ('system',), ('game',), ('system', 'mic')):
            with self.subTest(layout=layout):
                self.assertTrue(roles.note_capture_audio(self.clip, layout))
                self.assertEqual(roles.capture_audio_roles(self.clip, len(layout)), layout)
        for invalid in ((), ('random app',), ('game', 'system'), ('mic', 'system')):
            self.assertFalse(roles.note_capture_audio(self.clip, invalid))

    def test_store_only_after_sorting_and_reject_a_changed_file_even_if_mtime_is_restored(self):
        moved = self.root / 'moved.mp4'
        self.clip.rename(moved)
        self.assertTrue(roles.note_capture_audio(moved, ('mic',)))
        self.assertEqual(roles.capture_audio_roles(moved, 1), ('mic',))
        shutil.copy2(moved, self.clip)
        self.assertEqual(roles.capture_audio_roles(self.clip, 1), (), 'same bytes, name and mtime, different inode')
        moved.write_bytes(b'new')
        self.assertEqual(roles.capture_audio_roles(moved, 1), ())
        self.assertTrue(roles.note_capture_audio(moved, ('mic',)))
        old = moved.stat()
        moved.write_bytes(b'old')
        os.utime(moved, ns=(old.st_atime_ns, old.st_mtime_ns))
        self.assertEqual(roles.capture_audio_roles(moved, 1), (), 'same inode, length and restored mtime')

    def test_no_provenance_for_incomplete_files_symlinks_or_corrupt_store(self):
        empty, link = self.root / 'empty', self.root / 'link'
        empty.touch()
        link.symlink_to(self.clip)
        for bad in (self.root / 'missing', self.root, empty, link):
            self.assertFalse(roles.note_capture_audio(bad, ('mic',)))
            self.assertEqual(roles.capture_audio_roles(bad, 1), ())
        self.assertTrue(roles.note_capture_audio(self.clip, ('mic',)))
        roles._database().write_bytes(b'bad history')
        self.assertFalse(roles.note_capture_audio(self.clip, ('mic',)))
        self.assertEqual(roles.capture_audio_roles(self.clip, 1), ())
        self.assertEqual(self.clip.read_bytes(), b'unchanged capture')

    def test_history_is_bounded_and_eviction_never_changes_a_recording(self):
        with patch.object(roles, 'MAX_RECORDS', 2):
            clips = [self.root / f'video{i}.mp4' for i in range(3)]
            for clip in clips:
                clip.write_bytes(b'original')
                self.assertTrue(roles.note_capture_audio(clip, ('system', 'mic')))
            self.assertEqual(roles.capture_audio_roles(clips[0], 2), ())
            self.assertEqual(roles.capture_audio_roles(clips[1], 2), ('system', 'mic'))
            self.assertEqual(roles.capture_audio_roles(clips[2], 2), ('system', 'mic'))
            self.assertEqual(clips[0].read_bytes(), b'original')
