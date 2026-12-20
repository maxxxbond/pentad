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

    def test_the_layout_follows_the_older_choice_until_it_is_saved(self):
        self.assertEqual(brand.marks_of({}), brand.template("stamp"))
        self.assertEqual(brand.marks_of({"replayBrand": "edge"}), brand.template("edge"))
        self.assertEqual(brand.marks_of({"replayBrand": "off"}), brand.template("none"))
        own = brand.template("none", "  @max  bond ")
        self.assertEqual(own["text"], "@max bond")
        self.assertEqual(brand.marks_of({"replayBrand": "edge", "videoMarks": own}), own)
        broken = brand.template("stamp")
        broken["crop"][0]["x"] = 2
        self.assertFalse(brand.valid_marks(broken))
        self.assertEqual(brand.marks_of({"videoMarks": broken, "replayBrand": "off"}), brand.template("none"))
        (self.root / "pentad").mkdir()
        (self.root / "pentad/interface.json").write_text(json.dumps({"videoMarks": own}))
        self.assertEqual(brand.load_marks(self.root / "pentad"), own)
        self.assertEqual(brand.load_marks(self.root / "nowhere"), brand.template("stamp"))

    @unittest.skipUnless(HAVE_CAIRO, "pycairo is not installed")
    def test_marks_go_where_the_layout_puts_them(self):
        marks = brand.template("stamp", "@player")
        for item in marks["whole"]:
            item["on"] = item["id"] in ("logo", "stamp", "moment", "caption", "text")
        boxes = brand.render_marks(self.root / "a.png", marks, "blur", (1920, 1080), game="A game", fact="Ace",
                                   system="Arch Linux", title="Clutch")
        by = {box["id"]: box for box in boxes}
        self.assertEqual(set(by), {"logo", "stamp", "moment", "caption", "text"})
        # The logo and the stamp stand on one line above the picture (top 656), centred on each other.
        self.assertLessEqual(by["stamp"]["y"] + by["stamp"]["height"], 656 - brand.GAP + 0.5)
        middle = lambda box: box["y"] + box["height"] / 2
        self.assertAlmostEqual(middle(by["logo"]), middle(by["stamp"]), delta=1)
        self.assertAlmostEqual(by["stamp"]["x"] + by["stamp"]["width"], 1080 - brand.MARGIN, delta=1)
        # The moment and the caption stack under the picture in that order.
        self.assertGreaterEqual(by["moment"]["y"], 656 + 608 + brand.GAP - 0.5)
        self.assertGreater(by["caption"]["y"], by["moment"]["y"] + by["moment"]["height"])
        self.assertEqual(by["text"]["y"], brand.SAFE_TOP)
        # A larger size draws larger, and a mark with nothing to show is left out.
        for item in marks["whole"]:
            if item["id"] == "text":
                item["size"] = "l"
        bigger = {box["id"]: box for box in brand.render_marks(self.root / "b.png", marks, "blur", (1920, 1080),
                                                                system="Arch Linux", title="")}
        self.assertGreater(bigger["text"]["width"], by["text"]["width"])
        self.assertNotIn("caption", bigger)
        self.assertNotIn("logo", bigger)
        for item in marks["whole"]:
            item["on"] = False
        self.assertIsNone(brand.render_marks(self.root / "c.png", marks, "blur"))
        self.assertFalse((self.root / "c.png").exists())

    @unittest.skipUnless(HAVE_CAIRO, "pycairo is not installed")
    def test_the_preview_shows_samples_and_tells_where_marks_went(self):
        out = self.root / "preview.png"
        result = brand.preview({"marks": brand.template("stamp"), "fit": "blur", "width": 1920, "height": 1080,
                                "out": str(out), "samples": {"game": "Game", "moment": "3 kills", "caption": "Caption"}})
        self.assertTrue(result["ok"])
        self.assertEqual(result["picture"], {"top": 656, "height": 608})
        self.assertEqual({box["id"] for box in result["boxes"]}, {"logo", "stamp", "moment", "caption"})
        self.assertTrue(out.exists())
        self.assertFalse(brand.preview({"marks": {}, "out": str(out)})["ok"])
        self.assertFalse(brand.preview({"marks": brand.template("stamp"), "out": str(self.root / "x.txt")})["ok"])


if __name__ == "__main__":
    unittest.main()
