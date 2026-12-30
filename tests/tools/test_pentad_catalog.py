import json
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.append(str(Path(__file__).resolve().parents[2] / "tools"))
import pentad_catalog as catalog
import pentad_widgets as widgets
import pentad_game_adapters as adapters


def entry(**changes):
    value = {"id": "example.clock", "kind": "widget", "name": "Clock", "summary": "A small clock", "author": "Example",
             "url": "https://example.org/catalog", "path": "", "commit": "a" * 40, "license": "MIT", "spotlight": False}
    return dict(value, **changes)


def encoded(entries):
    return json.dumps({"schemaVersion": 1, "entries": entries}).encode()


class ValidationTests(unittest.TestCase):
    def test_partial_index_and_limits(self):
        good = entry()
        bad = [dict(good, kind="future"), dict(good, name="<script>"), dict(good, path="../escape"),
               dict(good, url="https://user@example.org/repo"), dict(good, commit="main"),
               dict(good, commit="0" * 40), dict(good, icon=123)]
        self.assertEqual(catalog.parse_index(encoded(bad + [good, good]))["entries"], [good])
        for raw in [b" " * (catalog.MAX_INDEX + 1), encoded([good] * 1001), b'{"schemaVersion":2,"entries":[]}']:
            with self.assertRaises(catalog.Error):
                catalog.parse_index(raw)
        self.assertFalse(catalog.valid_entry(entry(commit="0" * 40)))

    def test_theme_allow_list(self):
        theme = {"schemaVersion": 1, "id": "example.look", "name": "Look", "theme": {"accent": "#ABCDEF"}}
        self.assertEqual(catalog.validate_theme(theme), theme)
        for look in [{"command": "example"}, {"reducedMotion": False}, {"appThemes": True}, {"accent": "red"}, {"fontFamily": "Bad;Font"}]:
            with self.assertRaises(catalog.Error):
                catalog.validate_theme(dict(theme, theme=look))

    def test_translation_rules_match_shipped_catalogs(self):
        folder = Path(__file__).resolve().parents[2] / "quickshell/catalogs"
        for path in folder.glob("*.json"):
            if path.name != "index.json":
                catalog.validate_translation(json.loads(path.read_text()))
        value = {"name": "Test", "locale": "xx_XX", "plural": "one-other", "messages": {"Open {name}": "Open {unknown}"}}
        with self.assertRaises(catalog.Error):
            catalog.validate_translation(value)
        value["messages"] = {"{count} files": {"few": "{count} files"}}
        with self.assertRaises(catalog.Error):
            catalog.validate_translation(value)


class RefreshTests(unittest.TestCase):
    def test_symlinked_cache_home_can_use_the_bundled_copy(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            (base / "dotfiles").mkdir()
            (base / ".cache").symlink_to(base / "dotfiles", target_is_directory=True)
            bundle = base / "bundle.json"
            bundle.write_bytes(encoded([entry()]))
            def unavailable():
                raise OSError("offline")
            reply = catalog.refresh({}, {"HOME": str(base)}, fetcher=unavailable, now=lambda: 4000, bundle=bundle)
            self.assertTrue(reply["offline"])
            self.assertEqual(reply["entries"], [entry()])
            self.assertTrue((base / "dotfiles/pentad/catalog/refresh.json").is_file())

    def test_offline_without_cache_uses_the_bundled_copy(self):
        with tempfile.TemporaryDirectory() as temporary:
            env = {"XDG_CACHE_HOME": temporary}
            bundle = Path(temporary) / "bundle.json"
            bundle.write_bytes(encoded([entry()]))
            def unavailable():
                raise OSError("offline")
            reply = catalog.refresh({}, env, fetcher=unavailable, now=lambda: 4000, bundle=bundle)
            self.assertTrue(reply["offline"])
            self.assertEqual(reply["entries"], [entry()])

    def test_two_pages_share_one_refresh_lock(self):
        with tempfile.TemporaryDirectory() as temporary:
            env = {"XDG_CACHE_HOME": temporary}
            bundle = Path(temporary) / "bundle.json"
            bundle.write_bytes(encoded([entry()]))
            calls = []
            def other():
                calls.append("other")
                return encoded([])
            def first():
                calls.append("first")
                catalog.refresh({}, env, fetcher=other, now=lambda: 4000, bundle=bundle)
                return encoded([entry()])
            catalog.refresh({}, env, fetcher=first, now=lambda: 4000, bundle=bundle)
            self.assertEqual(calls, ["first"])

    def test_large_valid_index_can_be_read_back_from_the_cache(self):
        entries = [entry(id=f"example.package-{i}", summary="s" * 180, author="a" * 80,
                         name="n" * 64, url="https://example.org/" + "p" * 200) for i in range(700)]
        raw = json.dumps({"schemaVersion": 1, "entries": entries}, separators=(",", ":")).encode()
        self.assertLessEqual(len(raw), catalog.MAX_INDEX)
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            bundle = base / "bundle.json"
            bundle.write_bytes(encoded([entry()]))
            env = {"XDG_CACHE_HOME": str(base)}
            catalog.refresh({}, env, fetcher=lambda: raw, now=lambda: 4000, bundle=bundle)
            reply = catalog.refresh({}, env, fetcher=lambda: self.fail("Throttled"), now=lambda: 4100, bundle=bundle)
            self.assertEqual(len(reply["entries"]), len(entries))

    def test_cache_offline_throttle_and_recovery(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            env = {"XDG_CACHE_HOME": str(base / "cache")}
            bundle = base / "bundle.json"
            bundle.write_bytes(encoded([entry()]))
            calls = []
            def fetch():
                calls.append(True)
                return encoded([entry(name="New clock")])
            first = catalog.refresh({}, env, fetcher=fetch, now=lambda: 4000, bundle=bundle)
            self.assertEqual(first["entries"][0]["name"], "New clock")
            self.assertFalse(first["offline"])
            catalog.refresh({}, env, fetcher=fetch, now=lambda: 5000, bundle=bundle)
            self.assertEqual(len(calls), 1)
            def offline():
                calls.append(True)
                raise OSError("offline")
            saved = catalog.refresh({}, env, fetcher=offline, now=lambda: 8000, bundle=bundle)
            self.assertTrue(saved["offline"])
            self.assertEqual(saved["entries"][0]["name"], "New clock")
            catalog.refresh({}, env, fetcher=offline, now=lambda: 8100, bundle=bundle)
            self.assertEqual(len(calls), 2)
            bad = catalog.refresh({}, env, fetcher=lambda: b'{"schemaVersion":9}', now=lambda: 12000, bundle=bundle)
            self.assertEqual(bad["entries"], saved["entries"])
            invalid = catalog.refresh({}, env, fetcher=lambda: encoded([entry(path="../outside")]), now=lambda: 16000, bundle=bundle)
            self.assertEqual(invalid["entries"], saved["entries"])
            self.assertTrue(invalid["offline"])
            recovered = catalog.refresh({}, env, fetcher=fetch, now=lambda: 20000, bundle=bundle)
            self.assertFalse(recovered["offline"])


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.base = Path(self.temporary.name)
        self.env = {"HOME": str(self.base / "home"), "XDG_CONFIG_HOME": str(self.base / "config"),
                    "XDG_CACHE_HOME": str(self.base / "cache"), "XDG_DATA_HOME": str(self.base / "data"),
                    "XDG_STATE_HOME": str(self.base / "state"), "PATH": os.environ.get("PATH", "")}
        self.repo = self.base / "repo"
        self.repo.mkdir()
        self.git("init", "-q", "-b", "main")
        self.write("manifest.json", {"id": "example.clock", "name": "Clock", "version": "1.0.0", "apiVersion": 1,
                                     "entry": "View.qml", "allowedSlots": ["system"]})
        (self.repo / "View.qml").write_text("import QtQuick\nItem {}\n")
        self.commit = self.save()
        original = widgets.run_git
        def local(args, cwd=None):
            return original([self.repo.as_uri() if arg == "https://example.org/catalog" else arg for arg in args], cwd)
        self.protocol = patch.object(widgets, "ALLOWED_PROTOCOL", "file")
        self.git_patch = patch.object(widgets, "run_git", local)
        self.protocol.start()
        self.git_patch.start()
        self.addCleanup(self.temporary.cleanup)
        self.addCleanup(self.protocol.stop)
        self.addCleanup(self.git_patch.stop)

    def git(self, *args):
        return subprocess.run(["git", "-c", "user.name=Example", "-c", "user.email=example@example.org", *args],
                              cwd=self.repo, capture_output=True, text=True, check=True, timeout=10).stdout.strip()

    def save(self):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "Fixture")
        return self.git("rev-parse", "HEAD")

    def write(self, name, value):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(value))

    def inspect(self, **changes):
        return catalog.inspect({"entry": entry(commit=self.commit, **changes)}, self.env)

    def install(self, reply, **changes):
        return catalog.install(dict(token=reply["token"], kind=reply["entry"]["kind"], consent=reply["consent"],
                                    hash=reply.get("hash", ""), **changes), self.env)

    def test_program_evidence_is_read_only_and_bounded(self):
        manifest = json.loads((self.repo / "manifest.json").read_text())
        manifest["requires"] = [{"command": "git"}, {"command": "pentad-nonexistent-fixture"}, {"command": "../unsafe"}]
        self.write("manifest.json", manifest)
        self.commit = self.save()
        found = self.inspect()
        self.assertEqual(found["programs"], {"git": True, "pentad-nonexistent-fixture": False})
        self.assertFalse((widgets.plugins_root(self.env) / "example.clock").exists())

    def test_pinned_commit_survives_a_moved_branch_and_marks_source(self):
        first = self.commit
        self.write("manifest.json", {"id": "example.changed", "entry": "View.qml"})
        self.save()
        found = self.inspect()
        self.assertEqual(found["manifest"]["id"], "example.clock")
        self.assertTrue(self.install(found)["ok"])
        marker = widgets.read_marker(widgets.plugins_root(self.env) / "example.clock")
        self.assertEqual(marker["commit"], first)
        self.assertTrue(marker["catalog"])
        with self.assertRaisesRegex(catalog.Error, "catalog-update"):
            widgets.update({"id": "example.clock"}, self.env)

    def test_unavailable_commit_and_mismatched_id_are_refused(self):
        with self.assertRaises(catalog.Error):
            catalog.inspect({"entry": entry(commit="f" * 40)}, self.env)
        with self.assertRaisesRegex(catalog.Error, "wrong-id"):
            self.inspect(id="example.other")

    def test_git_symlinks_are_refused_even_when_checked_out_as_plain_files(self):
        (self.repo / "linked").symlink_to("View.qml")
        self.commit = self.save()
        with self.assertRaisesRegex(catalog.Error, "symlink"):
            self.inspect()

    def test_changed_content_after_consent_is_refused(self):
        found = self.inspect()
        tree = widgets.clones_root(self.env) / found["token"] / "tree"
        (tree / "View.qml").write_text("changed")
        with self.assertRaisesRegex(catalog.Error, "consent-changed"):
            self.install(found)

    def test_changed_content_during_copy_is_refused(self):
        found = self.inspect()
        copytree = widgets.shutil.copytree
        def changed(source, staging, **kwargs):
            (source / "View.qml").write_text("different content")
            return copytree(source, staging, **kwargs)
        with patch.object(widgets.shutil, "copytree", changed):
            with self.assertRaisesRegex(catalog.Error, "consent-changed"):
                self.install(found)
        self.assertFalse((widgets.plugins_root(self.env) / "example.clock").exists())

    def test_selected_folder_cannot_be_replaced_by_a_link(self):
        self.write("clock/manifest.json", {"id": "example.clock", "entry": "View.qml"})
        self.commit = self.save()
        found = self.inspect(path="clock")
        tree = widgets.clones_root(self.env) / found["token"] / "tree"
        (tree / "clock").rename(tree / "other")
        (tree / "clock").symlink_to("other", target_is_directory=True)
        with self.assertRaisesRegex(catalog.Error, "symlink"):
            self.install(found)

    def test_from_a_link_cannot_replace_a_catalog_widget(self):
        self.install(self.inspect())
        (self.repo / "View.qml").write_text("different content")
        self.save()
        found = widgets.inspect({"url": entry()["url"]}, self.env)
        with self.assertRaisesRegex(catalog.Error, "catalog-update"):
            widgets.install({"token": found["token"], "path": "", "replace": True}, self.env)
        self.assertEqual((widgets.plugins_root(self.env) / "example.clock" / "View.qml").read_text(),
                         "import QtQuick\nItem {}\n")

    def test_catalog_update_preserves_files_added_to_a_widget(self):
        self.install(self.inspect())
        for filename in ("notes.txt", ".git"):
            with self.subTest(filename=filename):
                notes = widgets.plugins_root(self.env) / "example.clock" / filename
                notes.write_text("Mine")
                with self.assertRaisesRegex(catalog.Error, "exists-local"):
                    self.install(self.inspect())
                self.assertEqual(notes.read_text(), "Mine")
                notes.unlink()

    def test_widget_from_an_earlier_release_or_with_bytecode_stays_managed(self):
        self.assertTrue(self.install(self.inspect())["ok"])
        folder = widgets.plugins_root(self.env) / "example.clock"
        cache = folder / "__pycache__"
        cache.mkdir()
        (cache / "clock.pyc").write_bytes(b"bytecode")
        self.assertFalse([item for item in catalog.installed({}, self.env)["installed"] if item["local"]])
        marker = json.loads((folder / widgets.MARKER).read_text())
        del marker["catalogHash"]
        (folder / widgets.MARKER).write_text(json.dumps(marker))
        self.assertTrue(self.install(self.inspect())["ok"])
        self.assertTrue(catalog.remove({"entry": entry(commit=self.commit)}, self.env)["ok"])

    def test_interrupted_widget_update_restores_the_installed_folder(self):
        self.install(self.inspect())
        target = widgets.plugins_root(self.env) / "example.clock"
        before = (target / "View.qml").read_text()
        (self.repo / "View.qml").write_text("replacement")
        self.commit = self.save()
        found = self.inspect()
        original = Path.rename
        interrupted = []
        def rename(source, destination):
            if Path(destination) == target and not interrupted:
                interrupted.append(True)
                raise catalog.Error("canceled")
            return original(source, destination)
        with patch.object(Path, "rename", rename):
            with self.assertRaisesRegex(catalog.Error, "canceled"):
                self.install(found)
        self.assertEqual((target / "View.qml").read_text(), before)

    def test_interrupted_widget_publish_undoes_the_rename(self):
        self.install(self.inspect())
        target = widgets.plugins_root(self.env) / "example.clock"
        before = (target / "View.qml").read_bytes()
        (self.repo / "View.qml").write_text("replacement")
        self.commit = self.save()
        found = self.inspect()
        original = Path.rename
        def rename(source, destination):
            moved = original(source, destination)
            if Path(destination) == target and source.name != ".example.clock.old":
                raise catalog.Error("canceled")
            return moved
        with patch.object(Path, "rename", rename), self.assertRaisesRegex(catalog.Error, "canceled"):
            self.install(found)
        self.assertEqual((target / "View.qml").read_bytes(), before)

    def test_git_timeout_ends_its_remote_helper_too(self):
        folder = self.base / "bin"
        folder.mkdir()
        child_file = self.base / "child.pid"
        program = folder / "git"
        program.write_text("#!" + sys.executable + "\n"
            "import os, subprocess, sys, time\n"
            "child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(20)'])\n"
            "with open(os.environ['PENTAD_CATALOG_TEST_CHILD'], 'w') as stream: stream.write(str(child.pid))\n"
            "time.sleep(20)\n")
        program.chmod(0o700)
        with patch.dict(os.environ, {"PATH": str(folder) + os.pathsep + os.environ.get("PATH", ""),
                                     "PENTAD_CATALOG_TEST_CHILD": str(child_file)}):
            with patch.object(widgets, "CLONE_TIMEOUT", 0.5):
                with self.assertRaisesRegex(catalog.Error, "timeout"):
                    widgets.run_git(["fixture"])
        self.assertTrue(child_file.is_file())
        child = int(child_file.read_text())
        state = Path("/proc") / str(child) / "stat"
        if state.exists():
            fields = state.read_text().split()
            if fields[2] != "Z":
                os.kill(child, signal.SIGKILL)  # Only the PID created by this fixture.
                self.fail("The request left its remote helper running")

    def test_widget_does_not_replace_a_handmade_folder(self):
        target = widgets.plugins_root(self.env) / "example.clock"
        target.mkdir(parents=True)
        (target / "View.qml").write_text("mine")
        with self.assertRaisesRegex(catalog.Error, "exists-local"):
            self.install(self.inspect())
        self.assertEqual((target / "View.qml").read_text(), "mine")

    def test_translation_preserves_handmade_and_edited_files(self):
        self.write("catalogs/xx.json", {"name": "Test", "locale": "xx_XX", "plural": "one-other", "messages": {"Open {name}": "[Open {name}]"}})
        self.commit = self.save()
        found = self.inspect(id="xx", kind="translation")
        target = catalog.data_file(found["entry"], self.env)
        target.parent.mkdir(parents=True)
        target.write_text("handmade")
        with self.assertRaisesRegex(catalog.Error, "exists-local"):
            self.install(found)
        self.assertEqual(target.read_text(), "handmade")
        target.unlink()
        self.assertTrue(self.install(found)["ok"])
        self.assertEqual(catalog.installed({}, self.env)["installed"][0]["kind"], "translation")
        target.write_text("edited")
        with self.assertRaisesRegex(catalog.Error, "exists-local"):
            catalog.remove({"entry": found["entry"]}, self.env)
        with self.assertRaisesRegex(catalog.Error, "exists-local"):
            self.install(self.inspect(id="xx", kind="translation"))
        self.assertEqual(target.read_text(), "edited")

    def test_translation_language_tags_keep_the_shells_existing_spelling(self):
        self.write("catalogs/xx-YY.json", {"name": "Test", "locale": "xx_YY", "plural": "one-other", "messages": {"Open": "[Open]"}})
        self.commit = self.save()
        found = self.inspect(id="xx-YY", kind="translation")
        self.assertTrue(self.install(found)["ok"])
        self.assertTrue(catalog.data_file(found["entry"], self.env).is_file())
        self.assertTrue(catalog.remove({"entry": found["entry"]}, self.env)["ok"])

    def test_interrupted_data_install_does_not_leave_an_unmanaged_file(self):
        self.write("catalogs/xx.json", {"name": "Test", "locale": "xx_XX", "plural": "one-other", "messages": {"Open": "[Open]"}})
        self.commit = self.save()
        found = self.inspect(id="xx", kind="translation")
        original = catalog.atomic_json
        def interrupted(path, value):
            if path.parent == catalog.managed_root(self.env):
                raise catalog.Error("canceled")
            original(path, value)
        with patch.object(catalog, "atomic_json", interrupted):
            with self.assertRaisesRegex(catalog.Error, "canceled"):
                self.install(found)
        self.assertFalse(catalog.data_file(found["entry"], self.env).exists())
        self.assertTrue(self.install(found)["ok"])

    def test_interrupted_ownership_write_cannot_strand_a_translation(self):
        self.write("catalogs/xx.json", {"name": "Test", "locale": "xx_XX", "plural": "one-other", "messages": {}})
        self.commit = self.save()
        found = self.inspect(id="xx", kind="translation")
        original = catalog.atomic_json
        class Crash(BaseException):
            pass
        def interrupted(path, value, **options):
            if path == catalog.record_file(found["entry"], self.env):
                raise Crash()
            original(path, value, **options)
        with patch.object(catalog, "atomic_json", interrupted), self.assertRaises(Crash):
            self.install(found)
        self.assertFalse(catalog.data_file(found["entry"], self.env).exists())
        self.assertTrue(self.install(found)["ok"])

    def test_interrupted_translation_update_keeps_previous_ownership(self):
        filename = "catalogs/xx.json"
        value = {"name": "First", "locale": "xx_XX", "plural": "one-other", "messages": {}}
        self.write(filename, value)
        self.commit = self.save()
        first = self.inspect(id="xx", kind="translation")
        self.install(first)
        self.write(filename, dict(value, name="Second"))
        self.commit = self.save()
        found = self.inspect(id="xx", kind="translation")
        target = catalog.data_file(found["entry"], self.env)
        original = catalog.atomic_json
        def interrupted(path, content, **options):
            if path == target:
                raise catalog.Error("canceled")
            original(path, content, **options)
        with patch.object(catalog, "atomic_json", interrupted), self.assertRaisesRegex(catalog.Error, "canceled"):
            self.install(found)
        listed = catalog.installed({}, self.env)["installed"]
        self.assertEqual(listed[0]["commit"], first["entry"]["commit"])
        self.assertFalse(listed[0]["local"])
        self.assertEqual(json.loads(target.read_text())["name"], "First")
        self.assertTrue(self.install(found)["ok"])

    def test_translation_install_leaves_a_file_added_during_publication(self):
        self.write("catalogs/xx.json", {"name": "Test", "locale": "xx_XX", "plural": "one-other", "messages": {}})
        self.commit = self.save()
        found = self.inspect(id="xx", kind="translation")
        target = catalog.data_file(found["entry"], self.env)
        original = catalog.atomic_json
        def write(path, value, **options):
            if path == target:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("Mine")
            original(path, value, **options)
        with patch.object(catalog, "atomic_json", write), self.assertRaisesRegex(catalog.Error, "exists-local"):
            self.install(found)
        self.assertEqual(target.read_text(), "Mine")

    def test_theme_installs_data_only_can_reapply_and_remove(self):
        self.write("looks/theme/pentad-theme.json", {"schemaVersion": 1, "id": "example.look", "name": "Look", "theme": {"accent": "#ABCDEF"}})
        self.commit = self.save()
        found = self.inspect(id="example.look", kind="theme", path="looks/theme")
        self.install(found)
        listed = catalog.installed({}, self.env)["installed"]
        self.assertEqual(listed[0]["document"]["theme"], {"accent": "#ABCDEF"})
        self.assertEqual(list(catalog.data_file(found["entry"], self.env).parent.iterdir()), [catalog.data_file(found["entry"], self.env)])
        self.assertTrue(catalog.remove({"entry": found["entry"]}, self.env)["ok"])
        self.assertFalse(catalog.data_file(found["entry"], self.env).exists())

    def test_symlinked_user_folder_is_never_written(self):
        target = Path(self.env["XDG_CONFIG_HOME"]) / "pentad"
        target.mkdir(parents=True)
        elsewhere = self.base / "elsewhere"
        elsewhere.mkdir()
        (target / "themes").symlink_to(elsewhere, target_is_directory=True)
        self.write("pentad-theme.json", {"schemaVersion": 1, "id": "example.look", "name": "Look", "theme": {"appearance": "light"}})
        self.commit = self.save()
        with self.assertRaisesRegex(catalog.Error, "symlink"):
            self.install(self.inspect(id="example.look", kind="theme"))
        self.assertEqual(list(elsewhere.iterdir()), [])

    def test_symlinked_config_and_cache_homes_can_install_a_theme(self):
        config, cache = self.base / "settings", self.base / "cache-target"
        for key, target in [("XDG_CONFIG_HOME", config), ("XDG_CACHE_HOME", cache)]:
            target.mkdir()
            Path(self.env[key]).symlink_to(target, target_is_directory=True)
        self.write("pentad-theme.json", {"schemaVersion": 1, "id": "example.look", "name": "Look", "theme": {"appearance": "light"}})
        self.commit = self.save()
        found = self.inspect(id="example.look", kind="theme")
        self.assertTrue(self.install(found)["ok"])
        self.assertTrue((config / "pentad/themes/example.look/pentad-theme.json").is_file())
        self.assertFalse(catalog.installed({}, self.env)["installed"][0]["local"])
        self.assertTrue(catalog.remove({"entry": found["entry"]}, self.env)["ok"])

    def test_adapter_uses_existing_permission_hash_and_subfolder(self):
        self.write("adapter/manifest.json", {"adapterApi": 1, "id": "example.game", "name": "Example game", "version": "1.0.0",
              "games": ["window/example-game"], "docs": "https://example.org/docs", "sources": [{"id": "log", "type": "log", "path": "${home}/example-game/log.txt"}],
              "rules": [{"id": "win", "match": "Winner", "emit": {"kind": "win", "label": "Win", "weight": 1}}]})
        self.commit = self.save()
        found = self.inspect(id="example.game", kind="adapter", path="adapter")
        self.assertTrue(found["permissions"])
        self.assertTrue(found["hash"])
        request = {"token": found["token"], "kind": "adapter", "consent": found["consent"], "hash": "wrong"}
        with self.assertRaisesRegex(adapters.AdapterError, "consent-changed"):
            catalog.install(request, self.env)
        with patch.object(adapters, "prepare", return_value={"state": "game-missing"}):
            self.assertTrue(self.install(found)["ok"])
        marker = adapters.read_marker(adapters.adapters_root(self.env) / "example.game")
        self.assertEqual(marker["commit"], self.commit)
        found_from_link = adapters.inspect({"url": entry()["url"], "path": "adapter"}, self.env)
        with self.assertRaisesRegex(adapters.AdapterError, "catalog-update"):
            adapters.install({"token": found_from_link["token"], "hash": found_from_link["hash"], "replace": True}, self.env)
        with self.assertRaisesRegex(adapters.AdapterError, "catalog-update"):
            adapters.update({"id": "example.game"}, self.env)
        notes = adapters.adapters_root(self.env) / "example.game" / "notes.txt"
        notes.write_text("Mine")
        with self.assertRaisesRegex(catalog.Error, "exists-local"):
            self.install(self.inspect(id="example.game", kind="adapter", path="adapter"))
        self.assertEqual(notes.read_text(), "Mine")

    def test_unmanaged_adapter_link_install_and_update_keep_the_existing_flow(self):
        value = {"adapterApi": 1, "id": "example.game", "name": "Example game", "version": "1.0.0",
                 "games": ["window/example-game"], "docs": "https://example.org/docs",
                 "sources": [{"id": "log", "type": "log", "path": "${home}/example-game/log.txt"}],
                 "rules": [{"id": "win", "match": "Winner", "emit": {"kind": "win", "label": "Win", "weight": 1}}]}
        self.write("manifest.json", value)
        self.save()
        found = adapters.inspect({"url": entry()["url"]}, self.env)
        self.assertTrue(adapters.install({"token": found["token"], "hash": found["hash"]}, self.env)["ok"])
        self.write("manifest.json", dict(value, version="1.1.0"))
        updated = self.save()
        self.assertTrue(adapters.update({"id": value["id"]}, self.env)["changed"])
        marker = adapters.read_marker(adapters.adapters_root(self.env) / value["id"])
        self.assertEqual(marker["commit"], updated)
        self.assertFalse(marker["catalog"])


if __name__ == "__main__":
    unittest.main()
