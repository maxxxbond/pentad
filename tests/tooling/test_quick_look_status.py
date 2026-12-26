"""Private quick-look protocol: readable is not the same as renderable."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

HELPER = Path(__file__).resolve().parents[2] / "tools" / "pentad_shelf_preview.py"


def preview(path):
    process = subprocess.run(
        [sys.executable, "-I", "-B", str(HELPER)],
        input=json.dumps({"quickLook": path.as_uri()}),
        text=True,
        capture_output=True,
        check=True,
        timeout=6,
    )
    return json.loads(process.stdout)


class QuickLookStatusTest(unittest.TestCase):
    def test_svg_shows_its_source_instead_of_a_picture(self):
        with tempfile.TemporaryDirectory() as path:
            svg = Path(path) / "shape.svg"
            svg.write_text('<svg xmlns="http://www.w3.org/2000/svg"><rect width="8" height="8"/></svg>')
            self.assertEqual(preview(svg), {"available": True, "kind": "text", "text": svg.read_text(), "truncated": False})

    def test_unavailable_file_is_distinct(self):
        with tempfile.TemporaryDirectory() as path:
            self.assertEqual(preview(Path(path) / "missing.svg"), {"available": False})

    def test_bound_is_distinct(self):
        with tempfile.TemporaryDirectory() as path:
            file = Path(path) / "large.jpg"
            with file.open("wb") as stream:
                stream.write(b"\xff\xd8\xff")
                stream.truncate(64_000_000)
            self.assertEqual(preview(file), {"available": True, "kind": "image", "reason": "too-large"})
