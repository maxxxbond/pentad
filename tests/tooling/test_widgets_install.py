import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_widgets", ROOT / "tools/pentad_widgets.py")
widgets = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = widgets
SPEC.loader.exec_module(widgets)


def git(*args, cwd):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.org", *args], cwd=cwd, check=True,
                   capture_output=True)


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.env = {"HOME": str(base / "home"), "XDG_CONFIG_HOME": str(base / "config"), "XDG_CACHE_HOME": str(base / "cache"),
                    "PATH": os.environ.get("PATH", "")}
        self.repo = base / "repo"
        self.repo.mkdir()
        git("init", "-q", "-b", "main", cwd=self.repo)
        self.write_widget("1.0.0")
        self.url = "https://example.org/widgets.git"
        widgets.ALLOWED_PROTOCOL = "file"
        self.real_valid = widgets.valid_url
        widgets.valid_url = lambda url: isinstance(url, str) and (url.startswith("file://") or self.real_valid(url))
        self.url = self.repo.as_uri()

    def tearDown(self):
        widgets.ALLOWED_PROTOCOL = "https"
        widgets.valid_url = self.real_valid
        self.tmp.cleanup()

    def write_widget(self, version, folder="greeting"):
        target = self.repo / folder
        target.mkdir(exist_ok=True)
        (target / "manifest.json").write_text(json.dumps({"id": "example.greeting", "name": "Greeting", "version": version,
                                                         "apiVersion": 1, "entry": "View.qml"}))
        (target / "View.qml").write_text("import QtQuick\nItem {}\n")
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", version, cwd=self.repo)

    def call(self, request):
        out = io.StringIO()
        widgets.main(io.StringIO(json.dumps(request) + "\n"), out, self.env)
        return json.loads(out.getvalue())

    def test_inspect_install_update_remove(self):
        found = self.call({"operation": "inspect", "url": self.url})
        self.assertTrue(found["ok"], found)
        self.assertEqual([item["path"] for item in found["widgets"]], ["greeting"])
        done = self.call({"operation": "install", "token": found["token"], "path": "greeting"})
        self.assertTrue(done["ok"], done)
        target = Path(self.env["XDG_CONFIG_HOME"]) / "pentad/plugins/example.greeting"
        self.assertTrue((target / "View.qml").is_file())
        self.assertFalse((target / ".git").exists())
        self.assertEqual(json.loads((target / ".pentad-source.json").read_text())["path"], "greeting")
        listed = self.call({"operation": "list"})
        self.assertEqual([item["id"] for item in listed["widgets"]], ["example.greeting"])

        same = self.call({"operation": "update", "id": "example.greeting"})
        self.assertEqual((same["ok"], same["changed"]), (True, False))
        self.write_widget("1.1.0")
        newer = self.call({"operation": "update", "id": "example.greeting"})
        self.assertEqual((newer["ok"], newer["changed"]), (True, True), newer)
        self.assertIn("1.1.0", (target / "manifest.json").read_text())

        again = self.call({"operation": "inspect", "url": self.url})
        self.assertEqual(self.call({"operation": "install", "token": again["token"], "path": "greeting"})["reason"], "exists")
        self.assertTrue(self.call({"operation": "remove", "id": "example.greeting"})["ok"])
        self.assertFalse(target.exists())

    def test_a_shared_layout_is_listed_beside_the_widgets(self):
        (self.repo / "pentad-layout.json").write_text(json.dumps({"format": "pentad-layout", "version": 1, "name": "Desk",
                                                                  "zones": {"right": [{"moduleId": "example.greeting"}]}}))
        (self.repo / "deep" / "a" / "b").mkdir(parents=True)
        (self.repo / "deep" / "a" / "b" / "pentad-layout.json").write_text("{}")
        (self.repo / "broken").mkdir()
        (self.repo / "broken" / "pentad-layout.json").write_text("[1, 2]")
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "layout", cwd=self.repo)
        found = self.call({"operation": "inspect", "url": self.url})
        self.assertTrue(found["ok"], found)
        self.assertEqual([item["path"] for item in found["layouts"]], [""], "three levels down and non-objects are not layouts")
        self.assertEqual(found["layouts"][0]["layout"]["name"], "Desk")

    def test_a_repository_with_only_a_layout_is_looked_up(self):
        git("rm", "-r", "-q", "greeting", cwd=self.repo)
        (self.repo / "pentad-layout.json").write_text(json.dumps({"format": "pentad-layout", "version": 1, "name": "Only"}))
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "only a layout", cwd=self.repo)
        found = self.call({"operation": "inspect", "url": self.url})
        self.assertTrue(found["ok"], found)
        self.assertEqual((found["widgets"], found["layouts"][0]["layout"]["name"]), ([], "Only"))

    def test_a_hand_made_widget_is_never_replaced_or_removed(self):
        target = Path(self.env["XDG_CONFIG_HOME"]) / "pentad/plugins/example.greeting"
        target.mkdir(parents=True)
        (target / "manifest.json").write_text("{}")
        found = self.call({"operation": "inspect", "url": self.url})
        reply = self.call({"operation": "install", "token": found["token"], "path": "greeting", "replace": True})
        self.assertEqual(reply["reason"], "exists-local")
        self.assertEqual(self.call({"operation": "remove", "id": "example.greeting"})["reason"], "not-installed")
        self.assertTrue(target.exists())

    def test_symlinks_and_bad_input_are_refused(self):
        os.symlink("/etc/passwd", self.repo / "greeting" / "secret")
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "link", cwd=self.repo)
        found = self.call({"operation": "inspect", "url": self.url})
        reply = self.call({"operation": "install", "token": found["token"], "path": "greeting"})
        # The clone checks links out as plain files holding the target path, so nothing points outside.
        copied = Path(self.env["XDG_CONFIG_HOME"]) / "pentad/plugins/example.greeting/secret"
        self.assertTrue(reply["ok"], reply)
        self.assertFalse(copied.is_symlink())
        self.assertEqual(copied.read_text(), "/etc/passwd")
        with tempfile.TemporaryDirectory() as tree:
            os.symlink("/etc/passwd", Path(tree) / "link")
            with self.assertRaises(widgets.WidgetError):
                widgets.check_tree(Path(tree))
        self.assertEqual(self.call({"operation": "install", "token": "../x", "path": ""})["reason"], "invalid")
        again = self.call({"operation": "inspect", "url": self.url})
        self.assertEqual(self.call({"operation": "install", "token": again["token"], "path": "../.."})["reason"], "invalid")
        widgets.valid_url = self.real_valid
        self.assertEqual(self.call({"operation": "inspect", "url": "file:///etc"})["reason"], "invalid-url")
        self.assertEqual(self.call({"operation": "inspect", "url": "git@github.com:a/b.git"})["reason"], "invalid-url")
        self.assertEqual(self.call({"operation": "inspect", "url": "https://example.org/x", "ref": "--upload-pack=x"})["reason"],
                         "invalid-ref")

    def test_personal_git_configuration_is_ignored(self):
        # A URL rewrite from ~/.gitconfig would send the clone somewhere else (or to a refused protocol).
        home = Path(self.env["HOME"])
        home.mkdir(parents=True, exist_ok=True)
        (home / ".gitconfig").write_text('[url "file:///nonexistent/"]\n\tinsteadOf = ' + self.url + "\n")
        with patch.dict(os.environ, {"HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config")}):
            os.environ.pop("GIT_CONFIG_GLOBAL", None)
            found = self.call({"operation": "inspect", "url": self.url})
        self.assertTrue(found["ok"], found)

    def test_an_oversized_manifest_is_not_a_widget(self):
        (self.repo / "greeting" / "manifest.json").write_text(json.dumps({
            "id": "example.greeting", "name": "Greeting", "version": "1.0.0", "apiVersion": 1, "entry": "View.qml",
            "padding": "x" * (widgets.MAX_MANIFEST + 1)}))
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "large", cwd=self.repo)
        self.assertEqual(self.call({"operation": "inspect", "url": self.url})["reason"], "no-widget")

    def test_a_repository_without_a_widget_says_so(self):
        empty = Path(self.tmp.name) / "empty"
        empty.mkdir()
        git("init", "-q", "-b", "main", cwd=empty)
        (empty / "README.md").write_text("hi")
        git("add", "-A", cwd=empty)
        git("commit", "-q", "-m", "x", cwd=empty)
        self.assertEqual(self.call({"operation": "inspect", "url": empty.as_uri()})["reason"], "no-widget")


class RequiresTests(unittest.TestCase):
    """`commands` and `install-packages`, against a fake pacman and pkexec."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.bin = Path(self.tmp.name) / "bin"
        self.bin.mkdir()
        self.log = Path(self.tmp.name) / "pacman.log"
        self.env = {"HOME": self.tmp.name, "PATH": str(self.bin)}

    def tearDown(self):
        self.tmp.cleanup()

    def tool(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def fake_system(self, known=("gallery-dl", "ffmpeg"), pkexec_exit=None):
        known_list = " ".join(known)
        self.tool("pacman", f'''echo "$*" >> "{self.log}"
if [ "$1" = -Si ]; then shift; [ "$1" = -- ] && shift
  for p in "$@"; do case " {known_list} " in *" $p "*) ;; *) echo "error: package '$p' was not found" >&2; exit 1 ;; esac; done
  exit 0
fi
exit 0''')
        if pkexec_exit is None:
            self.tool("pkexec", f'PATH="{self.bin}:$PATH" exec "$@"')
        else:
            self.tool("pkexec", f"exit {pkexec_exit}")

    def call(self, request):
        out = io.StringIO()
        widgets.main(io.StringIO(json.dumps(request) + "\n"), out, self.env)
        return json.loads(out.getvalue())

    def test_commands_reports_what_is_on_path(self):
        self.tool("yt-dlp", "exit 0")
        reply = self.call({"operation": "commands", "commands": ["yt-dlp", "gallery-dl"]})
        self.assertEqual(reply, {"ok": True, "present": {"yt-dlp": True, "gallery-dl": False}})

    def test_commands_refuses_paths_and_options(self):
        for bad in (["../sh"], ["-x"], ["a b"], "yt-dlp", [1]):
            self.assertEqual(self.call({"operation": "commands", "commands": bad})["reason"], "invalid", bad)

    def test_install_runs_pacman_once_through_pkexec(self):
        self.fake_system()
        reply = self.call({"operation": "install-packages", "packages": ["gallery-dl", "ffmpeg"]})
        self.assertEqual(reply, {"ok": True, "packages": ["gallery-dl", "ffmpeg"]})
        lines = self.log.read_text().splitlines()
        self.assertEqual(lines, ["-Si -- gallery-dl ffmpeg", "-S --needed --noconfirm -- gallery-dl ffmpeg"])

    def test_install_refuses_names_pacman_would_read_as_options(self):
        self.fake_system()
        for bad in (["--overwrite=*"], ["Bad"], [], ["a", "a"], "gallery-dl", ["x"] * 17):
            self.assertEqual(self.call({"operation": "install-packages", "packages": bad})["reason"], "invalid-package", bad)
        self.assertFalse(self.log.exists())

    def test_the_root_script_refuses_options_on_its_own(self):
        done = subprocess.run(["/bin/sh", "-c", widgets.PACKAGES_SCRIPT, "pentad-packages", "--overwrite=*"], capture_output=True,
                              env={"PATH": str(self.bin)})
        self.assertEqual(done.returncode, 64)

    def test_unknown_package_is_not_installed(self):
        self.fake_system()
        reply = self.call({"operation": "install-packages", "packages": ["not-a-package"]})
        self.assertEqual(reply["reason"], "not-found")
        self.assertNotIn("--needed", self.log.read_text())

    def test_cancelled_password_and_missing_tools(self):
        self.fake_system(pkexec_exit=126)
        self.assertEqual(self.call({"operation": "install-packages", "packages": ["gallery-dl"]})["reason"], "denied")
        (self.bin / "pkexec").unlink()
        self.assertEqual(self.call({"operation": "install-packages", "packages": ["gallery-dl"]})["reason"], "no-pkexec")
        (self.bin / "pacman").unlink()
        self.assertEqual(self.call({"operation": "install-packages", "packages": ["gallery-dl"]})["reason"], "no-pacman")


if __name__ == "__main__":
    unittest.main()
