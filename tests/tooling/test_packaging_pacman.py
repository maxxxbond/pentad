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
INSTALL = "curl -fsSL https://maxxxbond.github.io/pentad/install.sh | sh"
HOOK = "packaging/pacman/hook/pentad-quickshell.hook"
CHECK = "packaging/pacman/hook/quickshell-qt-check"
PKGBUILDS = ("packaging/arch/PKGBUILD", "packaging/aur/pentad/PKGBUILD", "packaging/aur/pentad-git/PKGBUILD")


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

    def test_scripts_are_executable(self):
        for script in ("build-repo.sh", "install.sh", "hook/quickshell-qt-check"):
            self.assertTrue(os.access(PACMAN / script, os.X_OK), script)

    def test_readme_and_index_give_the_one_command_install(self):
        index = (PACMAN / "index.html").read_text(encoding="utf-8")
        for text in (self.readme, index):
            self.assertIn(INSTALL, text)
            self.assertIn("pentad pentad-quickshell", text)

    def test_installer_names_the_published_repository(self):
        installer = (PACMAN / "install.sh").read_text(encoding="utf-8")
        self.assertIn("repository=https://maxxxbond.github.io/pentad\n", installer)
        self.assertIn("packages='pentad pentad-quickshell'", installer)
        # Everything runs inside main(), so a download cut short runs nothing.
        self.assertTrue(installer.rstrip().endswith('main "$@"'))

    @unittest.skipUnless((PACMAN / "pentad.asc").exists() and shutil.which("gpg"), "no published key yet")
    def test_installer_trusts_only_the_published_key(self):
        installer = (PACMAN / "install.sh").read_text(encoding="utf-8")
        self.assertEqual(re.findall(r"^  fingerprint=(\S+)$", installer, re.M), [fingerprint(PACMAN / "pentad.asc")])

    def test_quickshell_package_replaces_arch_quickshell(self):
        pkgbuild = (PACMAN / "quickshell/PKGBUILD").read_text(encoding="utf-8")
        self.assertIn("pkgname=pentad-quickshell\n", pkgbuild)
        self.assertIn('provides=("quickshell=$pkgver")', pkgbuild)
        self.assertIn("conflicts=('quickshell' 'quickshell-git')", pkgbuild)
        version = re.search(r"^pkgver=(.+)$", pkgbuild, re.M).group(1)
        minimum = re.search(r"'quickshell>=([0-9.]+)'", (ROOT / PKGBUILDS[1]).read_text(encoding="utf-8")).group(1)
        self.assertGreaterEqual(tuple(map(int, version.split("."))), tuple(map(int, minimum.split("."))))

    def test_every_package_installs_the_qt_check_hook(self):
        hook = (ROOT / HOOK).read_text(encoding="utf-8")
        self.assertIn("Exec = /usr/lib/pentad/quickshell-qt-check", hook)
        for name in ("qt6-base", "qt6-declarative", "quickshell", "pentad-quickshell"):
            self.assertIn(f"Target = {name}\n", hook)
        for path in PKGBUILDS:
            pkgbuild = (ROOT / path).read_text(encoding="utf-8")
            self.assertIn(f'{HOOK} "$pkgdir/usr/share/libalpm/hooks/pentad-quickshell.hook"', pkgbuild, path)
            self.assertIn(f'{CHECK} "$pkgdir/usr/lib/pentad/quickshell-qt-check"', pkgbuild, path)

    def test_qt_check_explains_a_mismatch_and_never_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            bin_dir = Path(directory)
            (bin_dir / "qs").write_text('#!/bin/sh\necho "COMPATIBILITY WARNING: Quickshell was built against Qt 6.12.0 '
                                        'but the system has updated to Qt 6.12.1 without rebuilding the package."\nexit 1\n')
            (bin_dir / "pacman").write_text("#!/bin/sh\necho quickshell-git\n")
            for tool in ("qs", "pacman"):
                (bin_dir / tool).chmod(0o755)
            done = subprocess.run(["sh", str(ROOT / CHECK)], capture_output=True, text=True,
                                  env={**os.environ, "PATH": f"{bin_dir}:{os.environ['PATH']}"})
        self.assertEqual(done.returncode, 0)
        self.assertIn("built against Qt 6.12.0", done.stdout)
        self.assertIn("paru -S --rebuild quickshell-git", done.stdout)

    def test_quickshell_is_renewed_after_qt_updates(self):
        refresh = (ROOT / ".github/workflows/pacman-repository.yml").read_text(encoding="utf-8")
        self.assertIn("schedule:", refresh)
        self.assertIn("build-repo.sh --refresh site", refresh)
        self.assertIn("group: pacman-repository", refresh)
        self.assertIn("group: pacman-repository", self.release)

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

    def test_a_relative_site_is_resolved_before_the_build_changes_directory(self):
        # The workflows pass "site"; the packages are copied there from inside the build's temporary directory.
        script = (PACMAN / "build-repo.sh").read_text(encoding="utf-8")
        resolve = script.index('site=$(realpath -m -- "$site")')
        self.assertLess(resolve, script.index('cd "$packages"'))
        packaging = (ROOT / ".github/workflows/packaging.yml").read_text(encoding="utf-8")
        self.assertRegex(packaging, r'build-repo\.sh" "\$version" \S+ site\n')

    def test_no_pkgbuild_can_read_the_signing_key(self):
        # makepkg runs code from the package sources, so the key must be neither in its environment nor in a keyring.
        script = (PACMAN / "build-repo.sh").read_text(encoding="utf-8")
        self.assertNotIn("su builder", script)
        self.assertIn("runuser -u builder -- env -i ", script)
        self.assertLess(script.index("unset PACMAN_GPG_PRIVATE_KEY"), script.index("build_package() {"))
        self.assertGreater(script.index('install -d -m 700 "$GNUPGHOME"'), script.rindex("build_package "))
        for name in ("release.yml", "pacman-repository.yml"):
            workflow = (ROOT / ".github/workflows" / name).read_text(encoding="utf-8")
            # Only a step's env (ten spaces deep) may carry the secret, never the whole job's.
            for line in workflow.splitlines():
                if "secrets.PACMAN_GPG_PRIVATE_KEY" in line:
                    self.assertTrue(line.startswith(" " * 10 + "PACMAN_GPG_PRIVATE_KEY:"), f"{name}: {line}")

    @unittest.skipUnless((PACMAN / "pentad.asc").exists() and shutil.which("gpg"), "no published key yet")
    def test_readme_trusts_the_published_key(self):
        trusted = re.findall(r"pacman-key --lsign-key (\S+)", self.readme)
        self.assertEqual(trusted, [fingerprint(PACMAN / "pentad.asc")])


if __name__ == "__main__":
    unittest.main()
