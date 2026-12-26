import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_layout", ROOT / "tools/pentad_layout.py")
LAYOUT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(LAYOUT)

LISTING = {
    "ok": True,
    "reason": "accepted",
    "layout": {
        "sections": {
            "left": [{"instanceId": "telemetry-main", "moduleId": "pentad.telemetry", "name": "Telemetry", "size": "label", "sizes": []}],
            "center": [],
            "right": [{"instanceId": "weather-1", "moduleId": "pentad.weather", "name": "Weather", "size": "label", "sizes": ["icon", "label", "full"]}],
            "right-menu": [],
        },
        "available": [],
    },
}


class PayloadTests(unittest.TestCase):
    """The command line becomes one request for the shell, and nothing the shell would refuse slips through."""

    def test_each_action_builds_its_operations(self):
        self.assertEqual(LAYOUT.payload(["list", "--json"]), {"action": "list"})
        self.assertEqual(LAYOUT.payload(["undo"]), {"action": "undo"})
        self.assertEqual(
            LAYOUT.payload(["add", "pentad.weather", "--to", "right", "--before", "clock-main"]),
            {"action": "apply", "operations": [{"op": "add", "module": "pentad.weather", "zone": "right", "before": "clock-main"}]},
        )
        self.assertEqual(
            LAYOUT.payload(["move", "weather-main", "--from", "right-menu", "--to", "left"]),
            {"action": "apply", "operations": [{"op": "move", "widget": "weather-main", "to": "left", "from": "right-menu"}]},
        )
        with self.assertRaisesRegex(LAYOUT.UsageError, "left menu is fixed"):
            LAYOUT.payload(["add", "pentad.weather", "--to", "left-menu"])
        self.assertEqual(LAYOUT.payload(["remove", "clock-main"])["operations"], [{"op": "remove", "widget": "clock-main"}])
        self.assertEqual(LAYOUT.payload(["size", "weather-1", "full", "--in", "right"])["operations"],
                         [{"op": "size", "widget": "weather-1", "size": "full", "zone": "right"}])

    def test_frame_sends_only_what_was_named(self):
        self.assertEqual(LAYOUT.payload(["frame", "clock-main", "--margin", "8", "--background", "subtle"])["operations"],
                         [{"op": "frame", "widget": "clock-main", "margin": "8", "background": "subtle"}])
        with self.assertRaises(LAYOUT.UsageError):
            LAYOUT.payload(["frame", "clock-main"])

    def test_set_takes_several_pairs_and_keeps_text_as_typed(self):
        operations = LAYOUT.payload(["set", "pentad.weather", "units=fahrenheit", "city=Bad Urach", "note=a=b"])["operations"]
        self.assertEqual([(item["key"], item["value"]) for item in operations],
                         [("units", "fahrenheit"), ("city", "Bad Urach"), ("note", "a=b")])

    def test_export_and_import_carry_the_file(self):
        self.assertEqual(LAYOUT.payload(["export", "--name", "My desk", "--with-settings"]),
                         {"action": "export", "withSettings": True, "name": "My desk"})
        self.assertEqual(LAYOUT.payload(["export"]), {"action": "export", "withSettings": False})
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "pentad-layout.json"
            path.write_text('{"format": "pentad-layout", "version": 1}', encoding="utf-8")
            self.assertEqual(LAYOUT.payload(["import", str(path), "--skip-missing"]),
                             {"action": "import", "file": {"format": "pentad-layout", "version": 1}, "skipMissing": True})
            path.write_text("not json", encoding="utf-8")
            with self.assertRaises(LAYOUT.UsageError):
                LAYOUT.payload(["import", str(path)])
            path.write_bytes(b"{" + b" " * (LAYOUT.MAX_LAYOUT_FILE + 1) + b"}")
            with self.assertRaises(LAYOUT.UsageError):
                LAYOUT.payload(["import", str(path)])
            with self.assertRaises(LAYOUT.UsageError):
                LAYOUT.payload(["import", str(Path(temp) / "missing.json")])

    def test_bad_input_is_a_usage_error(self):
        for args in ([], ["paint"], ["add", "pentad.weather"], ["add", "pentad.weather", "--to", "top"],
                     ["move", "a", "b", "--to", "left"], ["size", "a"], ["set", "a"], ["set", "a", "noequals"],
                     ["remove", "a", "--to", "left"], ["list", "extra"], ["move", "a", "--to"]):
            with self.subTest(args=args), self.assertRaises(LAYOUT.UsageError):
                LAYOUT.payload(args)


class ShowTests(unittest.TestCase):
    """The reply is printed section by section, or as one plain sentence when the shell refused."""

    def run_show(self, reply, as_json=False):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            status = LAYOUT.show(json.dumps(reply), as_json)
        return status, out.getvalue(), err.getvalue()

    def test_a_listing_names_sections_and_sizes(self):
        status, out, _ = self.run_show(LISTING)
        self.assertEqual(status, 0)
        self.assertIn("Right section (right)\n  weather-1  Weather (pentad.weather, size label of icon/label/full)", out)
        self.assertIn("Right menu (right-menu)\n  (empty)", out)
        self.assertNotIn("Left menu", out)
        self.assertIn("telemetry-main  Telemetry (pentad.telemetry, size label)", out)

    def test_a_refusal_is_a_sentence_on_stderr_with_status_one(self):
        status, out, err = self.run_show({"ok": False, "reason": "ambiguous-widget", "detail": "weather-main weather-1"})
        self.assertEqual((status, out), (1, ""))
        self.assertEqual(err.strip(), "More than one copy of that widget is on. Name one: weather-main weather-1")
        status, _, err = self.run_show({"ok": False, "reason": "unsupported"})
        self.assertEqual(err.strip(), "That widget cannot go into this section.")
        status, _, err = self.run_show({"ok": False, "reason": "something-new"})
        self.assertEqual((status, err.strip()), (1, "The shell refused the change (something-new)."))

    def test_missing_widgets_are_listed_with_their_links(self):
        status, _, err = self.run_show({"ok": False, "reason": "missing-widgets", "missing": [
            {"moduleId": "someone.rates", "source": {"url": "https://github.com/someone/widgets", "path": "rates"}},
            {"moduleId": "someone.other", "source": None}]})
        self.assertEqual(status, 1)
        self.assertIn("someone.rates: https://github.com/someone/widgets (folder rates)", err)
        self.assertIn("someone.other: no link given", err)

    def test_an_export_prints_the_file_and_an_import_names_what_it_left_out(self):
        status, out, _ = self.run_show({"ok": True, "file": {"format": "pentad-layout", "version": 1, "name": "Desk"}})
        self.assertEqual((status, json.loads(out)["name"]), (0, "Desk"))
        status, out, _ = self.run_show(dict(LISTING, skipped=["someone.rates"]))
        self.assertTrue(out.startswith("Not installed, left out: someone.rates\n"))

    def test_json_passes_the_reply_through(self):
        status, out, _ = self.run_show(LISTING, as_json=True)
        self.assertEqual((status, json.loads(out)), (0, LISTING))


class LauncherTests(unittest.TestCase):
    """`pentad layout` keeps the launcher's own options and sends the rest to the shell."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-layout-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.bin = self.temp / "bin"
        self.bin.mkdir()
        self.capture = self.temp / "args"
        qs = self.bin / "qs"
        reply = json.dumps(LISTING).replace("'", "")
        qs.write_text(f"#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$CAPTURE\"\nprintf '%s\\n' '{reply}'\n", encoding="utf-8")
        qs.chmod(0o755)
        self.root = self.temp / "root"
        self.root.mkdir()

    def run_cli(self, *args):
        env = {"PATH": f"{self.bin}:/usr/bin:/bin", "CAPTURE": str(self.capture), "HOME": str(self.temp)}
        return subprocess.run([str(ROOT / "scripts/pentad"), "layout", *args], capture_output=True, text=True, env=env, timeout=30)

    def test_the_request_reaches_the_shell_with_the_path_option(self):
        result = self.run_cli("add", "pentad.weather", "--path", str(self.root), "--to", "right")
        self.assertEqual(result.returncode, 0, result.stderr)
        sent = self.capture.read_text(encoding="utf-8").splitlines()
        self.assertEqual(sent[:3], ["ipc", "--path", str(self.root)])
        self.assertEqual(sent[-2], "layout")
        self.assertEqual(json.loads(sent[-1]), {"action": "apply", "operations": [{"op": "add", "module": "pentad.weather", "zone": "right"}]})
        self.assertIn("weather-1  Weather", result.stdout)

    def test_json_and_usage_errors(self):
        result = self.run_cli("list", "--json", "--path", str(self.root))
        self.assertEqual(json.loads(result.stdout)["ok"], True)
        bad = self.run_cli("add", "pentad.weather", "--path", str(self.root))
        self.assertEqual(bad.returncode, 2)
        self.assertIn("add needs --to SECTION", bad.stderr)
        helped = self.run_cli("help")
        self.assertEqual(helped.returncode, 0)
        self.assertIn("pentad layout move WIDGET", helped.stdout)


if __name__ == "__main__":
    unittest.main()
