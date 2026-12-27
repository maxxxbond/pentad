"""Exercise the publish entry point without real credentials or network."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "packaging/live/sourceforge-sync.sh"


class SourceForgeSyncTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "calls"
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                        SOURCEFORGE_SSH_KEY="mock-key-no-real-secret", CALLS=str(self.log),
                        TMPDIR=str(self.root))
        self.stub("ssh-keyscan", 'printf "%s\\n" "host ssh-ed25519 mock"')
        self.stub("ssh-keygen", 'echo "256 ${MOCK_FINGERPRINT:-SHA256:209BDmH3jsRyO9UeGPPgLWPSegKmYCBIya0nR/AWWCY} host (ED25519)"')
        self.stub("rsync", 'printf "rsync %s\\n" "$*" >> "$CALLS"; test -z "${SOURCEFORGE_SSH_KEY:-}"')
        self.stub("git", 'printf "git %s\\n" "$*" >> "$CALLS"; test -z "${SOURCEFORGE_SSH_KEY:-}"')
        self.iso = self.root / "pentad-live-0.5.0.iso"
        self.iso.write_bytes(b"mock-iso")
        self.sha = self.iso.with_suffix(".iso.sha256")
        self.sha.write_text(f"{hashlib.sha256(self.iso.read_bytes()).hexdigest()}  {self.iso.name}\n")

    def stub(self, name, script):
        p = self.bin / name
        p.write_text("#!/bin/bash\nset -euo pipefail\n" + script + "\n")
        p.chmod(0o755)

    def invoke(self, mode="files", *args):
        if mode == "files" and not args:
            args = (str(self.iso),)
        return subprocess.run([str(SCRIPT), mode, *args], env=self.env,
                              capture_output=True, text=True, timeout=30)

    def test_exact_iso_and_checksum_only(self):
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = self.log.read_text().splitlines()
        self.assertEqual(len(lines), 2)
        self.assertIn(f"{self.iso} maxxxbond@frs.sourceforge.net:/home/frs/project/pentad/", lines[0])
        self.assertIn(f"{self.sha} maxxxbond@frs.sourceforge.net:/home/frs/project/pentad/", lines[1])
        self.assertIn("StrictHostKeyChecking=yes", lines[0])
        self.assertNotIn("mock-key-no-real-secret", result.stdout + result.stderr + self.log.read_text())
        self.assertFalse(any(self.root.glob("tmp.*")))

    def test_wrong_bytes_refused(self):
        self.iso.write_bytes(b"wrong")
        self.assertNotEqual(self.invoke().returncode, 0)
        self.assertFalse(self.log.exists())

    def test_multi_entry_checksum_refused(self):
        self.sha.write_text(self.sha.read_text() + "unexpected\n")
        self.assertNotEqual(self.invoke().returncode, 0)
        self.assertFalse(self.log.exists())

    def test_host_key_mismatch_refused(self):
        self.env["MOCK_FINGERPRINT"] = "SHA256:wrong"
        self.assertNotEqual(self.invoke().returncode, 0)
        self.assertFalse(self.log.exists())

    def test_missing_secret_refused(self):
        del self.env["SOURCEFORGE_SSH_KEY"]
        self.assertNotEqual(self.invoke().returncode, 0)
        self.assertFalse(self.log.exists())

    def test_test_iso_refused(self):
        self.assertNotEqual(self.invoke("files", str(self.root / "pentad-live-0.5.0-test.iso")).returncode, 0)
        self.assertFalse(self.log.exists())

    def test_git_mirror_no_force_or_delete(self):
        self.env["MOCK_FINGERPRINT"] = "SHA256:vDwNztsrZFViJXWpUTSKGo8cF6n79iKAURNiK68n/yE"
        result = self.invoke("code")
        self.assertEqual(result.returncode, 0, result.stderr)
        log = self.log.read_text()
        self.assertIn("refs/remotes/origin/main:refs/heads/main", log)
        self.assertIn("--tags", log)
        self.assertNotIn("--force", log)
        self.assertNotIn("--mirror", log)


if __name__ == "__main__":
    unittest.main()
