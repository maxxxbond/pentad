import importlib.util
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("pentad_launch_advice", TOOLS / "pentad_launch_advice.py")
launch = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(launch)


class LaunchAdviceTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.steam = Path(self.tmp.name) / "Steam"
        (self.steam / "config").mkdir(parents=True)
        (self.steam / "config" / "config.vdf").write_text('''"InstallConfigStore"
{
  "Software" { "Valve" { "Steam" {
    "CompatToolMapping"
    {
      "0" { "name" "proton_experimental" "config" "" "priority" "75" }
      "620" { "name" "GE-Proton9-20" "config" "" "priority" "250" }
    }
  } } }
}
''')
        config = self.steam / "userdata" / "123" / "config"
        config.mkdir(parents=True)
        (config / "localconfig.vdf").write_text('''"UserLocalConfigStore"
{
  "Software" { "Valve" { "Steam" { "apps" {
    "620" { "LaunchOptions" "/usr/bin/pentad play -- %command% -novid" }
    "730" { "LaunchOptions" "/usr/bin/pentad play -- %command%" }
  } } } }
}
''')
        self.cache = Path(self.tmp.name) / "cache"

    def tearDown(self):
        self.tmp.cleanup()

    def test_tools_and_options(self):
        self.assertEqual(launch.tools("620", [self.steam]), ("GE-Proton9-20", "proton_experimental"))
        self.assertEqual(launch.tools("730", [self.steam]), ("", "proton_experimental"))
        self.assertEqual(launch.launch_options("620", [self.steam]), "%command% -novid")
        self.assertEqual(launch.launch_options("730", [self.steam]), "")

    def test_rating_is_cached_for_a_week(self):
        calls = []
        def fetch(url):
            calls.append(url)
            return {"tier": "gold", "trendingTier": "platinum", "total": 321, "score": 0.8}
        now = time.time()
        self.assertEqual(launch.rating("620", fetch=fetch, folder=self.cache, now=now), {"tier": "gold", "trending": "platinum", "total": 321})
        self.assertEqual(launch.rating("620", fetch=fetch, folder=self.cache, now=now + 60)["tier"], "gold")
        self.assertEqual(len(calls), 1)
        self.assertIn("/620.json", calls[0])
        def broken(url):
            raise OSError("offline")
        self.assertEqual(launch.rating("620", fetch=broken, folder=self.cache, now=now + 30 * 86400)["tier"], "gold", "an old answer beats none")
        self.assertIsNone(launch.rating("999", offline=True, folder=self.cache))
        self.assertEqual(launch.rating("998", fetch=lambda url: {}, folder=self.cache)["tier"], "pending")


if __name__ == "__main__":
    unittest.main()
