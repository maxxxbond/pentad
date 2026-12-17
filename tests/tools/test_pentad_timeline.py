import importlib.util
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
SPEC = importlib.util.spec_from_file_location("pentad_timeline", TOOLS / "pentad_timeline.py")
timeline = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(timeline)


class TimelineTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / "timeline"

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_mark_is_cleaned_and_checked(self):
        mark = timeline.make_mark("player", "  Marked\x07 ", 1800000000123.6, "player")
        self.assertEqual(mark, {"t": 1800000000123, "kind": "player", "label": "Marked", "source": "player"})
        self.assertEqual(timeline.make_mark("shot", "", 1)["label"], "Shot")
        with self.assertRaises(ValueError):
            timeline.make_mark("launch", "x", 1)
        with self.assertRaises(ValueError):
            timeline.make_mark("player", "x", 1, detail=["no"])
        with self.assertRaises(ValueError):
            timeline.make_mark("player", "x", 1, detail={"text": "a" * 3000})
        self.assertEqual(len(timeline.make_mark("player", "x" * 200, 1)["label"]), timeline.LABEL_MAX)

    def test_marks_from_every_file_are_read_by_time(self):
        now = time.time()
        at = int(now * 1000)
        timeline.append(timeline.make_mark("player", "Marked", at - 5000, "player"), self.root, now)
        timeline.append(timeline.make_mark("note", "Voice note", at - 1000, "player", {"audio": "/n.ogg", "seconds": 4}), self.root, now)
        # Another writer's file in the agreed format (tools/pentad_game_diag.py), and junk around it.
        (self.root / "diagnostics-1800000000.jsonl").write_text("\n".join([
            json.dumps({"t": at - 3000, "kind": "stutter", "label": "Stutter", "source": "diagnostics",
                        "detail": {"seconds": 1.2, "worstMs": 80, "cause": "vram", "text": "Video memory was full."}}),
            "not json",
            json.dumps({"t": "soon", "kind": "player"}),
            json.dumps({"t": at - 2000, "kind": "unknown"}),
            json.dumps({"t": at - 60000, "kind": "crash", "label": "Crash"}),
        ]) + "\n")
        marks = timeline.read(at - 10000, at, self.root)
        self.assertEqual([mark["kind"] for mark in marks], ["player", "stutter", "note"])
        self.assertEqual(marks[1]["detail"]["cause"], "vram")
        self.assertEqual(marks[2]["detail"], {"audio": "/n.ogg", "seconds": 4})
        self.assertEqual(timeline.read(at - 10000, at, self.root / "missing"), [])

    def test_old_files_go_when_a_mark_is_written(self):
        now = time.time()
        self.root.mkdir(parents=True)
        old = self.root / "marks-2000-01-01.jsonl"
        old.write_text("{}\n")
        past = now - (timeline.KEEP_DAYS + 1) * 86400
        os.utime(old, (past, past))
        timeline.append(timeline.make_mark("player", "Marked", now * 1000), self.root, now)
        self.assertFalse(old.exists())
        self.assertEqual(len(list(self.root.glob("marks-*.jsonl"))), 1)

    def test_a_shout_is_found_against_the_room_and_only_once_in_a_while(self):
        finder = timeline.ShoutFinder()
        found = []
        at = 0.0
        def feed(level, windows):
            nonlocal at
            for _ in range(windows):
                start = finder.take(level, at)
                if start is not None:
                    found.append(round(start, 1))
                at += 0.1
        feed(-50, 100)   # a quiet room
        feed(-20, 2)     # too short
        feed(-50, 10)
        feed(-20, 5)     # a shout at 11.2 s
        feed(-50, 20)
        feed(-15, 5)     # within the cooldown
        feed(-50, 200)
        feed(-18, 5)     # long after
        self.assertEqual(found, [11.2, 34.2])
        # A loud room lifts the bar: talking at -30 dB in a -35 dB room is no shout.
        loud = timeline.ShoutFinder()
        hits = [loud.take(level, index / 10) for index, level in enumerate([-35] * 100 + [-30] * 10)]
        self.assertTrue(all(hit is None for hit in hits))

    def test_level_of_samples(self):
        self.assertEqual(timeline.level_db([]), -120.0)
        self.assertAlmostEqual(timeline.level_db([32767, -32768] * 10), 0.0, places=2)
        self.assertAlmostEqual(timeline.level_db([3277] * 10), -20.0, places=1)

    def test_a_note_only_goes_to_an_absolute_ogg_path(self):
        self.assertEqual(timeline.note("relative.ogg"), 2)
        self.assertEqual(timeline.note(str(self.root / "note.wav")), 2)


if __name__ == "__main__":
    unittest.main()
