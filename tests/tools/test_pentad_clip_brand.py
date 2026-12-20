import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("pentad_clip_brand", TOOLS / "pentad_clip_brand.py")
brand = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(brand)

try:
    import cairo  # noqa: F401
    HAVE_CAIRO = True
except ImportError:
    HAVE_CAIRO = False


class ClipBrandTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_system_name_is_the_name_without_its_version(self):
        (self.root / "etc").mkdir()
        (self.root / "etc/os-release").write_text('NAME="Arch Linux"\nPRETTY_NAME="Arch Linux"\nID=arch\n')
        self.assertEqual(brand.system_name(self.root), "Arch Linux")
        (self.root / "etc/os-release").write_text('NAME="Fedora Linux"\nVERSION="41 (Workstation Edition)"\nPRETTY_NAME="Fedora Linux 41"\n')
        self.assertEqual(brand.system_name(self.root), "Fedora Linux")
        (self.root / "etc/os-release").unlink()
        (self.root / "usr/lib").mkdir(parents=True)
        (self.root / "usr/lib/os-release").write_text("PRETTY_NAME='Some OS'\n")
        self.assertEqual(brand.system_name(self.root), "Some OS")
        self.assertEqual(brand.system_name(self.root / "nowhere"), "")

    def test_a_moment_follows_the_clip_by_its_file_name(self):
        moments = self.root / "state/clip-moments.json"
        self.assertTrue(brand.note("/v/Clips/Replay_1.mp4", "3 kills\n", moments))
        self.assertEqual(brand.moment("/v/Clips/Counter-Strike 2/Replay_1.mp4", moments), "3 kills")
        self.assertEqual(brand.moment("/v/Clips/Replay_2.mp4", moments), "")
        self.assertFalse(brand.note("/v/Clips/Replay_3.mp4", "   ", moments))
        moments.write_text("not json")
        self.assertEqual(brand.moment("/v/Clips/Replay_1.mp4", moments), "")

    def test_old_moments_make_room(self):
        moments = self.root / "clip-moments.json"
        for index in range(brand.MOMENTS_LIMIT + 5):
            brand.note(f"Replay_{index}.mp4", "Ace", moments)
        data = json.loads(moments.read_text())
        self.assertEqual(len(data), brand.MOMENTS_LIMIT)
        self.assertNotIn("Replay_0.mp4", data)

    def test_the_logo_is_found_by_the_games_folder_name(self):
        logo = self.root / "logo.png"
        logo.write_bytes(b"png")
        listing = lambda: [dict(title="Other"), dict(title="Half/Life: Alyx", logo=str(logo))]
        self.assertEqual(brand.game_art("Half Life: Alyx", listing), logo)
        self.assertIsNone(brand.game_art("Other", listing))
        self.assertIsNone(brand.game_art("", listing))
        self.assertIsNone(brand.game_art("X", lambda: 1 / 0))

    def test_the_picture_sits_across_the_middle_when_whole(self):
        self.assertEqual(brand.picture_box("blur", 1920, 1080), (656, 608))
        self.assertEqual(brand.picture_box("crop", 1920, 1080), (0, 1920))
        self.assertEqual(brand.picture_box("blur", 0, 0), (0, 1920))
        # Taller than 9:16 (a phone recording): the picture fills the height, nothing runs off the frame.
        self.assertEqual(brand.picture_box("blur", 1080, 2340), (0, 1920))

    def test_off_and_unknown_styles_draw_nothing(self):
        self.assertFalse(brand.render(self.root / "a.png", "off"))
        self.assertFalse(brand.render(self.root / "a.png", "gold"))

    @unittest.skipUnless(HAVE_CAIRO, "pycairo is not installed")
    def test_both_styles_draw_a_transparent_frame(self):
        for style in ("hallmark", "edge"):
            for fit in ("blur", "crop"):
                target = self.root / f"{style}-{fit}.png"
                self.assertTrue(brand.render(target, style, fit, (1920, 1080), game="A game", fact="3 kills",
                                             system="Arch Linux", when=0))
                surface = cairo.ImageSurface.create_from_png(str(target))
                self.assertEqual((surface.get_width(), surface.get_height()), (1080, 1920))

    @unittest.skipUnless(HAVE_CAIRO, "pycairo is not installed")
    def test_a_title_is_drawn_even_without_a_mark(self):
        target = self.root / "title.png"
        self.assertTrue(brand.render(target, "off", "blur", (1920, 1080), title="Ace on Mirage"))
        surface = cairo.ImageSurface.create_from_png(str(target))
        data = surface.get_data()
        # Something is drawn, and only under the picture (656 + 608 = 1264 and below).
        rows = {i // (4 * 1080) for i in range(3, len(data), 4) if data[i]}
        self.assertTrue(rows)
        self.assertGreaterEqual(min(rows), 1264)
        self.assertFalse(brand.render(target, "off", "blur", (1920, 1080), title="   "))

    def test_a_title_wraps_to_two_lines_at_most(self):
        if not HAVE_CAIRO:
            self.skipTest("pycairo is not installed")
        surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 10, 10)
        cr = cairo.Context(surface)
        brand._font(cr, brand.TITLE_SIZE)
        lines = brand._title_lines(cr, "word " * 80, 968)
        self.assertEqual(len(lines), brand.TITLE_LINES)
        self.assertTrue(lines[-1].endswith("…"))


if __name__ == "__main__":
    unittest.main()
