"""The calendar entry asks the running shell; it must never spawn a desktop."""
from pathlib import Path
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]


class CalendarLauncherTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.log = self.root / "requests"
        qs = self.root / "qs"
        qs.write_text('#!/bin/sh\nprintf "%s\\n" "$@" >> "$LOG"\n'
                      'printf "%s\\n" "${REPLY:-ok}"\nexit "${EXIT:-0}"\n')
        qs.chmod(0o755)
        self.env = {"PATH": f"{self.root}:/usr/bin:/bin", "HOME": str(self.root),
                    "LANG": "C", "LOG": str(self.log)}

    def route(self, *args, **env):
        return subprocess.run(["sh", str(REPO / "scripts/pentad"), "calendar", *args,
                               "--path", str(self.root)], env={**self.env, **env},
                              capture_output=True, text=True, timeout=5)

    def test_explicit_and_default_launch_are_ipc_only(self):
        for args, payload in [((), "{}"), (("2026-12-21",), '{"date":"2026-12-21"}')]:
            with self.subTest(args=args):
                self.log.unlink(missing_ok=True)
                result = self.route(*args)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.log.read_text().splitlines(),
                                 ["ipc", "--path", str(self.root), "call", "pentad", "request", "calendar", payload])

    def test_invalid_argument_stays_out_of_ipc(self):
        self.assertEqual(self.route('not-a-date').returncode, 2)
        self.assertFalse(self.log.exists())

    def test_unavailable_shell_is_not_restarted(self):
        result = self.route(EXIT="43")
        self.assertEqual(result.returncode, 43)
        self.assertIn("running Pentad shell", result.stderr)
        self.assertEqual(self.log.read_text().count("ipc\n"), 1)
        self.assertNotIn("--no-duplicate", self.log.read_text())

    def test_rejected_date_returns_error(self):
        self.assertNotEqual(self.route("2026-02-31", REPLY='{"ok":false,"reason":"invalid-payload"}').returncode, 0)
