import importlib.util
import os
import random
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import cairo

MODULE_PATH = Path(__file__).resolve().parents[2] / "tools" / "pentad_long_capture.py"
SPEC = importlib.util.spec_from_file_location("pentad_long_capture", MODULE_PATH)
long_capture = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(long_capture)

WIDTH = 64


def row(seed: int) -> bytes:
    rng = random.Random(seed)
    return bytes(rng.randrange(256) for _ in range(WIDTH * 3))


BLANK = bytes([255]) * (WIDTH * 3)


def page(lines: int) -> list[bytes]:
    """A page of telling rows with runs of blank lines between paragraphs, as text pages have."""
    rows = []
    for index in range(lines):
        rows.append(BLANK if index % 9 in (7, 8) else row(index))
    return rows


def frame(rows: list[bytes]) -> "long_capture.Frame":
    return long_capture.Frame(WIDTH, len(rows), b"".join(rows))


def window(content: list[bytes], offset: int, height: int, header=(), footer=()) -> "long_capture.Frame":
    body = height - len(header) - len(footer)
    return frame(list(header) + content[offset:offset + body] + list(footer))


class StitchTest(unittest.TestCase):
    def test_scrolled_frames_become_the_whole_page(self):
        content = page(400)
        stitcher = long_capture.Stitcher(window(content, 0, 100))
        for offset in (13, 40, 41, 77, 120, 160, 200, 250, 300):
            self.assertEqual(stitcher.add(window(content, offset, 100)), "added")
        self.assertEqual(stitcher.rows(), content[:400])
        self.assertEqual(stitcher.frames, 10)

    def test_a_sticky_header_and_footer_are_kept_once(self):
        content = page(300)
        header = [row(10_000 + index) for index in range(12)]
        footer = [row(20_000 + index) for index in range(6)]
        stitcher = long_capture.Stitcher(window(content, 0, 120, header, footer))
        for offset in (30, 60, 95, 140, 198):
            self.assertEqual(stitcher.add(window(content, offset, 120, header, footer)), "added")
        self.assertEqual(stitcher.rows(), header + content[:300] + footer)

    def test_an_unchanged_area_adds_nothing_and_a_jump_is_missed(self):
        content = page(500)
        stitcher = long_capture.Stitcher(window(content, 0, 100))
        self.assertEqual(stitcher.add(window(content, 0, 100)), "same")
        self.assertEqual(stitcher.add(window(content, 300, 100)), "missed")
        self.assertEqual(stitcher.add(window(content, 50, 100)), "added")
        # Scrolling back up is not added either.
        self.assertEqual(stitcher.add(window(content, 20, 100)), "missed")
        self.assertEqual(stitcher.rows(), content[:150])
        self.assertEqual(stitcher.misses, 2)

    def test_a_moving_scroll_bar_does_not_break_the_match(self):
        content = page(300)

        def with_thumb(f, position):
            rows = []
            for index, line in enumerate(f.rows):
                mark = bytes([0]) * 9 if position <= index < position + 20 else bytes([200]) * 9
                rows.append(line[:-9] + mark)
            return frame(rows)

        stitcher = long_capture.Stitcher(with_thumb(window(content, 0, 100), 0))
        self.assertEqual(stitcher.add(with_thumb(window(content, 30, 100), 10)), "added")
        self.assertEqual(len(stitcher.rows()), 130)

    def test_the_picture_stops_at_its_size_limit(self):
        content = page(400)
        with patch.object(long_capture, "MAX_HEIGHT", 150):
            stitcher = long_capture.Stitcher(window(content, 0, 100))
            stitcher.add(window(content, 40, 100))
            stitcher.add(window(content, 80, 100))
            self.assertEqual(stitcher.height, 150)
            self.assertEqual(stitcher.room(), 0)

    def test_a_frame_of_another_size_stops_the_capture(self):
        stitcher = long_capture.Stitcher(window(page(200), 0, 100))
        with self.assertRaises(long_capture.CaptureError):
            stitcher.add(window(page(200), 10, 90))


class RunTest(unittest.TestCase):
    def test_a_capture_ends_by_itself_and_leaves_a_private_session(self):
        content = page(260)
        frames = [window(content, offset, 100) for offset in (0, 30, 70, 120, 160)]
        sequence = iter(frames)
        last = frames[-1]
        messages = []
        with tempfile.TemporaryDirectory() as runtime, \
                patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime}), \
                patch.object(long_capture.shutil, "which", return_value="/usr/bin/grim"), \
                patch.object(long_capture, "grab", side_effect=lambda geometry: next(sequence, last)), \
                patch.object(long_capture, "INTERVAL", 0), patch.object(long_capture, "IDLE_SECONDS", 0.05), \
                patch.object(long_capture, "emit", side_effect=messages.append), \
                patch.object(long_capture.signal, "signal"):
            os.chmod(runtime, 0o700)
            self.assertEqual(long_capture.run("0,0 64x100"), 0)
            done = messages[-1]
            self.assertTrue(done["ok"])
            self.assertEqual((done["width"], done["height"], done["frames"]), (WIDTH, 260, 5))
            self.assertEqual(os.path.dirname(done["path"]), os.path.join(runtime, "pentad-screenshot-" + done["session"]))
            self.assertEqual(os.stat(os.path.dirname(done["path"])).st_mode & 0o777, 0o700)
            self.assertEqual(cairo.ImageSurface.create_from_png(done["path"]).get_height(), 260)
        self.assertTrue(all(message["event"] == "frame" for message in messages[:-1]))

    def test_without_grim_it_says_what_is_missing(self):
        messages = []
        with patch.object(long_capture.shutil, "which", return_value=None), \
                patch.object(long_capture, "emit", side_effect=messages.append):
            self.assertEqual(long_capture.main(["x", "--geometry", "0,0 64x100"]), 1)
        self.assertEqual(messages, [{"ok": False, "error": "Long screenshots need grim"}])


class FormatTest(unittest.TestCase):
    def test_geometry_is_checked(self):
        self.assertEqual(long_capture.parse_geometry("10,-20 300x400"), (10, -20, 300, 400))
        for text in ("10,20 300x", "10,20 4x400", "1,2 3x4; rm", "", None):
            with self.assertRaises(long_capture.CaptureError):
                long_capture.parse_geometry(text)

    def test_ppm_frames_are_read(self):
        pixels = bytes(range(12))
        self.assertEqual(long_capture.parse_ppm(b"P6\n2 2\n255\n" + pixels), (2, 2, pixels))
        self.assertEqual(long_capture.parse_ppm(b"P6 # grim\n2 2 255\n" + pixels)[2], pixels)
        with self.assertRaises(long_capture.CaptureError):
            long_capture.parse_ppm(b"P6\n2 2\n255\n" + pixels[:5])
        with self.assertRaises(long_capture.CaptureError):
            long_capture.parse_ppm(b"P5\n2 2\n255\n" + pixels)

    def test_the_picture_is_written_with_its_colors(self):
        rows = [bytes([255, 0, 0]) * WIDTH, bytes([0, 128, 255]) * WIDTH]
        with tempfile.TemporaryDirectory() as directory:
            path = os.path.join(directory, "long.png")
            long_capture.write_png(rows, WIDTH, path)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            surface = cairo.ImageSurface.create_from_png(path)
            self.assertEqual((surface.get_width(), surface.get_height()), (WIDTH, 2))
            data = surface.get_data()
            stride = surface.get_stride()
            self.assertEqual(tuple(data[0:3]), (0, 0, 255))
            self.assertEqual(tuple(data[stride:stride + 3]), (255, 128, 0))


if __name__ == "__main__":
    unittest.main()
