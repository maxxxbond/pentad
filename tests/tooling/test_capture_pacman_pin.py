"""Exercise the disabled/pinned Capture flow; fixture packaging only, no keys/deployment."""

import hashlib
import os
import shutil
import sys
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACMAN = ROOT / "packaging/pacman"
VERSION = "0.1.0rc1"
REL = "1"
ARCH = "any"
COMMIT = "a" * 40  # synthetic fixture, not an actual activation pin
FINGERPRINT = "B" * 40  # fake gpg fixture; no secret key ever generated/read
FILE = f"pentad-capture-{VERSION}-{REL}-{ARCH}.pkg.tar.zst"
URL = f"https://github.com/maxxxbond/pentad-capture/releases/download/v{VERSION}/{FILE}"


def archive(path, content):
    with tempfile.TemporaryDirectory() as directory:
        info = Path(directory) / ".PKGINFO"
        info.write_text(content)
        subprocess.run(["tar", "--zstd", "-cf", str(path), "-C", directory, ".PKGINFO"], check=True)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def make_db(path, records):
    with tempfile.TemporaryDirectory() as directory:
        folders = []
        for pkg, filename, digest in records:
            folder = Path(directory) / pkg
            folder.mkdir()
            (folder / "desc").write_text(f"%FILENAME%\n{filename}\n\n%SHA256SUM%\n{digest}\n")
            folders.append(pkg)
        subprocess.run(["tar", "-czf", str(path), "-C", directory, *folders], check=True)


@unittest.skipUnless(shutil.which("tar") and shutil.which("zstd"), "real zstd Arch archive tools required")
class CapturePinTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.fixture = self.root / "asset.pkg.tar.zst"
        self.digest = archive(self.fixture, f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = {ARCH}\n")
        self.pin = self.root / "capture.pin"
        self.pin.write_text(f"enabled {VERSION} {REL} {ARCH} {self.digest} {COMMIT}\n")
        self.packages = self.root / "packages"
        self.packages.mkdir()
        self.log = self.root / "log"

    def helper(self, *, code="capture_stage", cached=False, refresh=True, expect=0, unsigned=False, expected_url=URL, variant="qt"):
        script = r'''
set -euo pipefail
fail() { echo "$*" >&2; exit 1; }
source "$1"
work=$2 packages=$2/packages published=https://published.invalid arch=x86_64 repo=pentad
refresh=$3 built=
published_key_matches() { [ "$TEST_CACHE" = "yes" ]; }
fetch() {
  printf 'cache %s %s %s\n' "$@" >> "$work/log"
  [ "$3" = verify ] || exit 91
  cp "$work/asset.pkg.tar.zst" "$packages/$2"
  printf 'fixture signature' > "$packages/$2.sig"
}
curl() {
  # The disabled branch may inspect the existing published repo only to guard
  # against removal. It must not contact the Capture release host.
  if [[ "$*" == *https://published.invalid/x86_64/pentad.db* ]]; then
    printf 'db lookup\n' >> "$work/log"
    return 22
  fi
  local url= out= arg
  while (( $# )); do
    arg=$1; shift
    if [[ "$arg" == https://* ]]; then url=$arg
    elif [ "$arg" = -o ]; then out=$1; shift; fi
  done
  printf 'download %s\n' "$url" >> "$work/log"
  [ "$url" = "$TEST_URL" ] && [ -n "$out" ] || exit 92
  cp "$work/asset.pkg.tar.zst" "$out"
}
capture_read_pin "$work/capture.pin" "$arch" "$4"
''' + code + '\nprintf "built=%s\\nfile=%s\\n" "$built" "$capture_file"\n'
        env = os.environ.copy()
        env.pop("PACMAN_GPG_PRIVATE_KEY", None)
        env["PACMAN_UNSIGNED"] = "1" if unsigned else "0"
        env["TEST_CACHE"] = "yes" if cached else "no"
        env["TEST_URL"] = expected_url
        result = subprocess.run(["bash", "-c", script, "fixture", str(PACMAN / "capture-pin.sh"), str(self.root), "1" if refresh else "", variant],
                                capture_output=True, text=True, env=env)
        self.assertEqual(result.returncode, expect, result.stdout + result.stderr)
        return result

    def test_shipped_pin_is_disabled(self):
        self.assertEqual((PACMAN / "capture.pin").read_text(), "disabled\n")
        self.pin.write_text("disabled\n")
        result = self.helper()
        self.assertIn("built=\nfile=\n", result.stdout)
        self.assertEqual(list(self.packages.iterdir()), [])
        self.assertEqual(self.log.read_text(), "db lookup\n")

    def test_pin_is_data_not_shell_and_invalid_fields_reject_before_fetch(self):
        marker = self.root / "ran-marker"
        for line in ("", "disabled\nextra", f"enabled $(touch {marker}) 1 any {self.digest} {COMMIT}",
                     f"enabled latest 1 any {self.digest} {COMMIT}", f"enabled {VERSION} 1 armv7h {self.digest} {COMMIT}",
                     f"enabled {VERSION} 1 any SKIP {COMMIT}", f"enabled {VERSION} 1 any {self.digest} unknown",
                     f"enabled {VERSION} 1 any {self.digest} {COMMIT} && true"):
            with self.subTest(line=line):
                self.pin.write_text(line + "\n")
                self.helper(expect=1)
                self.assertFalse(marker.exists())
                self.assertFalse(self.log.exists())

    def test_new_pin_downloads_exact_asset_for_refresh_without_shell_change(self):
        result = self.helper()
        self.assertIn("built=1", result.stdout)
        self.assertEqual(self.log.read_text(), f"download {URL}\n")
        self.assertEqual((self.packages / FILE).read_bytes(), self.fixture.read_bytes())
        self.assertFalse((self.packages / (FILE + ".sig")).exists())  # signer follows this step

    def test_native_arch_package_pin(self):
        digest = archive(self.fixture, f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = x86_64\n")
        self.pin.write_text(f"enabled {VERSION} {REL} x86_64 {digest} {COMMIT}\n")
        name = f"pentad-capture-{VERSION}-{REL}-x86_64.pkg.tar.zst"
        self.helper(expected_url=f"https://github.com/maxxxbond/pentad-capture/releases/download/v{VERSION}/{name}")
        self.assertTrue((self.packages / name).is_file())

    def test_existing_signature_and_exact_digest_with_current_db_are_reused(self):
        make_db(self.root / "published.db", [(f"pentad-capture-{VERSION}-{REL}", FILE, self.digest)])
        result = self.helper(cached=True)
        self.assertIn("built=\n", result.stdout)
        self.assertIn(f"cache https://published.invalid/x86_64 {FILE} verify", self.log.read_text())
        self.assertNotIn("download", self.log.read_text())
        self.assertTrue((self.packages / (FILE + ".sig")).exists())

    def test_stale_database_forces_refresh_even_using_signed_package(self):
        make_db(self.root / "published.db", [(f"pentad-capture-{VERSION}-{REL}", FILE, "0" * 64)])
        result = self.helper(cached=True)
        self.assertIn("built=1", result.stdout)

    def test_digest_mismatch_of_release_asset_or_cache_aborts(self):
        self.pin.write_text(f"enabled {VERSION} {REL} any {'0' * 64} {COMMIT}\n")
        for cached in (False, True):
            with self.subTest(cached=cached):
                result = self.helper(cached=cached, expect=1)
                self.assertIn("SHA256 mismatch", result.stderr)
                if not cached:
                    self.assertFalse((self.packages / FILE).exists())

    def test_valid_hash_is_not_enough_metadata_must_match(self):
        for fields in (f"pkgname = malicious\npkgver = {VERSION}-{REL}\narch = any\n",
                       f"pkgname = pentad-capture\npkgname = malicious\npkgver = {VERSION}-{REL}\narch = any\n",
                       f"pkgname = pentad-capture\npkgver = 0.1.0-1\narch = any\n",
                       f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = x86_64\n",
                       f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = any\na[$(touch forbidden)] = 1\n",
                       f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = any\npkgname pkgbase = hidden override\n",
                       f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = any\npkgdesc = bad\x00null\n"):
            digest = archive(self.fixture, fields)
            self.pin.write_text(f"enabled {VERSION} {REL} any {digest} {COMMIT}\n")
            result = self.helper(expect=1)
            self.assertIn("metadata does not match", result.stderr)
            self.assertFalse((self.packages / FILE).exists())

    def test_disabled_pin_cannot_drop_previously_published_capture(self):
        self.pin.write_text("disabled\n")
        make_db(self.root / "published.db", [(f"pentad-capture-{VERSION}-{REL}", FILE, self.digest)])
        result = self.helper(expect=1)
        self.assertIn("already published", result.stderr)
        self.assertFalse(self.log.exists())

    def test_unsigned_ci_downloads_pinned_asset_not_cached_signed_package(self):
        self.helper(cached=True, unsigned=True, refresh=False)
        self.assertEqual(self.log.read_text(), f"download {URL}\n")

    def test_iced_shipped_pin_is_exact_and_disabled_fixture_does_not_fetch(self):
        self.assertEqual((PACMAN / "capture-iced.pin").read_text(),
                         "enabled 0.1.0alpha1 1 x86_64 58cd8626f137bc787450e48e1867befd6e0d24a8cab5cd59cf67df3e11737832 cd81654f2913078cfd8ca7fa932484b1de0887f3\n")
        self.pin.write_text("disabled\n")
        result = self.helper(variant="iced")
        self.assertIn("built=\nfile=\n", result.stdout)
        self.assertEqual(self.log.read_text(), "db lookup\n")

    def test_iced_exact_prerelease_url_and_nonconflicting_package(self):
        version = "0.1.0alpha1"
        name = f"pentad-capture-iced-{version}-1-x86_64.pkg.tar.zst"
        digest = archive(self.fixture, f"pkgname = pentad-capture-iced\npkgver = {version}-1\narch = x86_64\n")
        self.pin.write_text(f"enabled {version} 1 x86_64 {digest} {COMMIT}\n")
        url = f"https://github.com/maxxxbond/pentad-capture/releases/download/iced-v0.1.0-alpha.1/{name}"
        self.helper(variant="iced", expected_url=url)
        self.assertEqual((self.packages / name).read_bytes(), self.fixture.read_bytes())
        self.assertEqual(self.log.read_text(), f"download {url}\n")

    def test_iced_rejects_wrong_version_arch_and_conflicting_metadata(self):
        version = "0.1.0alpha1"
        url = f"https://github.com/maxxxbond/pentad-capture/releases/download/iced-v0.1.0-alpha.1/pentad-capture-iced-{version}-1-x86_64.pkg.tar.zst"
        for bad_version, arch in (("0.1.0rc1", "any"), ("0.1.0-alpha.1", "x86_64"), ("latest", "x86_64")):
            self.pin.write_text(f"enabled {bad_version} 1 {arch} {self.digest} {COMMIT}\n")
            self.helper(variant="iced", expect=1)
        for extra in ("conflict = pentad-capture", "replaces = pentad-capture", "provides = pentad-capture"):
            digest = archive(self.fixture, f"pkgname = pentad-capture-iced\npkgver = {version}-1\narch = x86_64\n{extra}\n")
            self.pin.write_text(f"enabled {version} 1 x86_64 {digest} {COMMIT}\n")
            result = self.helper(variant="iced", expected_url=url, expect=1)
            self.assertIn("metadata does not match", result.stderr)

    def test_disabled_variants_cannot_remove_each_other_or_mistake_names(self):
        self.pin.write_text("disabled\n")
        make_db(self.root / "published.db", [("pentad-capture-iced-0.1.0alpha1-1", "iced.pkg", self.digest)])
        self.helper(variant="qt")
        self.helper(variant="iced", expect=1)
        make_db(self.root / "published.db", [(f"pentad-capture-{VERSION}-{REL}", FILE, self.digest)])
        self.helper(variant="iced")
        self.helper(variant="qt", expect=1)

    def test_build_and_workflows_stage_before_signing_or_noop(self):
        build = (PACMAN / "build-repo.sh").read_text()
        self.assertLess(build.index("unset PACMAN_GPG_PRIVATE_KEY"), build.index('source "$here/capture-pin.sh"'))
        self.assertLess(build.index("capture_stage\n"), build.index('if [ -n "$refresh" ] && [ -z "$built" ]; then'))
        self.assertLess(build.index("capture_stage\n"), build.index('rm -rf "$site"'))
        self.assertLess(build.index("capture_stage\n"), build.index('export GNUPGHOME=$work/gnupg'))
        self.assertIn('if [ -n "$capture_qt_file" ]; then', build)
        self.assertIn('if [ -n "$capture_iced_file" ]; then', build)
        self.assertIn("sudo pacman -Syu pentad/pentad-capture-iced", build)
        self.assertIn("sudo pacman -Syu pentad-capture", build)
        self.assertNotIn("pentad-capture", (PACMAN / "install.sh").read_text())
        release = (ROOT / ".github/workflows/release.yml").read_text()
        self.assertIn('build-repo.sh "${{ needs.version.outputs.version }}"', release)
        self.assertIn("site/x86_64/pentad-${{ needs.version.outputs.version }}-*.pkg.tar.zst*", release)
        self.assertNotIn("path: site/x86_64/*.pkg.tar.zst*", release)
        refresh = (ROOT / ".github/workflows/pacman-repository.yml").read_text()
        self.assertIn("build-repo.sh --refresh site", refresh)

@unittest.skipUnless(shutil.which("tar") and shutil.which("zstd"), "real zstd Arch archive tools required")
class CaptureBuildEntryTest(unittest.TestCase):
    """Run the real build-repo.sh control flow with local I/O stand-ins only.

    No actual pacman, root, signing secret, network or deployment is used.
    Existing Packaging CI owns the real Arch package/signature build.
    """

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.pacman = self.root / "pacman"
        shutil.copytree(PACMAN, self.pacman)
        self.site = self.root / "site"
        self.site.mkdir()
        (self.site / "sentinel").write_text("previous repository")
        self.log = self.root / "calls.jsonl"
        self.portal = self.root / "fixture"
        self.published = self.portal / "published"
        self.shell = self.portal / "shell"
        self.capture = self.portal / "capture"
        for path in (self.published, self.shell, self.capture): path.mkdir(parents=True)
        self.release_version = "0.5.0"
        self.pentad_file = f"pentad-{self.release_version}-1-x86_64.pkg.tar.zst"
        qs = (PACMAN / "quickshell/PKGBUILD").read_text()
        qs_version = next(line.split("=", 1)[1] for line in qs.splitlines() if line.startswith("pkgver="))
        self.qs_file = f"pentad-quickshell-{qs_version}-61201-x86_64.pkg.tar.zst"
        tools = dict(line.split("=", 1) for line in (PACMAN / "tools/PKGBUILD").read_text().splitlines()
                     if line.startswith(("pkgver=", "pkgrel=")))
        self.tools_file = f"pentad-tools-{tools['pkgver']}-{tools['pkgrel']}-any.pkg.tar.zst"
        self.capture_file = f"pentad-capture-{VERSION}-{REL}-x86_64.pkg.tar.zst"
        self.capture_digest = archive(self.capture / self.capture_file, f"pkgname = pentad-capture\npkgver = {VERSION}-{REL}\narch = x86_64\n")
        (self.pacman / "capture.pin").write_text(f"enabled {VERSION} {REL} x86_64 {self.capture_digest} {COMMIT}\n")
        (self.pacman / "capture-iced.pin").write_text("disabled\n")
        for directory, name in ((self.shell, self.pentad_file), (self.published, self.qs_file), (self.published, self.tools_file)):
            (directory / name).write_bytes(b"mock package bytes")
            (directory / (name + ".sig")).write_bytes(b"fixture signature")
        (self.published / "pentad.asc").write_bytes(b"fixture public key")
        self.pkgbuild = self.root / "PKGBUILD"
        self.pkgbuild.write_text("pkgname=pentad\npkgver=0.0.0\npkgrel=1\n")
        self.make_published_db()
        self.commands = self.root / "bin"
        self.commands.mkdir()
        self.write_commands()

    def make_published_db(self, with_capture=False, with_debug=False, wrong_debug_hash=False):
        records = [(f"pentad-{self.release_version}-1", self.pentad_file, "1" * 64)]
        if with_capture:
            records.append((f"pentad-capture-{VERSION}-{REL}", self.capture_file, self.capture_digest))
        if with_debug:
            debug_file = f"pentad-debug-{self.release_version}-1-x86_64.pkg.tar.zst"
            (self.published / debug_file).write_bytes(b"mock matching debug split")
            (self.published / (debug_file + ".sig")).write_bytes(b"fixture signature")
            digest = "0" * 64 if wrong_debug_hash else hashlib.sha256((self.published / debug_file).read_bytes()).hexdigest()
            records.append((f"pentad-debug-{self.release_version}-1", debug_file, digest))
        make_db(self.published / "pentad.db", records)

    def write_commands(self):
        # Single dispatcher symlinked under the handful of platform command names
        # build-repo.sh uses. Every write is within the fixture's temporary root.
        dispatcher = self.commands / "dispatcher"
        dispatcher.write_text("#!" + sys.executable + "\n" + r'''
import hashlib,json,os,re,shlex,shutil,sys,tarfile,io
from pathlib import Path
cmd=Path(sys.argv[0]).name
args=sys.argv[1:]
root=Path(os.environ['FIXTURE_ROOT'])
with (root/'calls.jsonl').open('a') as log:
    # Never record the fake key input value; it is not a real signing key.
    log.write(json.dumps([cmd,*args])+'\n')
if cmd=='id':
    if args==['-u']: print('0')
    sys.exit(0)
if cmd in ('chown','gpgconf','useradd'): sys.exit(0)
if cmd=='pacman':
    if args==['-Si','qt6-base']: print('Version : 6.12.1-1')
    sys.exit(0)
if cmd=='sed':
    if args[-1]=='/etc/makepkg.conf': print('x86_64');sys.exit(0)
    os.execv('/usr/bin/sed',['sed',*args])
if cmd=='runuser':
    shell=shlex.split(args[-1]); assert shell[0]=='cd', shell
    build=Path(shell[1]); assert root in build.parents
    text=(build/'PKGBUILD').read_text()
    field=lambda name:re.search(r'^'+name+r'=(.+)$',text,re.M).group(1)
    name=field('pkgname'); version=field('pkgver'); rel=field('pkgrel')
    arch='any' if re.search(r"^arch=\('any'\)$",text,re.M) else 'x86_64'
    (build/f'{name}-{version}-{rel}-{arch}.pkg.tar.zst').write_bytes(b'mock built package')
    sys.exit(0)
if cmd=='curl':
    url=next(value for value in args if value.startswith('https://'))
    out=Path(args[args.index('-o')+1]); assert root in out.parents
    if url.startswith('https://fixture.invalid/repo/'):
        src=root/'fixture/published'/url.rsplit('/',1)[1]
    elif url.startswith('https://shell.invalid/releases/download/v0.5.0/'):
        src=root/'fixture/shell'/url.rsplit('/',1)[1]
    elif url.startswith(('https://github.com/maxxxbond/pentad-capture/releases/download/v0.1.0rc1/', 'https://github.com/maxxxbond/pentad-capture/releases/download/iced-v0.1.0-alpha.1/')):
        src=root/'fixture/capture'/url.rsplit('/',1)[1]
    else: raise AssertionError('unexpected URL '+url)
    if not src.is_file(): sys.exit(22)
    shutil.copyfile(src,out); sys.exit(0)
if cmd=='gpg':
    fp='B'*40
    if '--list-secret-keys' in args: print('sec:\nfpr:::::::::'+fp+':')
    elif '--show-keys' in args: print('pub:\nfpr:::::::::'+fp+':')
    elif '--import' in args:
        # imports can receive stdin or a public-key fixture path
        if len(args)==3: sys.stdin.read()
    elif '--verify' in args:
        assert Path(args[-2]).read_bytes()==b'fixture signature', args
    elif '--detach-sign' in args:
        target=Path(args[-1]); assert target.resolve().is_file() and root in target.resolve().parents
        Path(str(target)+'.sig').write_bytes(b'fixture signature')
    else: raise AssertionError(args)
    sys.exit(0)
if cmd=='repo-add':
    # Emulate only the database serialization, with the exact staged names and
    # hashes. Real signature/Arch repository behavior is covered in Arch CI.
    assert args[:2]==['--quiet','pentad.db.tar.gz'], args
    packages=[Path(arg) for arg in args[2:]]
    for suffix in ('db','files'):
        with tarfile.open(f'pentad.{suffix}.tar.gz','w:gz') as tar:
            for path in packages:
                name=path.name.rsplit('-',1)[0].split('.pkg.tar.zst')[0]
                # basename ends in -ARCH.pkg.tar.zst, so strip the final dash group
                digest=hashlib.sha256(path.read_bytes()).hexdigest()
                raw=f'%FILENAME%\n{path.name}\n\n%SHA256SUM%\n{digest}\n'.encode()
                info=tarfile.TarInfo(name+'/desc');info.size=len(raw);tar.addfile(info,io.BytesIO(raw))
    sys.exit(0)
raise AssertionError(cmd)
''')
        dispatcher.chmod(0o755)
        for cmd in ("id", "chown", "useradd", "pacman", "sed", "runuser", "curl", "gpg", "gpgconf", "repo-add"):
            (self.commands / cmd).symlink_to(dispatcher)

    def run_build(self, refresh=False, expected=0, unsigned=False):
        env = os.environ.copy()
        env.pop("PACMAN_GPG_PRIVATE_KEY", None)
        env.update(FIXTURE_ROOT=str(self.root), TMPDIR=str(self.root),
                   PATH=f"{self.commands}:{env['PATH']}", PACMAN_REPO_URL="https://fixture.invalid/repo",
                   PACMAN_RELEASE_URL="https://shell.invalid/releases/download", PACMAN_RELEASE_TAG="v0.5.0")
        env["PACMAN_UNSIGNED"] = "1" if unsigned else "0"
        if not unsigned:
            env["PACMAN_GPG_PRIVATE_KEY"] = "fixture-not-a-key"  # never a real secret, gpg is a stub
        args = ["--refresh", str(self.site)] if refresh else [self.release_version, str(self.pkgbuild), str(self.site)]
        result = subprocess.run(["bash", str(self.pacman / "build-repo.sh"), *args], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return result

    def test_release_entry_stages_capture_and_advertises_only_when_enabled(self):
        self.run_build(unsigned=True)
        target=self.site/"x86_64"/self.capture_file
        self.assertEqual(target.read_bytes(), (self.capture/self.capture_file).read_bytes())
        self.assertIn("sudo pacman -Syu pentad-capture", (self.site/"index.html").read_text())
        self.assertTrue((self.site/"x86_64"/self.pentad_file).is_file())
        self.assertTrue((self.site/"x86_64"/self.qs_file).is_file())
        self.assertTrue((self.site/"x86_64"/self.tools_file).is_file())
        self.assertFalse((self.site/"sentinel").exists())

    def test_both_pins_stage_independent_packages_and_only_enabled_preview_is_advertised(self):
        version = "0.1.0alpha1"
        name = f"pentad-capture-iced-{version}-1-x86_64.pkg.tar.zst"
        digest = archive(self.capture / name, f"pkgname = pentad-capture-iced\npkgver = {version}-1\narch = x86_64\n")
        (self.pacman / "capture-iced.pin").write_text(f"enabled {version} 1 x86_64 {digest} {COMMIT}\n")
        self.run_build(refresh=True)
        for package in (self.capture_file, name):
            target = self.site / "x86_64" / package
            self.assertEqual(target.read_bytes(), (self.capture / package).read_bytes())
            self.assertTrue(Path(str(target)+".sig").is_file())
        html = (self.site / "index.html").read_text()
        self.assertIn("sudo pacman -Syu pentad-capture", html)
        self.assertIn("sudo pacman -Syu pentad/pentad-capture-iced", html)

    def test_signed_release_entry_preserves_previously_published_pinned_capture(self):
        shutil.copyfile(self.capture/self.capture_file, self.published/self.capture_file)
        (self.published/(self.capture_file+".sig")).write_bytes(b"fixture signature")
        self.make_published_db(with_capture=True)
        self.run_build()
        target=self.site/"x86_64"/self.capture_file
        self.assertEqual(target.read_bytes(), (self.capture/self.capture_file).read_bytes())
        self.assertEqual(Path(str(target)+".sig").read_bytes(), b"fixture signature")
        self.assertTrue((self.site/"x86_64"/"pentad.db.sig").exists())
        self.assertNotIn("github.com/maxxxbond/pentad-capture/releases", self.log.read_text())

    def test_disabled_release_has_no_capture_asset_or_install_claim(self):
        (self.pacman/"capture.pin").write_text("disabled\n")
        self.run_build(unsigned=True)
        self.assertFalse((self.site/"x86_64"/self.capture_file).exists())
        self.assertNotIn("sudo pacman -Syu pentad-capture", (self.site/"index.html").read_text())
        self.assertNotIn("github.com/maxxxbond/pentad-capture/releases", self.log.read_text())

    def test_refresh_entry_activates_new_pin_without_qt_or_shell_change(self):
        self.run_build(refresh=True)
        target=self.site/"x86_64"/self.capture_file
        self.assertEqual(target.read_bytes(), (self.capture/self.capture_file).read_bytes())
        self.assertEqual(Path(str(target)+".sig").read_bytes(), b"fixture signature")
        self.assertTrue((self.site/"x86_64"/"pentad.db.sig").exists())

    def test_refresh_entry_reuses_exact_current_capture_and_preserves_site(self):
        shutil.copyfile(self.capture/self.capture_file, self.published/self.capture_file)
        (self.published/(self.capture_file+".sig")).write_bytes(b"fixture signature")
        self.make_published_db(with_capture=True)
        result=self.run_build(refresh=True, expected=3)
        self.assertIn("Reusing pinned", result.stdout)
        self.assertEqual((self.site/"sentinel").read_text(), "previous repository")
        self.assertNotIn("github.com/maxxxbond/pentad-capture/releases", self.log.read_text())

    def test_refresh_preserves_signed_same_version_debug_package(self):
        self.make_published_db(with_debug=True)
        self.run_build(refresh=True)
        debug_file = f"pentad-debug-{self.release_version}-1-x86_64.pkg.tar.zst"
        target = self.site / "x86_64" / debug_file
        self.assertEqual(target.read_bytes(), (self.published / debug_file).read_bytes())
        self.assertEqual(Path(str(target)+".sig").read_bytes(), b"fixture signature")

    def test_refresh_aborts_rather_than_removes_or_replaces_corrupted_debug_package(self):
        self.make_published_db(with_debug=True, wrong_debug_hash=True)
        result = self.run_build(refresh=True, expected=1)
        self.assertIn("debug split SHA256", result.stderr)
        self.assertEqual((self.site/"sentinel").read_text(), "previous repository")
        self.assertNotIn("--detach-sign", self.log.read_text())

    def test_refresh_entry_corrupted_pin_keeps_previous_site(self):
        (self.pacman/"capture.pin").write_text(f"enabled {VERSION} {REL} x86_64 {'0'*64} {COMMIT}\n")
        result=self.run_build(refresh=True, expected=1)
        self.assertIn("SHA256 mismatch", result.stderr)
        self.assertEqual((self.site/"sentinel").read_text(), "previous repository")
        self.assertNotIn("--detach-sign", self.log.read_text())


if __name__ == "__main__":
    unittest.main()
