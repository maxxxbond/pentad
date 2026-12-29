import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import patch
from pathlib import Path

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_hypr_plugin.py'

# A stand-in for hyprctl that keeps the loaded plugins in a file and can be told to refuse a load.
FAKE_HYPRCTL = textwrap.dedent('''\
    #!/usr/bin/env python3
    import json, os, sys
    store = os.environ["FAKE_HYPR_STORE"]
    loaded = json.load(open(store)) if os.path.exists(store) else []
    args = sys.argv[1:]
    if args[:1] == ["version"]:
        print(json.dumps({"commit": os.environ.get("FAKE_HYPR_COMMIT", "abc"), "tag": "v0.57.2"}))
    elif args[:2] == ["plugin", "list"]:
        print(json.dumps([{"name": name} for name in loaded]))
    elif args[:2] == ["plugin", "load"]:
        if os.environ.get("FAKE_HYPR_REFUSE"):
            print("error: version mismatch"); sys.exit(1)
        loaded.append("pentad-drag-ring" if "drag-ring" in args[2] else "pentad-drag-motion"); json.dump(loaded, open(store, "w")); print("ok")
    elif args[:2] == ["plugin", "unload"]:
        name = "pentad-drag-ring" if "drag-ring" in args[2] else "pentad-drag-motion"
        json.dump([n for n in loaded if n != name], open(store, "w")); print("ok")
''')

CMAKE = textwrap.dedent('''\
    cmake_minimum_required(VERSION 3.16)
    project(fake LANGUAGES CXX)
    add_library(fake SHARED plugin.cpp)
''')


@unittest.skipUnless(shutil.which('pkg-config') and (shutil.which('c++') or shutil.which('g++')), 'needs pkg-config and a C++ compiler')
class HyprPluginTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, True)
        # The helper finds its plugin source next to its own directory, as in the built shell.
        helpers = self.root / 'shell/helpers'
        helpers.mkdir(parents=True)
        shutil.copy(MODULE, helpers / MODULE.name)
        self.helper = helpers / MODULE.name
        source = self.root / 'shell/native/drag-motion'
        source.mkdir(parents=True)
        (source / 'CMakeLists.txt').write_text(CMAKE)
        (source / 'plugin.cpp').write_text('extern "C" int pentad_fake() { return 1; }\n')
        bin_dir = self.root / 'bin'
        bin_dir.mkdir()
        hyprctl = bin_dir / 'hyprctl'
        hyprctl.write_text(FAKE_HYPRCTL)
        hyprctl.chmod(hyprctl.stat().st_mode | stat.S_IEXEC)
        pc = self.root / 'pc'
        pc.mkdir()
        (pc / 'hyprland.pc').write_text('Name: hyprland\nDescription: fake\nVersion: 0.57.2\nCflags:\n')
        self.env = dict(os.environ, PATH=f'{bin_dir}:{os.environ["PATH"]}', PKG_CONFIG_PATH=str(pc),
                        HYPRLAND_INSTANCE_SIGNATURE='one', FAKE_HYPR_STORE=str(self.root / 'loaded.json'),
                        XDG_CACHE_HOME=str(self.root / 'cache'), XDG_STATE_HOME=str(self.root / 'state'))

    def call(self, request, **env):
        done = subprocess.run([sys.executable, '-I', str(self.helper)], input=json.dumps(request) + '\n',
                              capture_output=True, text=True, timeout=300, env=dict(self.env, **env), check=True)
        return json.loads(done.stdout)

    def state(self):
        return json.loads((self.root / 'state/pentad/hypr-plugins.json').read_text())

    def test_enable_builds_loads_and_disable_unloads(self):
        self.assertEqual(self.call({'operation': 'enable', 'plugin': 'drag-motion'}), {'ok': True, 'state': 'on'})
        built = list((self.root / 'cache/pentad/hypr-plugins/drag-motion').glob('*/*.so'))
        self.assertEqual(len(built), 1)
        self.assertEqual(self.state()['drag-motion']['pending'], 'one')
        self.assertEqual(self.call({'operation': 'status', 'plugin': 'drag-motion'})['state'], 'on')
        self.call({'operation': 'healthy', 'plugin': 'drag-motion'})
        self.assertNotIn('pending', self.state()['drag-motion'])
        self.assertEqual(self.call({'operation': 'disable', 'plugin': 'drag-motion'}), {'ok': True, 'state': 'off'})
        self.assertEqual(self.call({'operation': 'status', 'plugin': 'drag-motion'})['state'], 'off')

    def test_ring_and_motion_have_independent_lifetimes(self):
        source = self.root / 'shell/native/drag-motion'
        shutil.copy(source / 'plugin.cpp', source / 'ring.cpp')
        ring = {'plugin': 'drag-ring'}
        motion = {'plugin': 'drag-motion'}
        self.assertEqual(self.call(dict(ring, operation='enable'))['state'], 'on')
        self.assertEqual(self.call(dict(motion, operation='status'))['state'], 'off')
        self.assertEqual(self.call(dict(motion, operation='enable'))['state'], 'on')
        self.assertEqual(self.call(dict(motion, operation='disable'))['state'], 'off')
        self.assertEqual(self.call(dict(ring, operation='status'))['state'], 'on')
        self.assertEqual(self.call(dict(ring, operation='disable'))['state'], 'off')

    def test_a_new_hyprland_build_replaces_the_old_one(self):
        self.call({'operation': 'enable', 'plugin': 'drag-motion'})
        self.call({'operation': 'disable', 'plugin': 'drag-motion'})
        self.call({'operation': 'enable', 'plugin': 'drag-motion'}, FAKE_HYPR_COMMIT='def')
        self.assertEqual(len(list((self.root / 'cache/pentad/hypr-plugins/drag-motion').iterdir())), 1)

    def test_a_hyprland_that_ended_after_loading_keeps_the_plugin_off_until_forced(self):
        self.call({'operation': 'enable', 'plugin': 'drag-motion'})
        os.remove(self.root / 'loaded.json')  # Hyprland ended and forgot its plugins.
        reply = self.call({'operation': 'enable', 'plugin': 'drag-motion'}, HYPRLAND_INSTANCE_SIGNATURE='two')
        self.assertEqual(reply['reason'], 'crashed')
        forced = self.call({'operation': 'enable', 'plugin': 'drag-motion', 'force': True}, HYPRLAND_INSTANCE_SIGNATURE='two')
        self.assertEqual(forced, {'ok': True, 'state': 'on'})

    def test_a_refused_load_is_reported_and_not_counted_as_a_crash(self):
        reply = self.call({'operation': 'enable', 'plugin': 'drag-motion'}, FAKE_HYPR_REFUSE='1')
        self.assertEqual(reply['reason'], 'load-failed')
        self.assertIn('mismatch', reply['detail'])
        self.assertNotIn('pending', self.state()['drag-motion'])

    def test_missing_pieces_have_their_own_reasons(self):
        self.assertEqual(self.call({'operation': 'enable', 'plugin': 'drag-motion'}, HYPRLAND_INSTANCE_SIGNATURE='')['reason'], 'no-hyprland')
        self.assertEqual(self.call({'operation': 'enable', 'plugin': 'drag-motion'}, PKG_CONFIG_PATH='/nonexistent', PKG_CONFIG_LIBDIR='/nonexistent')['reason'], 'no-headers')
        self.assertEqual(self.call({'operation': 'enable', 'plugin': 'other'})['reason'], 'unknown-plugin')
        (self.root / 'shell/native/drag-motion/plugin.cpp').write_text('this is not C++\n')
        self.assertEqual(self.call({'operation': 'enable', 'plugin': 'drag-motion'})['reason'], 'build-failed')



class DependencyResolutionTest(unittest.TestCase):
    def setUp(self):
        sys.path.insert(0, str(MODULE.parent))
        self.addCleanup(sys.path.remove, str(MODULE.parent))
        import pentad_hypr_plugin as helper
        self.helper = helper
        self.tools = set()
        self.version = {"commit": "abc", "tag": "v0.57.2"}
        self.packages_available = True
        self.arch = True
        self.headers_version = "0.57.2"
        self.calls = []
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, True)
        (self.root / "CMakeLists.txt").touch()
        (self.root / "plugin.cpp").touch()
        self.spec = {"source": self.root, "unit": "plugin.cpp"}
        for target, new in (("shutil.which", lambda name: name if name in self.tools else None),
                            ("run", self.fake_run), ("native_arch", lambda: self.arch),
                            ("instance", lambda: "one"), ("hyprland_version", lambda: self.version)):
            if target == "shutil.which":
                ctx = patch.object(helper.shutil, "which", new)
            else:
                ctx = patch.object(helper, target, new)
            ctx.start()
            self.addCleanup(ctx.stop)

    def fake_run(self, argv, timeout, cwd=None):
        self.calls.append(argv)
        if argv[0] == "pacman":
            return subprocess.CompletedProcess(argv, 0 if self.packages_available else 1, "", "")
        if argv[:2] == ["pkg-config", "--modversion"]:
            return subprocess.CompletedProcess(argv, 0 if self.headers_version else 1, self.headers_version or "", "")
        if argv[:2] == ["pkg-config", "--atleast-version=0.57.2"]:
            return subprocess.CompletedProcess(argv, 0 if self.headers_version in ("0.57.2", "0.58.0") else 1, "", "")
        self.fail(f"unexpected command: {argv}")

    def plan(self):
        return self.helper.dependency_plan(self.version)

    def install_tools(self):
        self.tools.update(("cmake", "c++", "make", "pkg-config"))

    def test_complete_plan_is_read_only_and_fixed(self):
        self.tools.update(("pacman", "pkexec"))
        plan = self.plan()
        self.assertEqual(plan, {"packages": ["gcc", "pkgconf"], "canInstall": True, "reason": "missing-tools"})
        self.assertEqual(self.calls, [["pacman", "-Si", "--", "gcc", "pkgconf"]])

    def test_no_package_manager_no_polkit_or_non_native(self):
        self.assertEqual(self.plan()["reason"], "no-pacman")
        self.tools.add("pacman")
        self.assertEqual(self.plan()["reason"], "no-pkexec")
        self.tools.add("pkexec")
        self.arch = False
        self.assertEqual(self.plan()["reason"], "unsupported-distro")
        self.assertFalse(self.calls)

    def test_unavailable_native_package(self):
        self.tools.update(("pacman", "pkexec"))
        self.packages_available = False
        self.assertEqual(self.plan()["reason"], "package-unavailable")
        self.assertFalse(self.plan()["canInstall"])

    def test_ready_or_alternative_compiler(self):
        self.install_tools()
        self.tools.remove("c++")
        self.tools.add("clang++")
        self.assertEqual(self.plan()["reason"], "ready")
        self.assertEqual(self.plan()["packages"], [])

    def test_direct_compiler_requires_neither_cmake_nor_make(self):
        self.tools.update(("c++", "pkg-config"))
        self.assertEqual(self.plan(), {"packages": [], "canInstall": False, "reason": "ready"})

    def test_headers_missing_or_mismatch_never_auto_install(self):
        self.tools.update(("pkg-config", "pacman", "pkexec"))
        for version, reason in ((None, "no-headers"), ("0.57.1", "headers-mismatch"), ("0.58.0", "headers-mismatch")):
            with self.subTest(version=version):
                self.headers_version = version
                self.assertEqual(self.plan()["reason"], reason)
                self.assertFalse(self.plan()["canInstall"])
        self.assertFalse(any(c[0] == "pacman" for c in self.calls))

    def test_explicit_resolve_one_fixed_transaction_and_verify(self):
        self.tools.update(("pacman", "pkexec", "make"))
        def install(request):
            self.assertEqual(request, {"packages": ["gcc", "pkgconf"]})
            self.install_tools()
            return {"ok": True}
        with patch("pentad_widgets.install_packages", side_effect=install) as installer:
            result = self.helper.resolve_dependencies(self.spec)
            self.assertTrue(result["ok"])
            self.assertEqual(result["dependencyPlan"]["reason"], "ready")
            installer.assert_called_once()

    def test_resolve_ready_is_noop_no_install(self):
        self.install_tools()
        with patch("pentad_widgets.install_packages") as installer:
            result = self.helper.resolve_dependencies(self.spec)
            self.assertTrue(result["ok"])
            installer.assert_not_called()

    def test_denial_and_failed_install_remain_actionable(self):
        from pentad_widgets import WidgetError
        self.tools.update(("pacman", "pkexec"))
        for cause, expected in (("denied", "install-denied"), ("failed", "install-failed"),
                                ("timeout", "install-timeout")):
            with self.subTest(cause=cause), patch("pentad_widgets.install_packages", side_effect=WidgetError(cause)):
                with self.assertRaises(self.helper.PluginError) as raised:
                    self.helper.resolve_dependencies(self.spec)
                self.assertEqual(raised.exception.reason, expected)
                self.assertTrue(raised.exception.plan["canInstall"])

    def test_successful_transaction_without_tools_or_headers_never_reports_ready(self):
        self.tools.update(("pacman", "pkexec"))
        with patch("pentad_widgets.install_packages", return_value={"ok": True}):
            with self.assertRaises(self.helper.PluginError) as raised:
                self.helper.resolve_dependencies(self.spec)
            self.assertEqual(raised.exception.reason, "no-compiler")
        def install(_request):
            self.install_tools()
            self.headers_version = None
        with patch("pentad_widgets.install_packages", side_effect=install):
            with self.assertRaises(self.helper.PluginError) as raised:
                self.helper.resolve_dependencies(self.spec)
            self.assertEqual(raised.exception.reason, "no-headers")
            self.assertFalse(raised.exception.plan["canInstall"])

    def test_real_installer_argv_with_fake_pacman_and_polkit(self):
        # Use the actual installer, but put only test executables on PATH. No native package
        # manager, root command or compositor call can escape this temporary fixture.
        bindir = self.root / "bin"
        bindir.mkdir()
        log = self.root / "transaction.json"
        def executable(name, body):
            path = bindir / name
            path.write_text(f"#!{sys.executable}\n" + body)
            path.chmod(0o700)
        executable("pacman", "import sys\nassert sys.argv[1:] == ['-Si', '--', 'gcc', 'pkgconf']\n")
        executable("pkexec", textwrap.dedent(f"""\
            import json, pathlib, sys
            args = sys.argv[1:]
            assert args[:2] == ["sh", "-c"]
            assert "pacman -S --needed --noconfirm" in args[2]
            assert args[3:] == ["pentad-packages", "gcc", "pkgconf"]
            pathlib.Path({str(log)!r}).write_text(json.dumps(args[3:]))
            for tool in ("cmake", "c++", "make", "pkg-config"):
                target = pathlib.Path({str(bindir)!r}) / tool
                target.write_text("#!{sys.executable}\\nprint('0.57.2')\\n")
                target.chmod(0o700)
            """))
        # The previous mocks are useful for failure cases, but here exercise actual lookup,
        # subprocess execution and install_packages from the shipping helper.
        import importlib.util
        spec = importlib.util.spec_from_file_location("real_hypr_plugin", MODULE)
        actual = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(actual)
        with patch.dict(os.environ, {"PATH": str(bindir), "CXX": ""}), patch.object(actual, "instance", return_value="one"), \
                patch.object(actual, "hyprland_version", return_value=self.version), patch.object(actual, "native_arch", return_value=True), \
                patch.object(actual.shutil, "which") as lookup:
            # shutil.which is patched by setUp; use a strictly contained real executable lookup.
            def which(name, path=None):
                candidate = bindir / name
                return str(candidate) if candidate.is_file() and os.access(candidate, os.X_OK) else None
            lookup.side_effect = which
            result = actual.resolve_dependencies(self.spec)
            self.assertTrue(result["ok"])
            self.assertEqual(result["dependencyPlan"]["reason"], "ready")
        self.assertEqual(json.loads(log.read_text()), ["pentad-packages", "gcc", "pkgconf"])

    def test_request_cannot_supply_untrusted_package_names(self):
        self.install_tools()
        with patch.dict(self.helper.PLUGINS, {"drag-motion": self.spec}), patch("pentad_widgets.install_packages") as installer:
            result = self.helper.handle({"operation": "resolve-dependencies", "plugin": "drag-motion",
                                         "packages": ["hyprland", "linux"]})
            self.assertTrue(result["ok"])
            installer.assert_not_called()


if __name__ == '__main__':
    unittest.main()
