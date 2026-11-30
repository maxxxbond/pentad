"""The AUR packages stay in step with the in-tree Arch package and the release workflow."""

import json
import os
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AUR = ROOT / "packaging/aur"


def array(pkgbuild: str, name: str) -> list[str]:
    match = re.search(rf"^{name}=\((.*?)\)$", pkgbuild, re.MULTILINE | re.DOTALL)
    if not match:
        return []
    return re.findall(r"'([^']*)'", match.group(1))


def variable(pkgbuild: str, name: str) -> str:
    match = re.search(rf"^{name}=(.*)$", pkgbuild, re.MULTILINE)
    return match.group(1).strip("'\"") if match else ""


class AurPackagesTest(unittest.TestCase):
    def setUp(self):
        self.arch = (ROOT / "packaging/arch/PKGBUILD").read_text(encoding="utf-8")
        self.packages = {name: (AUR / name / "PKGBUILD").read_text(encoding="utf-8") for name in ("pentad", "pentad-git")}

    def test_dependencies_match_the_arch_package(self):
        for name, pkgbuild in self.packages.items():
            with self.subTest(package=name):
                self.assertEqual(array(pkgbuild, "depends"), array(self.arch, "depends"))
                self.assertEqual(array(pkgbuild, "optdepends"), array(self.arch, "optdepends"))
                self.assertEqual(variable(pkgbuild, "license"), variable(self.arch, "license"))

    def test_release_package_builds_the_tagged_source(self):
        pkgbuild = self.packages["pentad"]
        self.assertEqual(variable(pkgbuild, "pkgname"), "pentad")
        self.assertIn("$url/archive/refs/tags/v$pkgver.tar.gz", pkgbuild)
        self.assertNotIn("git", array(pkgbuild, "makedepends"))
        self.assertNotIn("pkgver()", pkgbuild)
        self.assertEqual(array(pkgbuild, "conflicts"), [])

    def test_git_package_replaces_the_release_package(self):
        pkgbuild = self.packages["pentad-git"]
        self.assertEqual(array(pkgbuild, "provides"), ["pentad"])
        self.assertEqual(array(pkgbuild, "conflicts"), ["pentad"])
        self.assertIn("pkgver()", pkgbuild)

    def test_both_packages_install_a_prebuilt_runtime(self):
        for name, pkgbuild in self.packages.items():
            with self.subTest(package=name):
                self.assertIn("node scripts/build-quickshell.mjs --output build/runtime", pkgbuild)
                self.assertIn('DESTDIR="$pkgdir" PREFIX=/usr packaging/install.sh --runtime build/runtime', pkgbuild)

    def test_publish_script_is_executable(self):
        self.assertTrue(os.access(AUR / "publish.sh", os.X_OK))

    def test_release_please_tags_plain_versions(self):
        config = json.loads((ROOT / "release-please-config.json").read_text(encoding="utf-8"))
        manifest = json.loads((ROOT / ".release-please-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(config["release-type"], "node")
        self.assertFalse(config["include-component-in-tag"])
        self.assertEqual(set(config["packages"]), set(manifest))


if __name__ == "__main__":
    unittest.main()
