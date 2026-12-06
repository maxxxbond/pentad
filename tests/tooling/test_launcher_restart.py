import os
import signal
import socket
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAUNCHER = ROOT / "scripts/pentad"

# A stand-in for qs: `--version` answers, `list` reports nothing running, and each launch logs itself and
# exits with the next status from PENTAD_FAKE_EXITS (comma separated; "hang" waits to be signalled).
FAKE_QS = """case "$1" in
  --version) echo 'Quickshell 0.3.2' ;;
  list) echo '[]' ;;
  *)
    n=$(cat "$COUNT" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$COUNT"
    echo "qs $* safe=${PENTAD_SAFE_MODE:-}" >> "$LOG"
    code=$(printf '%s\\n' "$PENTAD_FAKE_EXITS" | cut -d, -f"$n")
    [ -n "$code" ] || code=0
    if [ "$code" = hang ]; then
      trap 'echo "qs got TERM" >> "$LOG"; exit 143' TERM
      while :; do sleep 0.05; done
    fi
    exit "$code" ;;
esac"""


class LauncherRestartTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-restart-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.root = self.temp / "runtime"
        self.root.mkdir()
        self.run_dir = self.temp / "run"
        self.run_dir.mkdir()
        self.wayland = socket.socket(socket.AF_UNIX)
        self.wayland.bind(str(self.run_dir / "wayland-test"))
        self.addCleanup(self.wayland.close)
        self.bin = self.temp / "bin"
        self.bin.mkdir()
        (self.bin / "qs").write_text(f"#!/bin/sh\n{FAKE_QS}\n", encoding="utf-8")
        (self.bin / "qs").chmod(0o755)
        self.log = self.temp / "calls.log"
        self.env = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.temp), "LANG": "C",
                    "LOG": str(self.log), "COUNT": str(self.temp / "count"), "XDG_RUNTIME_DIR": str(self.run_dir),
                    "WAYLAND_DISPLAY": "wayland-test", "PENTAD_RESTART_DELAY": "0"}

    def start(self, *args, **env):
        return subprocess.run(["/bin/sh", str(LAUNCHER), "start", "--path", str(self.root), *args],
                              env={**self.env, **env}, capture_output=True, text=True, timeout=30)

    def launches(self):
        lines = self.log.read_text(encoding="utf-8").splitlines() if self.log.exists() else []
        return [line for line in lines if line.startswith("qs --no-duplicate")]

    def test_a_crash_starts_the_shell_again(self):
        result = self.start(PENTAD_FAKE_EXITS="255,0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.launches()), 2)
        self.assertIn("starting it again", result.stderr)

    def test_an_out_of_memory_kill_starts_the_shell_again(self):
        result = self.start(PENTAD_FAKE_EXITS="137,0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.launches()), 2)

    def test_a_clean_exit_or_a_stop_signal_ends_the_launcher(self):
        for code in ("0", "143", "130", "129"):
            with self.subTest(code=code):
                self.log.unlink(missing_ok=True)
                (self.temp / "count").unlink(missing_ok=True)
                result = self.start(PENTAD_FAKE_EXITS=code)
                self.assertEqual(result.returncode, int(code), result.stderr)
                self.assertEqual(len(self.launches()), 1)

    def test_three_quick_deaths_stop_the_loop(self):
        result = self.start(PENTAD_FAKE_EXITS="255,255,255,0")
        self.assertEqual(result.returncode, 255)
        self.assertEqual(len(self.launches()), 3)
        self.assertIn("stopped three times", result.stderr)

    def test_deaths_far_apart_keep_restarting(self):
        result = self.start(PENTAD_FAKE_EXITS="255,255,255,255,0", PENTAD_RESTART_WINDOW="0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.launches()), 5)

    def test_no_restart_without_the_compositor(self):
        self.wayland.close()
        (self.run_dir / "wayland-test").unlink()
        result = self.start(PENTAD_FAKE_EXITS="1,0")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(self.launches()), 1)

    def test_safe_mode_survives_a_restart(self):
        result = self.start("--safe-mode", PENTAD_FAKE_EXITS="255,0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([line.endswith("safe=1") for line in self.launches()], [True, True])

    def test_opting_out_runs_once(self):
        result = self.start(PENTAD_FAKE_EXITS="255,0", PENTAD_NO_RESTART="1")
        self.assertEqual(result.returncode, 255)
        self.assertEqual(len(self.launches()), 1)

    def test_terminating_the_launcher_stops_the_shell(self):
        process = subprocess.Popen(["/bin/sh", str(LAUNCHER), "start", "--path", str(self.root)],
                                   env={**self.env, "PENTAD_FAKE_EXITS": "hang"},
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        deadline = time.monotonic() + 10
        while not self.launches() and time.monotonic() < deadline:
            time.sleep(0.05)
        time.sleep(0.2)
        process.send_signal(signal.SIGTERM)
        process.communicate(timeout=10)
        self.assertEqual(process.returncode, 0)
        self.assertIn("qs got TERM", self.log.read_text(encoding="utf-8"))
        self.assertEqual(len(self.launches()), 1)


if __name__ == "__main__":
    unittest.main()
