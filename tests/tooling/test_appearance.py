import importlib.util
import io
import json
import os
import subprocess
import time
from types import SimpleNamespace
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_appearance", ROOT / "tools/pentad_appearance.py")
appearance = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = appearance
SPEC.loader.exec_module(appearance)


class FakeSettings:
    def __init__(self, values, refuse=(), schemes=("default", "prefer-dark", "prefer-light")):
        self.values = dict(values)
        self.refuse = set(refuse)
        self.writes = []
        self.schemes = schemes

    def scheme_values(self):
        return None if self.schemes is None else set(self.schemes)

    def get(self, key):
        return self.values.get(key)

    def set(self, key, value):
        if (key, value) in self.refuse:
            return False
        self.writes.append((key, value))
        self.values[key] = value
        return True


class GtkThemeTests(unittest.TestCase):
    def test_switches_only_between_installed_variants(self):
        available = {"Adwaita", "Adwaita-dark", "Orchis", "Orchis-Dark", "Lonely"}
        self.assertEqual(appearance.gtk_theme_for("Adwaita", "dark", available), "Adwaita-dark")
        self.assertEqual(appearance.gtk_theme_for("Adwaita-dark", "light", available), "Adwaita")
        self.assertEqual(appearance.gtk_theme_for("Orchis", "dark", available), "Orchis-Dark")
        self.assertEqual(appearance.gtk_theme_for("Orchis-Dark", "light", available), "Orchis")
        self.assertEqual(appearance.gtk_theme_for("Lonely", "dark", available), "Lonely", "no dark variant: left alone")
        self.assertEqual(appearance.gtk_theme_for("Gone-dark", "light", available), "Gone-dark", "light variant missing")
        self.assertEqual(appearance.gtk_theme_for("Orchis-Dark", "dark", available), "Orchis-Dark")

    def test_installed_themes_need_a_gtk3_folder(self):
        with tempfile.TemporaryDirectory() as home:
            (Path(home) / ".themes/Nord/gtk-3.0").mkdir(parents=True)
            (Path(home) / ".themes/Nord-dark/gtk-2.0").mkdir(parents=True)
            names = appearance.installed_themes({"HOME": home, "XDG_DATA_DIRS": home + "/none"})
        self.assertIn("Nord", names)
        self.assertNotIn("Nord-dark", names)
        self.assertIn("Adwaita-dark", names)


class ApplyTests(unittest.TestCase):
    def test_dark_sets_scheme_and_theme_once(self):
        settings = FakeSettings({"color-scheme": "default", "gtk-theme": "Adwaita"})
        result = appearance.apply("dark", settings, {"Adwaita", "Adwaita-dark"})
        self.assertEqual(result, {"ok": True, "changed": ["color-scheme", "gtk-theme"], "reason": ""})
        again = appearance.apply("dark", settings, {"Adwaita", "Adwaita-dark"})
        self.assertEqual(again["changed"], [], "nothing is written when the values already match")

    def test_modern_default_requires_explicit_prefer_light_readback(self):
        settings = FakeSettings({"color-scheme": "default", "gtk-theme": "Custom"})
        result = appearance.apply("light", settings, set())
        self.assertTrue(result["ok"])
        self.assertEqual(settings.writes, [("color-scheme", "prefer-light")])
        self.assertEqual(settings.values["color-scheme"], "prefer-light")

    def test_legacy_default_is_best_effort_but_never_confirmed_light(self):
        for start in ("prefer-dark", "default"):
            settings = FakeSettings({"color-scheme": start, "gtk-theme": "Custom"}, schemes=("default", "prefer-dark"))
            result = appearance.apply("light", settings, set())
            self.assertFalse(result["ok"])
            self.assertEqual(result["reason"], "legacy-default")
            self.assertEqual(settings.values["color-scheme"], "default")
            self.assertEqual(settings.values["gtk-theme"], "Custom")

    def test_modern_refusal_or_unreadable_enum_never_infers_legacy_default(self):
        for schemes in (("default", "prefer-light", "prefer-dark"), None):
            settings = FakeSettings({"color-scheme": "prefer-dark", "gtk-theme": "Custom"},
                                    refuse={("color-scheme", "prefer-light")}, schemes=schemes)
            result = appearance.apply("light", settings, set())
            self.assertFalse(result["ok"])
            self.assertEqual(result["reason"], "refused")
            self.assertEqual(settings.values["color-scheme"], "prefer-dark")
            self.assertEqual(settings.writes, [])

    def test_modern_default_readback_after_claimed_write_is_failure(self):
        class LyingSettings(FakeSettings):
            def set(self, key, value): return True
        settings = LyingSettings({"color-scheme": "default", "gtk-theme": "Custom"})
        self.assertEqual(appearance.apply("light", settings, set())["reason"], "readback")

    def test_missing_schema_is_reported(self):
        self.assertEqual(appearance.apply("dark", FakeSettings({}), set())["reason"], "no-schema")

    def test_missing_gsettings_is_not_an_error(self):
        out = io.StringIO()
        with redirect_stdout(out):
            code = appearance.main(["x", "dark"], {"PATH": "/nonexistent"})
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out.getvalue())["reason"], "missing")

    def test_bad_arguments(self):
        self.assertEqual(appearance.main(["x", "sepia"], {"PATH": ""}), 2)

    def test_actual_gsettings_range_parser_requires_complete_valid_enum(self):
        settings = appearance.Settings('/unused')
        def read(text, code=0):
            settings.run = lambda _args: SimpleNamespace(stdout=text, returncode=code)
            return settings.scheme_values()
        self.assertEqual(read("enum\n'default'\n'prefer-dark'\n'prefer-light'\n"), {'default', 'prefer-dark', 'prefer-light'})
        self.assertEqual(read("enum\n'default'\n'prefer-dark'\n"), {'default', 'prefer-dark'})
        for bad in ("", "enum\n'default'\n", "enum\n'default'\nprefer-dark\n", "enum\n'default'\n'prefer-dark'\nwarning\n", "enum\n'default'\n'prefer-dark'\n'default'\n", "range\n'default'\n'prefer-dark'\n"):
            self.assertIsNone(read(bad), bad)
        self.assertIsNone(read("enum\n'default'\n'prefer-dark'\n", 1))

    def test_report_only_confirms_readback_and_refusal(self):
        class LyingSettings(FakeSettings):
            def set(self, key, value):
                self.writes.append((key, value))
                return True
        result = appearance.apply('dark', LyingSettings({'color-scheme': 'default', 'gtk-theme': 'Adwaita'}), {'Adwaita', 'Adwaita-dark'})
        self.assertFalse(result['ok'])
        self.assertEqual(result['reason'], 'readback')
        for refused, reason in [({('color-scheme', 'prefer-dark')}, 'refused'), ({('gtk-theme', 'Adwaita-dark')}, 'refused-gtk')]:
            settings = FakeSettings({'color-scheme': 'default', 'gtk-theme': 'Adwaita'}, refuse=refused)
            result = appearance.apply('dark', settings, {'Adwaita', 'Adwaita-dark'})
            self.assertFalse(result['ok'])
            self.assertEqual(result['reason'], reason)

    def test_explicit_unpaired_gtk_theme_is_untouched(self):
        settings = FakeSettings({'color-scheme': 'default', 'gtk-theme': 'MyCustomTheme'})
        result = appearance.apply('dark', settings, {'MyCustomTheme'})
        self.assertTrue(result['ok'])
        self.assertEqual(settings.writes, [('color-scheme', 'prefer-dark')])


class ProcessSyncTests(unittest.TestCase):
    # Genuine subprocesses exercising the actual helper CLI and its cross-process lock; gsettings
    # is a private executable fixture touching only synthetic state under TemporaryDirectory.
    def prepare(self, folder):
        runtime = folder / 'runtime'
        runtime.mkdir(mode=0o700)
        executable = folder / 'gsettings'
        executable.write_text('#!' + sys.executable + '\n' + r"""
import os, json, sys, time
from pathlib import Path
root = Path(os.environ['FAKE_THEME_DIR'])
state = root / 'settings.json'
args = sys.argv[1:]
with (root/'events').open('a') as log:
    log.write(' '.join(args) + '\n')
if args[0] == 'set' and args[2:] == ['color-scheme','prefer-dark']:
    (root/'started').touch()
    until = time.monotonic() + 4
    while not (root/'release').exists() and time.monotonic() < until:
        time.sleep(.02)
    if not (root/'release').exists(): sys.exit(4)
values = json.loads(state.read_text())
if args[0] == 'get':
    print(repr(values[args[2]]))
elif args[0] == 'range':
    print("enum\n'default'\n'prefer-dark'\n'prefer-light'")
else:
    values[args[2]] = args[3]
    tmp = root / ('settings-' + str(os.getpid()))
    tmp.write_text(json.dumps(values)); tmp.replace(state)
    if args[2:] == ['color-scheme','prefer-dark']:
        (root/'old-write-complete').touch()
""")
        executable.chmod(0o700)
        (folder/'settings.json').write_text(json.dumps({'color-scheme': 'default', 'gtk-theme': 'Adwaita'}))
        return {**os.environ, 'PATH': str(folder), 'XDG_RUNTIME_DIR': str(runtime), 'FAKE_THEME_DIR': str(folder), 'HOME': str(folder), 'XDG_DATA_DIRS': str(folder/'none')}

    def launch(self, mode, env, parent=None):
        command = [sys.executable, '-I', str(ROOT/'tools/pentad_appearance.py'), mode, '--parent-pid', str(os.getpid() if parent is None else parent)]
        return subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def wait_marker(self, path):
        until = time.monotonic() + 3
        while time.monotonic() < until and not path.exists(): time.sleep(.02)
        self.assertTrue(path.exists(), str(path))

    def report(self, child):
        out, err = child.communicate(timeout=10)
        self.assertEqual(child.returncode, 0, err)
        return json.loads(out)

    def serialize(self, kill_old):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp); env = self.prepare(folder); old = newer = None
            try:
                old = self.launch('dark', env)
                self.wait_marker(folder/'started')
                if kill_old:
                    old.kill(); old.wait(timeout=2)
                previous = (folder/'events').read_text()
                newer = self.launch('light', env)
                time.sleep(.25)
                self.assertEqual((folder/'events').read_text(), previous, 'new helper starts no gsettings while old write is in flight')
                (folder/'release').touch()
                report = self.report(newer)
                if not kill_old:
                    self.assertTrue(self.report(old)['verified'])
                else:
                    old.communicate(timeout=3)
                self.wait_marker(folder/'old-write-complete')
                self.assertTrue(report['ok'] and report['verified'])
                self.assertEqual(report['appearance'], 'light')
                self.assertEqual(report['scope'], 'gnome-interface')
                self.assertEqual(json.loads((folder/'settings.json').read_text()), {'color-scheme': 'prefer-light', 'gtk-theme': 'Adwaita'})
                writes = [line for line in (folder/'events').read_text().splitlines() if line.startswith('set ')]
                self.assertLess(writes.index('set org.gnome.desktop.interface color-scheme prefer-dark'), writes.index('set org.gnome.desktop.interface color-scheme prefer-light'))
            finally:
                (folder/'release').touch()
                for child in (old, newer):
                    if child is None: continue
                    if child.poll() is None: child.kill()
                    child.communicate(timeout=5)

    def test_actual_helper_concurrent_old_dark_new_light_is_serialized(self):
        self.serialize(kill_old=False)

    def test_cancelled_helper_keeps_already_dispatched_child_in_lane_until_exit(self):
        self.serialize(kill_old=True)

    def test_stale_parent_and_unsafe_runtime_never_execute_gsettings(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp); env = self.prepare(folder)
            child = self.launch('dark', env, parent=1000000000)
            self.assertEqual(self.report(child)['reason'], 'cancelled')
            self.assertFalse((folder/'events').exists())
            lock = Path(env['XDG_RUNTIME_DIR']) / appearance.LOCK_NAME
            victim = folder/'untouched'; victim.write_text('unchanged')
            lock.symlink_to(victim)
            child = self.launch('dark', env)
            self.assertEqual(self.report(child)['reason'], 'unsafe-runtime')
            self.assertEqual(victim.read_text(), 'unchanged')
            self.assertFalse((folder/'events').exists())
            env.pop('XDG_RUNTIME_DIR')
            self.assertEqual(self.report(self.launch('dark', env))['reason'], 'unsafe-runtime')
            self.assertFalse((folder/'events').exists())


if __name__ == "__main__":
    unittest.main()
