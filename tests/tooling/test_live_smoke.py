"""Live ISO smoke checks with a fake guest agent and clock, never the host's desktop."""

import base64
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, call, patch

SOURCE = Path(__file__).resolve().parents[2] / "packaging/live/smoke-test.py"
SPEC = importlib.util.spec_from_file_location("live_smoke", SOURCE)
smoke = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(smoke)
SOCKET = Path("/unused-mock-guest-agent.sock")
SESSION = (0, "login=yes\nhyprland=yes\n", "")
LIVE = {"ok": True, "apiVersion": "1", "preview": False, "safeMode": False}


class Clock:
    seconds = 0.0

    def monotonic(self):
        return self.seconds

    def sleep(self, interval):
        self.seconds += interval


class LiveSmokeTest(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.vm = Mock()
        self.vm.poll.return_value = None
        patches = (
            patch.object(smoke, "time", self.clock),
            contextlib.redirect_stdout(io.StringIO()),
        )
        for scope in patches:
            scope.__enter__()
            self.addCleanup(scope.__exit__, None, None, None)

    def test_live_ping_requires_the_full_normal_mode_reply(self):
        self.assertTrue(smoke.live_reply(0, json.dumps(LIVE) + "\n"))
        for changed in ({"ok": False}, {"ok": 1}, {"preview": True}, {"preview": 0}, {"safeMode": True},
                        {"safeMode": "false"}, {"apiVersion": "2"}, {"apiVersion": 1}, {"apiVersion": None}):
            with self.subTest(changed=changed):
                self.assertFalse(smoke.live_reply(0, json.dumps(dict(LIVE, **changed))))
        for output in ("", "not JSON", "[]", "null", "true", "{}",
                       json.dumps(LIVE) + "\n" + json.dumps(LIVE),
                       json.dumps({key: value for key, value in LIVE.items() if key != "safeMode"})):
            with self.subTest(output=output):
                self.assertFalse(smoke.live_reply(0, output))
        self.assertFalse(smoke.live_reply(124, json.dumps(LIVE)))

    @unittest.skipUnless(shutil.which("pgrep"), "requires procps")
    def test_shells_own_argument_match_is_not_a_pentad_success(self):
        # Simulate the old /bin/sh -c guest wrapper using a unique harmless marker. Its
        # own command line contains the pattern, even though no target process exists.
        marker = "pentad-smoke-test-" + secrets.token_hex(8)
        output = subprocess.run(
            ["/bin/sh", "-c", f"pgrep -f -- '{marker}' | grep -Fxq \"$$\" && echo pentad=yes"],
            check=True, capture_output=True, text=True, timeout=5,
        ).stdout
        self.assertEqual(output, "pentad=yes\n")
        with patch.object(smoke, "guest_run", side_effect=[
            (0, SESSION[1] + output, ""), (1, "", "Could not reach the IPC socket"),
        ]) as guest:
            self.assertEqual(smoke.probe_session(SOCKET, 50), {"login": "yes", "hyprland": "yes", "pentad": "no"})
            self.assertEqual([args.args[1] for args in guest.call_args_list], [smoke.STATE, smoke.PING])
        self.assertNotIn("pgrep -f", smoke.STATE)
        self.assertIn("runuser -u liveuser", smoke.PING)
        self.assertIn('XDG_RUNTIME_DIR="/run/user/$uid"', smoke.PING)
        self.assertIn("pentad ping --path /usr/share/pentad/quickshell", smoke.PING)

    def test_login_and_hyprland_are_separate_prerequisites(self):
        for output, expected in (
            ("login=no\nhyprland=yes\n", ("no", "yes")),
            ("login=yes\nhyprland=no\n", ("yes", "no")),
        ):
            with self.subTest(output=output), patch.object(smoke, "guest_run", return_value=(0, output, "")) as guest:
                self.assertEqual(smoke.probe_session(SOCKET, 10),
                                 dict(login=expected[0], hyprland=expected[1], pentad="no"))
                guest.assert_called_once_with(SOCKET, smoke.STATE, 8.0)

    def test_ignores_stderr_when_exit_and_full_stdout_prove_session(self):
        with patch.object(smoke, "guest_run", side_effect=[SESSION, (0, json.dumps(LIVE), "fixture warning\n")]):
            self.assertEqual(smoke.probe_session(SOCKET, 10), dict(login="yes", hyprland="yes", pentad="yes"))

    def test_budget_is_not_restarted_for_ping(self):
        def consume_session_budget(path, script, seconds):
            self.assertEqual((path, script, seconds), (SOCKET, smoke.STATE, 2.0))
            self.clock.sleep(seconds)
            return SESSION

        with patch.object(smoke, "guest_run", side_effect=consume_session_budget) as guest:
            self.assertEqual(smoke.probe_session(SOCKET, 2), dict(login="yes", hyprland="yes", pentad="no"))
            guest.assert_called_once()

    def test_loss_of_pentad_during_warmup_restarts_readiness(self):
        complete = dict(login="yes", hyprland="yes", pentad="yes")
        not_ready = dict(complete, pentad="no")
        # First success at 10 s, lost at 20 s, continuously ready from 30 s to 60 s.
        with patch.object(smoke, "guest_alive", side_effect=[False, True]) as agent, \
             patch.object(smoke, "probe_session", side_effect=[complete, not_ready, complete, complete,
                                                               complete, complete]) as probe:
            state, online, ready = smoke.wait_session(self.vm, SOCKET, 70)
        self.assertTrue(online)
        self.assertTrue(ready)
        self.assertEqual(state, complete)
        self.assertEqual((self.clock.seconds, agent.call_count, probe.call_count), (60, 2, 6))

    def test_unresponsive_guest_agent_consumes_only_the_remaining_budget(self):
        def unavailable(path, budget):
            self.clock.sleep(budget)
            return False

        with patch.object(smoke, "guest_alive", side_effect=unavailable) as agent, \
             patch.object(smoke, "probe_session") as probe:
            state, online, ready = smoke.wait_session(self.vm, SOCKET, 12)
        self.assertEqual((state, online, ready), (smoke.EMPTY_STATE, False, False))
        self.assertEqual(self.clock.seconds, 12.0)
        agent.assert_called_once_with(SOCKET, 3.0)
        probe.assert_not_called()

    def test_connect_failure_closes_socket(self):
        sock = Mock()
        sock.connect.side_effect = OSError("test connect failure")
        with patch.object(smoke.socket, "socket", return_value=sock):
            with self.assertRaises(OSError):
                smoke.Channel(SOCKET)
        sock.close.assert_called_once()

    def test_active_socket_events_do_not_extend_its_deadline(self):
        sock = Mock()

        def next_event(_):
            self.clock.sleep(0.4)
            return b'{"event":"MOCK"}\n'

        sock.recv.side_effect = next_event
        with patch.object(smoke.socket, "socket", return_value=sock):
            channel = smoke.Channel(SOCKET, timeout=1.0)
            with self.assertRaises(TimeoutError):
                channel.call("test")
            channel.close()
        self.assertEqual(sock.recv.call_count, 3)
        sock.close.assert_called_once()

    def test_guest_exec_returns_distinct_streams_and_closes_channel(self):
        channel = Mock()
        channel.read.return_value = {"return": 42}
        channel.call.side_effect = [
            {"pid": 932},
            {"exited": True, "exitcode": 0, "out-data": base64.b64encode(b"answer\n"),
             "err-data": base64.b64encode(b"warning\n")},
        ]
        with patch.object(smoke, "Channel", return_value=channel), patch.object(smoke.secrets, "randbelow", return_value=42):
            self.assertEqual(smoke.guest_run(SOCKET, smoke.PING, 2), (0, "answer\n", "warning\n"))
        channel.close.assert_called_once()
        channel.call.assert_has_calls([
            call("guest-exec", path="/bin/sh", arg=["-c", smoke.PING], **{"capture-output": True}),
            call("guest-exec-status", pid=932),
        ])

    def test_guest_exec_timeout_closes_channel(self):
        channel = Mock()
        channel.read.side_effect = TimeoutError("agent stayed silent")
        with patch.object(smoke, "Channel", return_value=channel):
            code, output, error = smoke.try_guest_run(SOCKET, smoke.STATE, 1)
        self.assertEqual((code, output), (-1, ""))
        self.assertIn("stayed silent", error)
        channel.close.assert_called_once()

    def test_process_cleanup_uses_bounded_wait_after_terminate_and_kill(self):
        self.vm.wait.side_effect = [subprocess.TimeoutExpired("fake-qemu", 20.0), 0]
        smoke.stop_vm(self.vm)
        self.vm.terminate.assert_called_once()
        self.vm.kill.assert_called_once()
        self.vm.wait.assert_has_calls([call(timeout=20), call(timeout=5)])

    def test_entry_point_returns_expected_status_and_always_stops_its_vm(self):
        for valid in (False, True):
            with self.subTest(valid=valid), tempfile.TemporaryDirectory() as out:
                self.clock.seconds = 0.0
                self.vm.reset_mock()
                stdout = json.dumps(LIVE if valid else dict(LIVE, preview=True))

                def fake_guest(path, script, timeout):
                    if script == smoke.STATE:
                        return SESSION
                    if script == smoke.PING:
                        return 0, stdout, ""
                    return 0, "diagnostic fixture\n", ""

                with patch.object(smoke.sys, "argv", [str(SOURCE), str(Path(out, "read-only.iso")), out, "--timeout", "45"]), \
                     patch.object(smoke.shutil, "which", return_value="/fake-qemu"), \
                     patch.object(smoke.subprocess, "Popen", return_value=self.vm), patch.object(smoke, "screenshot"), \
                     patch.object(smoke, "guest_alive", return_value=True), patch.object(smoke, "guest_run", side_effect=fake_guest):
                    self.assertEqual(smoke.main(), 0 if valid else 1)
                summary = json.loads(Path(out, "summary.json").read_text())
                self.assertEqual((summary["login"], summary["hyprland"], summary["pentad"], summary["ready"]),
                                 ("yes", "yes", "yes" if valid else "no", valid))
                self.vm.terminate.assert_called_once()
                self.vm.wait.assert_called_once_with(timeout=20)

    def test_entry_point_requires_the_installer_to_stay_open(self):
        for opens in (False, True):
            with self.subTest(opens=opens), tempfile.TemporaryDirectory() as out:
                self.clock.seconds = 0.0
                self.vm.reset_mock()

                def fake_guest(path, script, timeout):
                    if script == smoke.STATE:
                        return SESSION
                    if script == smoke.PING:
                        return 0, json.dumps(LIVE), ""
                    if script == smoke.INSTALLER_CHECK:
                        return (0, "installer=yes\n", "") if opens else (1, "installer=no\n", "")
                    return 0, "diagnostic fixture\n", ""

                with patch.object(smoke.sys, "argv", [str(SOURCE), str(Path(out, "read-only.iso")), out, "--timeout", "45"]), \
                     patch.object(smoke.shutil, "which", return_value="/fake-qemu"), \
                     patch.object(smoke.subprocess, "Popen", return_value=self.vm), patch.object(smoke, "screenshot"), \
                     patch.object(smoke, "guest_alive", return_value=True), patch.object(smoke, "guest_run", side_effect=fake_guest):
                    self.assertEqual(smoke.main(), 0 if opens else 1)
                summary = json.loads(Path(out, "summary.json").read_text())
                self.assertEqual((summary["installer"], summary["ready"]), ("yes" if opens else "no", opens))
                self.vm.terminate.assert_called_once()

    def test_entry_point_does_not_pass_for_a_failed_installer_launch(self):
        with tempfile.TemporaryDirectory() as out:
            def fake_guest(path, script, timeout):
                if script == smoke.STATE:
                    return SESSION
                if script == smoke.PING:
                    return 0, json.dumps(LIVE), ""
                if script == smoke.INSTALLER_START:
                    return 1, "", "no Wayland display"
                if script == smoke.INSTALLER_CHECK:
                    return 0, "installer=yes\n", ""  # An unrelated process cannot make a failed launch pass.
                return 0, "diagnostic fixture\n", ""

            with patch.object(smoke.sys, "argv", [str(SOURCE), "read-only.iso", out]), \
                 patch.object(smoke.shutil, "which", return_value="/fake-qemu"), \
                 patch.object(smoke.subprocess, "Popen", return_value=self.vm), patch.object(smoke, "screenshot"), \
                 patch.object(smoke, "guest_alive", return_value=True), \
                 patch.object(smoke, "guest_run", side_effect=fake_guest) as guest:
                self.assertEqual(smoke.main(), 1)
            summary = json.loads(Path(out, "summary.json").read_text())
            self.assertEqual((summary["installer"], summary["ready"]), ("no", False))
            self.assertNotIn(smoke.INSTALLER_CHECK, [args.args[1] for args in guest.call_args_list])
            self.vm.terminate.assert_called_once()

    def test_release_iso_requires_the_package_version_from_its_tag(self):
        for result, installed in (
            ((0, "pentad 0.3.3-1\n", ""), "0.3.3"),
            ((0, "pentad 0.3.4-1\n", ""), "0.3.4"),
            ((1, "pentad 0.3.3-1\n", "query failed"), None),
            ((0, "pentad-quickshell 0.3.3-1\n", ""), None),
        ):
            good = installed == "0.3.3"
            with self.subTest(result=result), tempfile.TemporaryDirectory() as out:
                self.clock.seconds = 0.0
                self.vm.reset_mock()

                def fake_guest(path, script, timeout):
                    if script == smoke.STATE:
                        return SESSION
                    if script == smoke.PING:
                        return 0, json.dumps(LIVE), ""
                    if script == smoke.CHECK_PACKAGE:
                        return result
                    return 0, "", ""

                with patch.object(smoke.sys, "argv",
                                  [str(SOURCE), "read-only.iso", out, "--expected-version", "0.3.3"]), \
                     patch.object(smoke.shutil, "which", return_value="/fake-qemu"), \
                     patch.object(smoke.subprocess, "Popen", return_value=self.vm), patch.object(smoke, "screenshot"), \
                     patch.object(smoke, "guest_alive", return_value=True), patch.object(smoke, "guest_run", side_effect=fake_guest):
                    self.assertEqual(smoke.main(), 0 if good else 1)
                summary = json.loads(Path(out, "summary.json").read_text())
                self.assertEqual((summary["expectedVersion"], summary["installedVersion"], summary["ready"]),
                                 ("0.3.3", installed, good))
                self.vm.terminate.assert_called_once()

    def test_entry_point_cleans_up_when_interrupted(self):
        with tempfile.TemporaryDirectory() as out, \
             patch.object(smoke.sys, "argv", [str(SOURCE), "read-only.iso", out]), \
             patch.object(smoke.shutil, "which", return_value="/fake-qemu"), \
             patch.object(smoke.subprocess, "Popen", return_value=self.vm), patch.object(smoke, "screenshot"), \
             patch.object(smoke, "wait_session", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                smoke.main()
        self.vm.terminate.assert_called_once()
        self.vm.wait.assert_called_once_with(timeout=20)


if __name__ == "__main__":
    unittest.main()
