import importlib.util
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
SPEC = importlib.util.spec_from_file_location("pentad_clip_cut", TOOLS / "pentad_clip_cut.py")
clip_cut = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(clip_cut)

END = 1800000000.0


def stamped(at):
    return time.strftime("Replay_%Y-%m-%d_%H-%M-%S.mp4", time.localtime(at))


class ClipCutTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_the_stretch_stays_inside_the_clip(self):
        self.assertEqual(clip_cut.stretch(60, 40, 15), (20, 15))
        # The buffer was shorter than thought: what is left of the stretch is kept.
        self.assertEqual(clip_cut.stretch(30, 40, 15), (0.0, 5))
        self.assertEqual(clip_cut.stretch(30, 10, 15), (20, 10))
        self.assertIsNone(clip_cut.stretch(20, 40, 15))

    def test_a_taken_name_moves_on_by_a_second(self):
        source = self.root / "Replay_2000-01-01_00-00-00.mp4"
        self.assertEqual(clip_cut.free_name(source, END).name, stamped(END))
        (self.root / "Some game").mkdir()
        (self.root / "Some game" / stamped(END)).touch()
        self.assertEqual(clip_cut.free_name(source, END).name, stamped(END + 1))
        self.assertEqual(clip_cut.free_name(self.root / stamped(END), END), self.root / stamped(END))

    def test_a_failure_leaves_the_clip(self):
        source = self.root / "Replay_2000-01-01_00-00-00.mp4"
        source.write_bytes(b"not a video")
        self.assertFalse(clip_cut.cut(source, 10, 5, END * 1000)["ok"])
        self.assertEqual([item.name for item in self.root.iterdir()], [source.name])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "needs ffmpeg")
    def test_a_real_clip_is_cut_without_encoding(self):
        source = self.root / "Replay_2000-01-01_00-00-00.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=30:duration=20",
                        "-f", "lavfi", "-i", "sine=duration=20", "-f", "lavfi", "-i", "sine=frequency=300:duration=20",
                        "-map", "0", "-map", "1", "-map", "2", "-g", "60", "-pix_fmt", "yuv420p", str(source)], check=True)
        result = clip_cut.cut(source, 15, 6, END * 1000)
        self.assertTrue(result["ok"], result)
        path = Path(result["path"])
        self.assertEqual(path.name, stamped(END))
        self.assertEqual([item.name for item in self.root.iterdir()], [path.name])
        self.assertAlmostEqual(os.stat(path).st_mtime, END, places=1)
        # At most the two seconds to the picture the recorder can start from are added.
        self.assertGreaterEqual(clip_cut.duration(path), 5.9)
        self.assertLessEqual(clip_cut.duration(path), 8.1)
        kinds = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", str(path)],
                               capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(sorted(kinds), ["audio", "audio", "video"])


if __name__ == "__main__":
    unittest.main()
