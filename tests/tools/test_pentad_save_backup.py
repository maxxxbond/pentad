import importlib.util
import os
import tarfile
import tempfile
import time
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / "tools"
SPEC = importlib.util.spec_from_file_location("pentad_save_backup", TOOLS / "pentad_save_backup.py")
saves = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(saves)


class SaveBackupTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.steam = base / "Steam"
        self.out = base / "backups"
        user = self.steam / "steamapps" / "compatdata" / "620" / "pfx" / "drive_c" / "users" / "steamuser"
        (user / "Documents" / "My Games" / "Portal").mkdir(parents=True)
        (user / "Documents" / "My Games" / "Portal" / "save1.sav").write_bytes(b"save")
        (user / "AppData" / "Local" / "Temp").mkdir(parents=True)
        (user / "AppData" / "Local" / "Temp" / "junk.tmp").write_bytes(b"junk")
        (user / "AppData" / "Local" / "Game" / "ShaderCache").mkdir(parents=True)
        (user / "AppData" / "Local" / "Game" / "ShaderCache" / "x.bin").write_bytes(b"cache")
        os.symlink(user / "Documents", user / "My Documents")
        cloud = self.steam / "userdata" / "123" / "620" / "remote"
        cloud.mkdir(parents=True)
        (cloud / "cloud.sav").write_bytes(b"cloud")
        (self.steam / "steamapps" / "compatdata" / "620" / "version").write_text("9.0-2\n")

    def tearDown(self):
        self.tmp.cleanup()

    def test_backs_up_saves_without_caches(self):
        result = saves.backup("620", "update", roots=[self.steam], root=self.out)
        self.assertTrue(result["ok"], result)
        with tarfile.open(result["path"]) as archive:
            names = sorted(archive.getnames())
        self.assertEqual(names, ["proton-steamuser/Documents/My Games/Portal/save1.sav", "steam-userdata/123/remote/cloud.sav"])
        listed = saves.backups("620", self.out)
        self.assertEqual([item["reason"] for item in listed], ["update"])

    def test_keeps_the_newest_few(self):
        now = time.time()
        for index in range(saves.KEEP + 2):
            self.assertTrue(saves.backup("620", "manual", roots=[self.steam], root=self.out, now=now + index)["ok"])
        self.assertEqual(len(saves.backups("620", self.out)), saves.KEEP)

    def test_nothing_to_keep(self):
        self.assertEqual(saves.backup("999", "update", roots=[self.steam], root=self.out)["reason"], "no-saves")

    def test_changes_since_the_last_start(self):
        seen = Path(self.tmp.name) / "seen.json"
        self.assertEqual(saves.changes("620", "100", "proton-9.0-2", seen), [], "the first start is no change")
        self.assertEqual(saves.changes("620", "100", "proton-9.0-2", seen), [])
        self.assertEqual(saves.changes("620", "101", "proton-9.0-2", seen), ["update"])
        self.assertEqual(saves.changes("620", "101", "proton-10.0-1", seen), ["proton"])
        self.assertEqual(saves.changes("620", "102", "", seen), ["update"], "a native start keeps the Proton it knew")
        self.assertEqual(saves.changes("620", "102", "proton-10.0-1", seen), [])

    def test_build_of(self):
        (self.steam / "steamapps" / "appmanifest_620.acf").write_text('"AppState"\n{\n\t"appid"\t\t"620"\n\t"buildid"\t\t"4242"\n}\n')
        self.assertEqual(saves.build_of("620", roots=[self.steam]), "4242")
        self.assertEqual(saves.build_of("621", roots=[self.steam]), "")


if __name__ == "__main__":
    unittest.main()
