import importlib.util
import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_channel", ROOT / "tools/pentad_channel.py")
CHANNEL = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHANNEL)


def write(path: Path, text: str = "", mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    path.chmod(mode)


class ChannelLauncherTests(unittest.TestCase):
    """The installed launcher hands commands to the dev build only when the dev channel is chosen."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-channel-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.home = self.temp / "home"
        prefix = self.temp / "usr"
        self.launcher = prefix / "bin/pentad"
        self.launcher.parent.mkdir(parents=True)
        shutil.copy(ROOT / "scripts/pentad", self.launcher)
        self.launcher.chmod(0o755)
        shutil.copytree(ROOT / "tools", prefix / "share/pentad/quickshell/helpers")
        self.dev = self.home / ".local/share/pentad/channels/dev/prefix/bin/pentad"
        self.state = self.home / ".local/state/pentad/channel"
        self.env = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin"),
                    "XDG_RUNTIME_DIR": str(self.temp / "run")}

    def pentad(self, *arguments: str) -> subprocess.CompletedProcess:
        return subprocess.run(["sh", str(self.launcher), *arguments], capture_output=True, text=True,
                              env=self.env, timeout=30, check=False)

    def test_status_defaults_to_stable(self):
        done = self.pentad("channel")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.stdout.strip(), "Channel: stable")

    def test_dev_choice_hands_commands_to_the_dev_launcher(self):
        write(self.state, "dev\n")
        write(self.dev, '#!/bin/sh\necho "dev launcher: $*"\n', 0o755)
        done = self.pentad("panel", "left", "toggle")
        self.assertEqual(done.stdout.strip(), "dev launcher: panel left toggle")

    def test_named_install_and_channel_commands_stay_installed(self):
        write(self.state, "dev\n")
        write(self.dev, '#!/bin/sh\necho "dev launcher: $*"\n', 0o755)
        self.assertNotIn("dev launcher", self.pentad("status", "--path", str(self.temp / "none")).stdout)
        status = self.pentad("channel")
        self.assertIn("Channel: dev", status.stdout)
        self.assertNotIn("dev launcher", status.stdout)

    def test_missing_dev_build_falls_back_with_a_note(self):
        write(self.state, "dev\n")
        done = self.pentad("status", "--path", str(self.temp / "none"))
        self.assertNotIn("not built", done.stderr)  # a named install never consults the channel
        done = self.pentad("ping")
        self.assertIn("pentad channel dev", done.stderr)

    def test_update_on_stable_points_to_the_package(self):
        done = self.pentad("update")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("system package", done.stdout)
        self.assertEqual(self.pentad("update", "--auto").stdout, "")


    @unittest.skipUnless(shutil.which("git"), "requires git")
    def test_preview_update_follows_main_without_a_dev_branch(self):
        repo = self.temp / "repo"
        repo.mkdir()

        def git(*args):
            return subprocess.run(["git", "-C", str(repo), *args], env=self.env, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, text=True, timeout=10, check=True).stdout.strip()

        git("init", "--initial-branch=main")
        git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-m", "Fixture")
        commit = git("rev-parse", "HEAD")
        write(self.state, "dev\n")
        write(self.dev, "#!/bin/sh\nexit 1\n", 0o755)
        marker = self.dev.parent.parent / "share/pentad/quickshell/.pentad-channel.json"
        write(marker, json.dumps({"commit": commit, "subject": "Fixture", "branch": "main"}))
        self.env["PENTAD_DEV_REPO"] = repo.as_uri()

        result = self.pentad("update")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("up to date", result.stdout)

        git("branch", "custom")
        self.env["PENTAD_DEV_BRANCH"] = "custom"
        result = self.pentad("update")
        self.assertEqual(result.returncode, 0, result.stderr)
        log = self.state.with_name("channel-update.log").read_text(encoding="utf-8")
        self.assertIn("origin custom", log)

    def test_channel_status_handles_nondictionary_or_malformed_build_markers(self):
        write(self.state, "dev\n")
        marker = self.dev.parent.parent / "share/pentad/quickshell/.pentad-channel.json"
        for value in ("[1]", "'incomplete", '{"commit": 12}', '{"commit": null}', '{"branch": "main"}'):
            with self.subTest(value=value):
                write(marker, value)
                result = self.pentad("channel")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("Dev build: not built", result.stdout)


class ChannelBuildTests(unittest.TestCase):
    def test_failed_build_cleans_its_only_staging_directory(self):
        for stage in (0, 1):
            with self.subTest(stage=stage), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                existing = root / "build-keep"
                existing.mkdir()

                def run(argv, log, **kwargs):
                    if (argv[0] == "sh") == bool(stage):
                        raise CHANNEL.ChannelError("fixture build failure")

                with patch.object(CHANNEL, "dev_dir", return_value=root), \
                     patch.object(CHANNEL.shutil, "which", return_value="/fixture/node"), \
                     patch.object(CHANNEL, "run", side_effect=run):
                    with self.assertRaisesRegex(CHANNEL.ChannelError, "fixture build failure"):
                        CHANNEL.build("a" * 40, "Fixture", io.StringIO())
                self.assertEqual(list(root.iterdir()), [existing])


class ChannelNotifyTests(unittest.TestCase):
    """A notification must never crash an update: Pentad is the notification server and was just restarted."""

    def setUp(self):
        self.channel = CHANNEL
        scope = patch.multiple(CHANNEL, NOTIFY_TIMEOUT=0.5, NOTIFY_RETRY=0.05)
        scope.start()
        self.addCleanup(scope.stop)
        temp = tempfile.TemporaryDirectory(prefix="pentad-notify-test-")
        self.addCleanup(temp.cleanup)
        self.bin = Path(temp.name)
        path = os.environ.get("PATH", "/usr/bin")
        os.environ["PATH"] = f"{self.bin}:{path}"
        self.addCleanup(os.environ.__setitem__, "PATH", path)

    def fake_notify_send(self, script: str) -> None:
        write(self.bin / "notify-send", "#!/bin/sh\n" + script, 0o755)

    def test_a_hanging_notify_send_is_dropped_without_raising(self):
        self.fake_notify_send("exec sleep 30\n")
        self.assertFalse(self.channel.notify("Pentad dev updated", "subject"))

    def test_a_hanging_notify_send_does_not_outlast_the_wait(self):
        self.fake_notify_send("exec sleep 30\n")
        self.assertFalse(self.channel.notify("Pentad dev updated", "subject", wait=0.8))

    def test_notify_retries_until_the_restarted_shell_takes_notifications(self):
        attempts = self.bin / "attempts"
        self.fake_notify_send(f'echo x >> "{attempts}"\n[ "$(wc -l < "{attempts}")" -ge 3 ]\n')
        self.assertTrue(self.channel.notify("Pentad dev updated", "subject", wait=5))
        self.assertEqual(len(attempts.read_text().splitlines()), 3)

    def test_without_wait_a_failed_notification_is_tried_once(self):
        attempts = self.bin / "attempts"
        self.fake_notify_send(f'echo x >> "{attempts}"\nexit 1\n')
        self.assertFalse(self.channel.notify("Pentad dev update failed", "subject"))
        self.assertEqual(len(attempts.read_text().splitlines()), 1)


if __name__ == "__main__":
    unittest.main()
