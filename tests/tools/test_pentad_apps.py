import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("pentad_apps", TOOLS / "pentad_apps.py")
apps = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(apps)


class FakeRun:
    def __init__(self, defaults=None):
        self.defaults = defaults or {}
        self.calls = []

    def __call__(self, argv, timeout=5):
        self.calls.append(list(argv))
        if argv[:3] == ['xdg-mime', 'query', 'default']:
            return self.defaults.get(argv[3], '') + '\n'
        if argv[:2] == ['xdg-mime', 'default']:
            return ''
        raise FileNotFoundError(argv[0])


class FakeRoot:
    """Stands in for subprocess.run through pkexec and records the argv."""

    def __init__(self, code=0, stderr=''):
        self.code = code
        self.stderr = stderr
        self.calls = []

    def __call__(self, argv, **kwargs):
        self.calls.append(list(argv))
        return subprocess.CompletedProcess(argv, self.code, '', self.stderr)


def which(*present):
    return lambda name: f'/usr/bin/{name}' if name in present else None


class RecommendedAppsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = {'HOME': self.temp.name, 'XDG_CONFIG_HOME': self.temp.name + '/config'}
        self.installed = {'firefox.desktop': ('Firefox', []), 'kitty.desktop': ('kitty', [])}
        shells = patch.object(apps.os, 'access', lambda path, mode: path in ('/usr/bin/bash', '/usr/bin/fish'))
        login = patch.object(apps, '_login_shell', lambda: '/bin/bash')
        shells.start()
        login.start()
        self.addCleanup(shells.stop)
        self.addCleanup(login.stop)
        self.addCleanup(self.temp.cleanup)

    def applications(self):
        return dict(self.installed)

    def test_survey_marks_installed_choices_and_current_defaults(self):
        run = FakeRun({'x-scheme-handler/https': 'firefox.desktop', 'inode/directory': 'org.kde.dolphin.desktop'})
        reply = apps.recommended_apps(self.applications, run, self.env, which('pacman', 'pkexec'))
        self.assertTrue(reply['ok'])
        self.assertTrue(reply['canInstall'])
        by = {entry['category']: entry for entry in reply['categories']}
        self.assertEqual(list(by), ['shell', 'terminal', 'web', 'files', 'media'])
        self.assertEqual(by['shell']['current'], 'bash')
        self.assertEqual(by['web']['current'], 'firefox')
        # Dolphin is the default but not installed here; the current id still names it.
        self.assertEqual(by['files']['current'], 'dolphin')
        self.assertEqual(by['terminal']['current'], '')
        installed = {choice['id']: choice['installed'] for choice in by['terminal']['choices']}
        self.assertEqual(installed['kitty'], True)
        self.assertEqual(installed['foot'], False)
        self.assertTrue({choice['id']: choice['installed'] for choice in by['shell']['choices']}['fish'])

    def test_without_pacman_nothing_can_be_installed(self):
        reply = apps.recommended_apps(self.applications, FakeRun(), self.env, which('pkexec'))
        self.assertFalse(reply['canInstall'])

    def test_installed_picks_become_defaults_without_a_password(self):
        run = FakeRun()
        root = FakeRoot()
        reply = apps.install_recommended_apps({'picks': {'web': 'firefox', 'terminal': 'kitty', 'shell': 'bash'}},
                                              self.applications, run, self.env, which('pacman', 'pkexec'), root)
        self.assertEqual(root.calls, [])
        self.assertEqual(reply, {'ok': True, 'installed': [], 'shellChanged': False,
                                 'defaults': ['web', 'terminal'], 'notFound': []})
        self.assertIn(['xdg-mime', 'default', 'firefox.desktop', *apps.MIMES['web']], run.calls)
        self.assertEqual((Path(self.env['XDG_CONFIG_HOME']) / 'xdg-terminals.list').read_text(), 'kitty.desktop\n')

    def test_terminal_goes_first_and_keeps_the_other_entries(self):
        path = Path(self.env['XDG_CONFIG_HOME']) / 'xdg-terminals.list'
        path.parent.mkdir(parents=True)
        path.write_text('# mine\nfoot.desktop\nkitty.desktop\n')
        apps.install_recommended_apps({'picks': {'terminal': 'kitty'}}, self.applications, FakeRun(), self.env,
                                      which('pacman', 'pkexec'), FakeRoot())
        self.assertEqual(path.read_text(), 'kitty.desktop\n# mine\nfoot.desktop\n')
        self.assertEqual(apps._current('terminal', self.installed, lambda mime: '', self.env), 'kitty')

    def test_missing_apps_and_a_new_shell_share_one_root_run(self):
        root = FakeRoot()

        def applications():
            # After the install the new desktop entries exist.
            return dict(self.installed, **({'mpv.desktop': ('mpv', [])} if root.calls else {}))

        reply = apps.install_recommended_apps({'picks': {'media': 'mpv', 'shell': 'fish', 'files': 'thunar'}},
                                              applications, FakeRun(), self.env, which('pacman', 'pkexec'), root)
        self.assertEqual(len(root.calls), 1)
        argv = root.calls[0]
        self.assertEqual(argv[:3], ['/usr/bin/pkexec', 'sh', '-c'])
        self.assertEqual(argv[4:], ['pentad-apps', argv[5], '/usr/bin/fish', 'mpv', 'thunar'])
        self.assertTrue(reply['shellChanged'])
        self.assertEqual(reply['installed'], ['mpv', 'thunar'])
        self.assertEqual(reply['defaults'], ['media'])
        # Thunar's entry did not appear (in this fake), so it is reported, not silently skipped.
        self.assertEqual(reply['notFound'], ['files'])

    def test_refusals(self):
        for picks in ({}, {'web': 'netscape'}, {'kernel': 'linux'}, {'web': ['firefox']}):
            with self.assertRaises(apps.AppsError) as caught:
                apps.install_recommended_apps({'picks': picks}, self.applications, FakeRun(), self.env,
                                              which('pacman', 'pkexec'), FakeRoot())
            self.assertEqual(caught.exception.reason, 'invalid-request')
        with self.assertRaises(apps.AppsError) as caught:
            apps.install_recommended_apps({'picks': {'media': 'vlc'}}, self.applications, FakeRun(), self.env,
                                          which('pkexec'), FakeRoot())
        self.assertEqual(caught.exception.reason, 'no-pacman')
        for code, reason in ((126, 'denied'), (65, 'shell-not-allowed'), (1, 'install-failed')):
            with self.assertRaises(apps.AppsError) as caught:
                apps.install_recommended_apps({'picks': {'media': 'vlc'}}, self.applications, FakeRun(), self.env,
                                              which('pacman', 'pkexec'), FakeRoot(code, 'error: target not found'))
            self.assertEqual(caught.exception.reason, reason)


class RootScriptTests(unittest.TestCase):
    """The root script refuses odd names before pacman or usermod could see them."""

    def run_script(self, *args):
        return subprocess.run(['/bin/sh', '-c', apps.ROOT_SCRIPT, 'pentad-apps', *args], capture_output=True, text=True,
                              env={'PATH': '/nonexistent'}, timeout=10)

    def test_odd_arguments_are_refused(self):
        self.assertEqual(self.run_script('alice').returncode, 64)
        self.assertEqual(self.run_script('-o', '-', 'fish').returncode, 64)
        self.assertEqual(self.run_script('alice', '-', '--overwrite=*').returncode, 64)
        self.assertEqual(self.run_script('alice', '/tmp/evil').returncode, 64)

    def test_nothing_to_do_succeeds(self):
        self.assertEqual(self.run_script('alice', '-').returncode, 0)


class SystemHelperTests(unittest.TestCase):
    def test_the_system_helper_answers_both_operations(self):
        spec = importlib.util.spec_from_file_location("pentad_system_for_apps", TOOLS / "pentad_system.py")
        system = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(system)
        with patch.object(system, 'run', FakeRun()):
            reply = system.handle({'operation': 'recommended-apps'}, '/', [])
            self.assertTrue(reply['ok'])
            refused = system.handle({'operation': 'install-recommended-apps', 'picks': {'web': 'x'}}, '/', [])
        self.assertEqual(refused['reason'], 'invalid-request')


if __name__ == '__main__':
    unittest.main()
