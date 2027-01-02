import importlib.util
import tempfile
import shutil
from hashlib import sha256
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
MODULE_PATH = ROOT / "tools/pentad_recolor_wallpaper.py"
SPEC = importlib.util.spec_from_file_location("recolor_wallpaper", MODULE_PATH)
recolor_wallpaper = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(recolor_wallpaper)

class RecolorWallpaperTests(unittest.TestCase):
    def test_lut_has_256_rgb_samples_and_expected_endpoints(self):
        lut = recolor_wallpaper.make_lut()
        self.assertEqual(len(lut), 256 * 3)
        self.assertEqual(tuple(lut[:3]), (17, 19, 17))
        self.assertEqual(tuple(lut[-3:]), (235, 240, 230))
        self.assertEqual(tuple(lut[51 * 3:52 * 3]), (25, 29, 24))
        self.assertLess(lut[51 * 3], lut[53 * 3])

    def test_theme_stops_replace_the_moldavite_map(self):
        stops = recolor_wallpaper.parse_stops("0:#000000, 0.5:#5B8DEF,1:#FFFFFF")
        self.assertEqual(stops, ((0.0, (0, 0, 0)), (0.5, (91, 141, 239)), (1.0, (255, 255, 255))))
        lut = recolor_wallpaper.make_lut(stops)
        self.assertEqual(tuple(lut[:3]), (0, 0, 0))
        self.assertEqual(tuple(lut[-3:]), (255, 255, 255))
        self.assertEqual(tuple(lut[128 * 3:129 * 3]), (92, 141, 239))
        for text in ("0:#000000", "0.2:#000000,1:#FFFFFF", "0:#000000,0.5:#111111,0.4:#222222,1:#FFFFFF",
                     "0:000000,1:#FFFFFF", "0:#GG0000,1:#FFFFFF", "x:#000000,1:#FFFFFF"):
            with self.assertRaises(ValueError, msg=text):
                recolor_wallpaper.parse_stops(text)

    def test_invalid_stops_exit_before_touching_files(self):
        with patch.object(recolor_wallpaper, "recolor") as recolor:
            self.assertEqual(recolor_wallpaper.main(["in.png", "out.png", "--stops", "0:#000000"]), 2)
        recolor.assert_not_called()

    def test_missing_magick_is_reported_before_processing(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            source = Path(temp_dir) / "wallpaper.png"
            source.write_bytes(b"fixture")
            with patch.object(recolor_wallpaper.shutil, "which", return_value=None):
                with self.assertRaisesRegex(RuntimeError, "ImageMagick 'magick' was not found"):
                    recolor_wallpaper.recolor(source, source.with_name("out.png"))

    def test_screen_mode_preserves_alpha_first_frame_and_source_with_or_without_magick(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Test fixture requires Pillow")
        import shutil
        from hashlib import sha256
        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            src = temp / "input.png"
            out = temp / "result.png"
            im = Image.new("RGBA", (3, 1))
            im.putdata([(20, 200, 80, 255), (20, 200, 80, 76), (20, 200, 80, 0)])
            im.save(src)
            digest = sha256(src.read_bytes()).digest()
            stops = recolor_wallpaper.parse_stops("0:#000000,1:#0000FF")
            for binary in dict.fromkeys((None, shutil.which("magick"))):
                with self.subTest(binary=binary), patch.object(recolor_wallpaper.shutil, "which", return_value=binary):
                    recolor_wallpaper.screen_frame(src, out, stops)
                    with Image.open(out) as rendered:
                        rgba = rendered.convert("RGBA")
                        for x, alpha in enumerate([255, 76, 0]):
                            r, g, b, a = rgba.getpixel((x, 0))
                            self.assertEqual(a, alpha)
                            if a:
                                self.assertLessEqual(max(r, g), 1)
                                self.assertAlmostEqual(b, 132, delta=2)
                self.assertEqual(sha256(src.read_bytes()).digest(), digest)
            self.assertEqual(sorted(p.name for p in temp.iterdir()), ["input.png", "result.png"])

        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            gif, out = temp / "moving.gif", temp / "poster.png"
            dark = Image.new("RGB", (4, 4), (0, 0, 0))
            dark.save(gif, save_all=True, append_images=[Image.new("RGB", (4, 4), (255, 255, 255))],
                      loop=0, duration=60)
            for binary in dict.fromkeys((None, shutil.which("magick"))):
                with patch.object(recolor_wallpaper.shutil, "which", return_value=binary):
                    recolor_wallpaper.screen_frame(gif, out, stops)
                with Image.open(out) as rendered:
                    self.assertEqual(rendered.convert("RGB").getpixel((2, 2)), (0, 0, 0))
                self.assertEqual(sorted(p.name for p in temp.iterdir()), ["moving.gif", "poster.png"])

    def test_magick_receives_grayscale_autolevel_clut_pipeline(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            source = temp / "wallpaper.png"
            output = temp / "result.png"
            source.write_bytes(b"fixture")
            with patch.object(recolor_wallpaper.shutil, "which", return_value="/usr/bin/magick"):
                with patch.object(recolor_wallpaper.subprocess, "run") as run:
                    recolor_wallpaper.recolor(source, output)
            command = run.call_args.args[0]
            self.assertEqual(command[:2], ["/usr/bin/magick", str(source)])
            self.assertIn("-colorspace", command)
            self.assertIn("-auto-level", command)
            self.assertIn("-clut", command)
            self.assertEqual(command[-1], str(output))
            clut = Path(command[command.index("-type") + 2])
            self.assertFalse(clut.exists())
            run.assert_called_once_with(command, check=True)

    def test_dot_grid_and_color_validation(self):
        self.assertEqual(recolor_wallpaper.dot_grid(3840, 2160), (30, 128, 72))
        self.assertEqual(recolor_wallpaper.dot_grid(1920, 1080), (15, 128, 72))
        self.assertEqual(recolor_wallpaper.dot_grid(100, 50), (6, 17, 9))
        self.assertEqual(recolor_wallpaper.parse_color("#0d0f0d"), "#0D0F0D")
        for invalid in ("red", "#GG0000", "#1234567"):
            with self.assertRaises(ValueError):
                recolor_wallpaper.parse_color(invalid)
        with patch.object(recolor_wallpaper, "dot_frame") as dots:
            self.assertEqual(recolor_wallpaper.main(["in.png", "out.png", "--dots", "red"]), 2)
            dots.assert_not_called()

    @unittest.skipUnless(shutil.which("magick"), "ImageMagick is required for actual dot pixels")
    def test_real_dot_poster_single_frame_circular_mask_dimensions_and_original(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Fixture requires Pillow")
        with tempfile.TemporaryDirectory() as temp_dir:
            temp = Path(temp_dir)
            source, output, ordinary = temp / "source.gif", temp / "dots.png", temp / "ordinary.png"
            source_image = Image.new("RGB", (115, 77), (255, 255, 255))
            source_image.save(source, save_all=True, append_images=[Image.new("RGB", (115, 77), (0, 0, 0))], duration=100, loop=0)
            digest = sha256(source.read_bytes()).digest()
            stops = "0:#000000,1:#FFFFFF"
            for background in ("#102030", "#E0D0C0"):
                self.assertEqual(recolor_wallpaper.main([str(source), str(output), "--screen", "--stops", stops, "--dots", background]), 0)
                with Image.open(output) as image:
                    rgb = image.convert("RGB")
                    self.assertEqual(rgb.size, (115, 77))
                    self.assertEqual(getattr(image, "n_frames", 1), 1)
                    gap = tuple(int(background[i:i+2],16) for i in (1,3,5))
                    pixels = {pixel for count, pixel in rgb.getcolors(1 << 24)}
                    self.assertIn(gap, pixels)
                    self.assertIn((255, 255, 255), pixels)
                    self.assertGreater(len(pixels), 2, "antialiased circular rim")
            self.assertEqual(recolor_wallpaper.main([str(source), str(ordinary), "--screen", "--stops", stops]), 0)
            with Image.open(ordinary) as original_tint:
                self.assertEqual({pixel for count, pixel in original_tint.convert("RGB").getcolors(1 << 24)}, {(255, 255, 255)})
            self.assertEqual(sha256(source.read_bytes()).digest(), digest)
            self.assertEqual(sorted(p.name for p in temp.iterdir()), ["dots.png", "ordinary.png", "source.gif"])
            self.assertEqual(recolor_wallpaper.main([str(source), str(source), "--screen", "--dots", "#FFFFFF"]), 2)
            self.assertEqual(sha256(source.read_bytes()).digest(), digest)
            alias = temp / "source-alias.gif"
            alias.hardlink_to(source)
            self.assertEqual(recolor_wallpaper.main([str(source), str(alias), "--screen", "--dots", "#FFFFFF"]), 2)
            self.assertEqual(sha256(source.read_bytes()).digest(), digest)

    def test_missing_magick_dots_fails_without_fallback_or_mutation(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            src, dst = Path(temp_dir) / "src.png", Path(temp_dir) / "out.png"
            src.write_bytes(b"unchanged")
            with patch.object(recolor_wallpaper.shutil, "which", return_value=None):
                self.assertEqual(recolor_wallpaper.main([str(src), str(dst), "--screen", "--dots", "#FFFFFF"]), 127)
            self.assertFalse(dst.exists())
            self.assertEqual(src.read_bytes(), b"unchanged")

if __name__ == "__main__":
    unittest.main()
