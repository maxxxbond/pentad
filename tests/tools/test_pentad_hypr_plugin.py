import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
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
        loaded.append("pentad-drag-motion"); json.dump(loaded, open(store, "w")); print("ok")
    elif args[:2] == ["plugin", "unload"]:
        json.dump([n for n in loaded if n != "pentad-drag-motion"], open(store, "w")); print("ok")
''')

CMAKE = textwrap.dedent('''\
    cmake_minimum_required(VERSION 3.16)
    project(fake LANGUAGES CXX)
    add_library(fake SHARED plugin.cpp)
''')


@unittest.skipUnless(shutil.which('cmake') and (shutil.which('c++') or shutil.which('g++')), 'needs cmake and a C++ compiler')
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


if __name__ == '__main__':
    unittest.main()
