import importlib.util
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_emoji", ROOT / "tools/pentad_emoji.py")
emoji = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = emoji
SPEC.loader.exec_module(emoji)

HAS_FONTTOOLS = importlib.util.find_spec("fontTools") is not None


def png(size: int) -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\x00" + b"\xff\x80\x00\xff" * size for _ in range(size))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def sbix_font(path: Path, version: float = 3.0) -> None:
    """A two-glyph emoji font in Google's 3D layout: sbix pictures over empty outlines."""
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    from fontTools.ttLib import newTable
    from fontTools.ttLib.tables.sbixGlyph import Glyph
    from fontTools.ttLib.tables.sbixStrike import Strike

    order = [".notdef", "u1F525", "u1F600"]
    builder = FontBuilder(2048, isTTF=True)
    builder.setupGlyphOrder(order)
    builder.setupCharacterMap({0x1F525: "u1F525", 0x1F600: "u1F600"})
    empty = TTGlyphPen(None).glyph()
    builder.setupGlyf({name: empty for name in order})
    builder.setupHorizontalMetrics({name: (2550, 0) for name in order})
    builder.setupHorizontalHeader(ascent=1900, descent=-500)
    builder.setupNameTable({"familyName": emoji.FAMILY, "styleName": "Regular"})
    builder.setupOS2()
    builder.setupPost()
    builder.font["head"].fontRevision = version
    sbix = newTable("sbix")
    sbix.version, sbix.flags, sbix.strikes = 1, 1, {}
    for ppem, size in ((109, 128), (41, 48)):
        strike = Strike(ppem=ppem, resolution=72)
        strike.glyphs = {"u1F525": Glyph(glyphName="u1F525", graphicType="png ", imageData=png(size)),
                         # The smiley reuses the fire's picture, as Google does for identical glyphs.
                         "u1F600": Glyph(glyphName="u1F600", graphicType="dupe", referenceGlyphName="u1F525")}
        for glyph in strike.glyphs.values():
            glyph.originOffsetX, glyph.originOffsetY = 0, 0
        sbix.strikes[ppem] = strike
    builder.font["sbix"] = sbix
    builder.save(str(path))


class PickSourceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-emoji-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)

    def fake_font(self, name: str, tags: list[str], size: int = 0) -> Path:
        path = self.temp / name
        records = b"".join(tag.encode() + b"\0" * 12 for tag in tags)
        path.write_bytes(b"\x00\x01\x00\x00" + struct.pack(">H", len(tags)) + b"\0" * 6 + records + b"\0" * size)
        return path

    def test_only_sbix_fonts_are_sources(self):
        flat = self.fake_font("NotoColorEmoji.ttf", ["CBDT", "CBLC", "cmap"])
        self.assertIsNone(emoji.pick_source([flat, self.temp / "missing.ttf"]))
        full = self.fake_font("Noto-3D-128.ttf", ["sbix", "glyf", "cmap"])
        self.assertEqual(emoji.pick_source([flat, full]), full)

    def test_the_full_set_wins_over_partial_variants_then_the_smaller_file(self):
        noflags = self.fake_font("Noto-3D-128-noflags.ttf", ["sbix"])
        large = self.fake_font("Noto-3D-192.ttf", ["sbix"], size=200)
        small = self.fake_font("Noto-3D-128.ttf", ["sbix"], size=100)
        self.assertEqual(emoji.pick_source([noflags, large, small]), small)

    def test_text_files_are_not_fonts(self):
        text = self.temp / "notes.ttf"
        text.write_text("version https://git-lfs.github.com/spec/v1\n", encoding="utf-8")
        self.assertEqual(emoji.table_tags(text), set())


@unittest.skipUnless(HAS_FONTTOOLS, "fontTools is not installed")
class ConvertTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-emoji-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.system = self.temp / "system"
        self.system.mkdir()
        self.source = self.system / "Noto-3D-128.ttf"
        sbix_font(self.source)
        self.flat = self.system / "NotoColorEmoji.ttf"
        self.flat.write_bytes(b"\x00\x01\x00\x00" + struct.pack(">H", 1) + b"\0" * 6 + b"CBDT" + b"\0" * 12)
        self.directory = self.temp / "data/fonts/pentad"
        self.conf = self.temp / "config/fontconfig/conf.d" / emoji.CONF_NAME
        cache = patch.object(emoji, "refresh_cache")
        self.refreshed = cache.start()
        self.addCleanup(cache.stop)

    def run_helper(self, files: list[Path]) -> int:
        return emoji.run(self.directory, self.conf, quiet=True, files=files)

    def test_converts_the_largest_strike_to_cbdt_with_the_same_family(self):
        from fontTools.ttLib import TTFont

        self.assertEqual(self.run_helper([self.flat, self.source]), 0)
        font = TTFont(str(self.directory / emoji.OUTPUT_NAME))
        self.assertLessEqual({"CBDT", "CBLC"}, set(font.keys()))
        self.assertFalse({"sbix", "glyf", "loca"} & set(font.keys()))
        self.assertEqual(font["name"].getDebugName(1), emoji.FAMILY)
        self.assertEqual([strike.bitmapSizeTable.ppemX for strike in font["CBLC"].strikes], [109])
        pictures = font["CBDT"].strikeData[0]
        self.assertEqual(sorted(pictures), ["u1F525", "u1F600"])  # the duplicate resolved to its picture
        metrics = pictures["u1F525"].metrics
        self.assertEqual((metrics.width, metrics.height, metrics.Advance, metrics.BearingX), (128, 128, 136, 4))
        self.assertEqual(metrics.BearingY, 101)  # centred on the line like the flat Noto emoji
        self.assertEqual((self.directory / emoji.OUTPUT_NAME).stat().st_mode & 0o777, 0o644)

    def test_hides_every_other_emoji_file_by_its_path(self):
        self.run_helper([self.flat, self.source])
        conf = self.conf.read_text(encoding="utf-8")
        self.assertIn(f"<glob>{self.source}</glob>", conf)
        self.assertIn(f"<glob>{self.flat}</glob>", conf)
        self.assertNotIn(str(self.directory), conf)

    def test_an_unchanged_source_is_not_converted_again_while_it_is_hidden(self):
        self.run_helper([self.flat, self.source])
        built = (self.directory / emoji.OUTPUT_NAME).stat().st_mtime_ns
        conf = self.conf.read_text(encoding="utf-8")
        self.refreshed.reset_mock()
        # Hidden files no longer show in fc-list; only the copy does.
        self.assertEqual(self.run_helper([self.directory / emoji.OUTPUT_NAME]), 0)
        self.assertEqual((self.directory / emoji.OUTPUT_NAME).stat().st_mtime_ns, built)
        self.assertEqual(self.conf.read_text(encoding="utf-8"), conf)
        self.refreshed.assert_not_called()

    def test_an_updated_source_is_converted_again(self):
        self.run_helper([self.source])
        sbix_font(self.source, version=3.1)
        with patch.object(emoji, "convert", wraps=emoji.convert) as convert:
            self.run_helper([])
        convert.assert_called_once()

    def test_removing_the_3d_font_brings_the_flat_emoji_back(self):
        self.run_helper([self.flat, self.source])
        self.source.unlink()
        self.assertEqual(self.run_helper([]), 0)
        self.assertFalse((self.directory / emoji.OUTPUT_NAME).exists())
        self.assertFalse((self.directory / emoji.STAMP_NAME).exists())
        self.assertFalse(self.conf.exists())

    def test_a_broken_source_leaves_nothing_behind(self):
        self.source.write_bytes(self.source.read_bytes()[:200])
        with patch("sys.stderr"):
            self.assertEqual(self.run_helper([self.source]), 1)
        self.assertEqual(list(self.directory.iterdir()), [])
        self.assertFalse(self.conf.exists())

    def test_without_fonttools_it_says_what_to_install(self):
        with patch.dict(sys.modules, {"fontTools": None}), patch("sys.stderr") as stderr:
            self.assertEqual(self.run_helper([self.source]), 1)
        self.assertIn("python-fonttools", "".join(call.args[0] for call in stderr.write.call_args_list))
        self.assertFalse((self.directory / emoji.OUTPUT_NAME).exists())


if __name__ == "__main__":
    unittest.main()
