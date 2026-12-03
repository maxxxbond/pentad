"""The pacman repository [pentad]: the build script, the release workflow and the README agree."""

import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACMAN = ROOT / "packaging/pacman"
SERVER = "Server = https://maxxxbond.github.io/pentad/$arch"
KEY_URL = "https://maxxxbond.github.io/pentad/pentad.asc"


def fingerprint(key: Path) -> str:
    with tempfile.TemporaryDirectory() as home:
        done = subprocess.run(
            ["gpg", "--batch", "--with-colons", "--show-keys", str(key)],
            capture_output=True, text=True, check=True, env={**os.environ, "GNUPGHOME": home},
        )
    return next(line.split(":")[9] for line in done.stdout.splitlines() if line.startswith("fpr:"))


class PacmanRepositoryTest(unittest.TestCase):
    def setUp(self):
        self.readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.release = (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")

    def test_build_script_is_executable(self):
        self.assertTrue(os.access(PACMAN / "build-repo.sh", os.X_OK))

    def test_readme_and_index_name_the_same_repository(self):
        index = (PACMAN / "index.html").read_text(encoding="utf-8")
        for text in (self.readme, index):
            self.assertIn("[pentad]\n" + SERVER, text)
            self.assertIn(KEY_URL, text)

    def test_release_builds_from_the_tagged_pkgbuild_and_deploys_pages(self):
        self.assertIn("packaging/pacman/build-repo.sh", self.release)
        self.assertIn("release/packaging/aur/pentad/PKGBUILD", self.release)
        self.assertIn("secrets.PACMAN_GPG_PRIVATE_KEY", self.release)
        self.assertIn("actions/deploy-pages", self.release)

    @unittest.skipUnless((PACMAN / "pentad.asc").exists() and shutil.which("gpg"), "no published key yet")
    def test_readme_trusts_the_published_key(self):
        trusted = re.findall(r"pacman-key --lsign-key (\S+)", self.readme)
        self.assertEqual(trusted, [fingerprint(PACMAN / "pentad.asc")])


if __name__ == "__main__":
    unittest.main()
