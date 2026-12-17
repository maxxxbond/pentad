import importlib.util
import json
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
SPEC = importlib.util.spec_from_file_location("pentad_lan_share", TOOLS / "pentad_lan_share.py")
share = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(share)


class ByteRangeTest(unittest.TestCase):
    def test_ranges(self):
        self.assertIsNone(share.byte_range(None, 100))
        self.assertIsNone(share.byte_range("items=1-2", 100))
        self.assertEqual(share.byte_range("bytes=10-19", 100), (10, 19))
        self.assertEqual(share.byte_range("bytes=90-", 100), (90, 99))
        self.assertEqual(share.byte_range("bytes=-10", 100), (90, 99))
        self.assertEqual(share.byte_range("bytes=50-500", 100), (50, 99))
        with self.assertRaises(ValueError):
            share.byte_range("bytes=100-", 100)


class ServeTest(unittest.TestCase):
    def test_serves_only_the_secret_link(self):
        if not share.own_address():
            self.skipTest("no network address here")
        with tempfile.TemporaryDirectory() as folder:
            clip = Path(folder) / "clip one.mp4"
            clip.write_bytes(b"0123456789" * 50)
            process = subprocess.Popen([sys.executable, str(TOOLS / "pentad_lan_share.py"), "serve", str(clip), "--minutes", "1"],
                                       stdout=subprocess.PIPE, text=True)
            try:
                reply = json.loads(process.stdout.readline())
                self.assertTrue(reply["ok"])
                self.assertGreater(reply["until"], time.time() * 1000)
                opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
                with opener.open(reply["url"], timeout=5) as answer:
                    self.assertEqual(answer.read(), clip.read_bytes())
                    self.assertEqual(answer.headers["Content-Type"], "video/mp4")
                ranged = urllib.request.Request(reply["url"], headers={"Range": "bytes=5-9"})
                with opener.open(ranged, timeout=5) as answer:
                    self.assertEqual(answer.status, 206)
                    self.assertEqual(answer.read(), b"56789")
                wrong = reply["url"].rsplit("/", 2)[0] + "/guess/clip%20one.mp4"
                with self.assertRaises(urllib.error.HTTPError):
                    opener.open(wrong, timeout=5)
            finally:
                process.kill()
                process.wait()

    def test_missing_file(self):
        done = subprocess.run([sys.executable, str(TOOLS / "pentad_lan_share.py"), "serve", "relative.mp4"],
                              capture_output=True, text=True, check=False)
        self.assertEqual(json.loads(done.stdout)["reason"], "missing")
        self.assertEqual(done.returncode, 2)


if __name__ == "__main__":
    unittest.main()
