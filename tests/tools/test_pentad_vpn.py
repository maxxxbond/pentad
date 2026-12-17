import importlib.util
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE_PATH = Path(__file__).resolve().parents[2] / "tools" / "pentad_vpn.py"
SPEC = importlib.util.spec_from_file_location("pentad_vpn", MODULE_PATH)
vpn = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(vpn)

TAILSCALE = {
    "BackendState": "Running",
    "CurrentTailnet": {"Name": "example.github"},
    "Self": {"HostName": "studio", "DNSName": "studio.tail0.ts.net.", "TailscaleIPs": ["100.92.14.7", "fd7a::7"]},
    "Peer": {
        "nodekey:a": {"ID": "a", "HostName": "localhost", "DNSName": "pixel-9.tail0.ts.net.", "OS": "android",
                      "TailscaleIPs": ["100.71.3.40"], "Online": True, "CurAddr": "", "Relay": "fra",
                      "LastSeen": "0001-01-01T00:00:00Z"},
        "nodekey:b": {"ID": "b", "HostName": "home-nas", "OS": "linux", "TailscaleIPs": ["fd7a::2", "100.88.0.2"],
                      "Online": True, "CurAddr": "192.168.1.5:41641", "ExitNode": True, "ExitNodeOption": True},
        "nodekey:c": {"ID": "c", "HostName": "old-laptop", "OS": "windows", "TailscaleIPs": ["100.64.0.9"],
                      "Online": False, "LastSeen": "2026-12-14T10:00:00Z"},
    },
}


def completed(stdout):
    return subprocess.CompletedProcess([], 0, stdout=stdout, stderr="")


class TailscaleTest(unittest.TestCase):
    def test_parses_this_computer_devices_and_exit_node(self):
        state = vpn.tailscale_from(TAILSCALE)
        self.assertEqual(state["state"], "running")
        self.assertTrue(state["active"])
        self.assertEqual(state["tailnet"], "example.github")
        self.assertEqual((state["name"], state["ip"]), ("studio", "100.92.14.7"))
        self.assertEqual(state["exitNode"], "100.88.0.2")
        self.assertEqual((state["peerCount"], state["online"]), (3, 2))
        # Online first, then by name; a phone's "localhost" gives way to its MagicDNS label.
        self.assertEqual([peer["name"] for peer in state["peers"]], ["home-nas", "pixel-9", "old-laptop"])
        nas, phone, laptop = state["peers"]
        self.assertEqual(nas["ip"], "100.88.0.2")
        self.assertTrue(nas["direct"] and nas["exitOption"])
        self.assertFalse(phone["direct"])
        self.assertEqual((phone["relay"], phone["lastSeen"]), ("fra", ""))
        self.assertEqual(laptop["lastSeen"], "2026-12-14T10:00:00Z")

    def test_signed_out_and_garbage(self):
        self.assertEqual(vpn.tailscale_from({"BackendState": "NeedsLogin"})["state"], "needs-login")
        self.assertIsNone(vpn.tailscale_from({"Self": {}}))
        self.assertIsNone(vpn.tailscale_from([]))

    def test_missing_program_is_none(self):
        with patch.object(vpn, "have", return_value=False):
            self.assertIsNone(vpn.tailscale())


class OtherProvidersTest(unittest.TestCase):
    def test_mullvad_json_and_text(self):
        reply = json.dumps({"state": "connected", "details": {"location": {"country": "Sweden", "city": "Gothenburg"}}})
        self.assertEqual(vpn.mullvad_from(reply),
                         {"state": "connected", "active": True, "country": "Sweden", "city": "Gothenburg"})
        self.assertEqual(vpn.mullvad_from("Disconnected\n")["state"], "disconnected")
        self.assertEqual(vpn.mullvad_from("Connected to se-got-wg-001\n")["active"], True)

    def test_netbird_text(self):
        up = "Daemon version: 0.30.0\nManagement: Connected\nSignal: Connected\nNetBird IP: 100.94.1.2/16\nPeers count: 2/5 Connected\n"
        self.assertEqual(vpn.netbird_from(up),
                         {"state": "connected", "active": True, "ip": "100.94.1.2", "online": 2, "peerCount": 5})
        self.assertEqual(vpn.netbird_from("Daemon status: NeedsLogin\n")["state"], "needs-login")
        self.assertEqual(vpn.netbird_from("Management: Disconnected\n")["state"], "disconnected")

    def test_warp_text(self):
        self.assertEqual(vpn.warp_from("Status update: Connected\nNetwork: healthy\n"), {"state": "connected", "active": True})
        self.assertEqual(vpn.warp_from("Status update: Disconnected\nReason: Manual"), {"state": "disconnected", "active": False})
        self.assertEqual(vpn.warp_from("")["state"], "unknown")


class ActionTest(unittest.TestCase):
    def test_refuses_unknown_requests(self):
        self.assertEqual(vpn.handle({"operation": "action", "provider": "sh", "action": "on"}),
                         {"ok": False, "reason": "invalid-request"})
        self.assertEqual(vpn.handle({"operation": "action", "provider": "mullvad", "action": "exit-node", "node": ""}),
                         {"ok": False, "reason": "unavailable"} if not vpn.have("mullvad")
                         else {"ok": False, "reason": "invalid-request"})

    def test_exit_node_must_be_listed(self):
        with patch.object(vpn, "have", return_value=True), \
             patch.object(vpn, "run", return_value=json.dumps(TAILSCALE)) as run:
            self.assertEqual(vpn.handle({"operation": "action", "provider": "tailscale", "action": "exit-node",
                                         "node": "100.71.3.40"}), {"ok": False, "reason": "unknown-node"})
            self.assertEqual(vpn.handle({"operation": "action", "provider": "tailscale", "action": "exit-node",
                                         "node": "100.88.0.2"}), {"ok": True})
            self.assertEqual(run.call_args[0][0], ["tailscale", "set", "--exit-node=100.88.0.2"])
            self.assertEqual(vpn.handle({"operation": "action", "provider": "tailscale", "action": "exit-node",
                                         "node": ""}), {"ok": True})
            self.assertEqual(run.call_args[0][0], ["tailscale", "set", "--exit-node="])

    def test_denied_and_login_reasons(self):
        denied = subprocess.CalledProcessError(1, [], output="", stderr="Access denied: prefs write access denied")
        login = subprocess.CalledProcessError(1, [], output="", stderr="To authenticate, visit: https://login.tailscale.com/a/x")
        with patch.object(vpn, "have", return_value=True):
            with patch.object(vpn, "run", side_effect=denied):
                self.assertEqual(vpn.handle({"operation": "action", "provider": "tailscale", "action": "off"}),
                                 {"ok": False, "reason": "needs-operator"})
            with patch.object(vpn, "run", side_effect=login):
                self.assertEqual(vpn.handle({"operation": "action", "provider": "tailscale", "action": "on"}),
                                 {"ok": False, "reason": "login-required"})


class CheckTest(unittest.TestCase):
    def fake_run(self, answers):
        def run(argv, timeout=8):
            for prefix, reply in answers:
                if list(argv[:len(prefix)]) == list(prefix):
                    if isinstance(reply, Exception):
                        raise reply
                    return reply
            raise AssertionError(f"unexpected command {argv}")
        return run

    def test_steps_from_link_to_internet(self):
        answers = [
            (vpn.NM + ["-f", "DEVICE,TYPE,STATE", "device"], "wlan0:wifi:connected\nlo:loopback:connected (externally)\n"),
            (vpn.NM + ["-f", "GENERAL.TYPE,IP4.GATEWAY,IP6.GATEWAY", "device", "show", "wlan0"],
             "GENERAL.TYPE:wifi\nIP4.GATEWAY:192.168.1.1\nIP6.GATEWAY:\n"),
            (vpn.NM + ["-f", "IN-USE,SIGNAL,RATE", "device", "wifi"], " :40:130 Mbit/s\n*:82:866 Mbit/s\n"),
            (["ping"], "64 bytes from 192.168.1.1: icmp_seq=1 ttl=64 time=3.12 ms\n"),
            (["busctl"], 's "http://ping.archlinux.org/nm-check.txt"\n'),
            (["getent"], "95.217.163.246 STREAM ping.archlinux.org\n"),
            (["nmcli", "networking"], "full\n"),
        ]
        with patch.object(vpn, "run", side_effect=self.fake_run(answers)), patch.object(vpn, "tailscale", return_value=None):
            reply = vpn.handle({"operation": "check"})
        self.assertEqual(reply["device"], "wlan0")
        steps = {step["id"]: step for step in reply["steps"]}
        self.assertEqual([step["id"] for step in reply["steps"]], ["link", "router", "dns", "internet"])
        self.assertEqual((steps["link"]["rate"], steps["link"]["signal"], steps["link"]["state"]), (866, 82, "ok"))
        self.assertEqual(steps["router"], {"id": "router", "state": "ok", "ms": 3.1})
        self.assertEqual(steps["dns"]["state"], "ok")
        self.assertEqual(steps["internet"]["state"], "ok")

    def test_silent_router_warns_and_relayed_tailscale_warns(self):
        answers = [
            (vpn.NM + ["-f", "DEVICE,TYPE,STATE", "device"], "enp9s0:ethernet:connected\n"),
            (vpn.NM + ["-f", "GENERAL.TYPE,IP4.GATEWAY,IP6.GATEWAY", "device", "show", "enp9s0"],
             "GENERAL.TYPE:ethernet\nIP4.GATEWAY:10.0.0.1\n"),
            (["ping"], subprocess.CalledProcessError(1, ["ping"])),
            (["busctl"], 's ""\n'),
            (["nmcli", "networking"], "portal\n"),
        ]
        relayed = vpn.tailscale_from(dict(TAILSCALE, Peer={"x": dict(TAILSCALE["Peer"]["nodekey:a"])}))
        with patch.object(vpn, "run", side_effect=self.fake_run(answers)), \
             patch.object(vpn, "tailscale", return_value=relayed):
            reply = vpn.check(root="/nonexistent")
        steps = {step["id"]: step for step in reply["steps"]}
        self.assertNotIn("dns", steps)
        self.assertEqual(steps["router"]["state"], "warn")
        self.assertEqual(steps["internet"]["state"], "warn")
        self.assertEqual((steps["tailscale"]["state"], steps["tailscale"]["relayed"]), ("warn", 1))

    def test_no_connection(self):
        with patch.object(vpn, "run", return_value="wlan0:wifi:disconnected\n"):
            reply = vpn.check()
        self.assertEqual(reply["steps"], [{"id": "link", "kind": "", "state": "fail", "rate": None, "signal": None}])


if __name__ == "__main__":
    unittest.main()
