import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_session.py'
SPEC = importlib.util.spec_from_file_location('pentad_session', MODULE)
session = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(session)

ROWS = [
    {'pid': 100, 'class': 'firefox', 'workspace': {'id': 1, 'name': '1'}},
    {'pid': 100, 'class': 'firefox', 'workspace': {'id': 3, 'name': '3'}},
    {'pid': 200, 'class': 'kitty', 'workspace': {'id': 2, 'name': '2'}},
    {'pid': 300, 'class': 'scratch', 'workspace': {'id': -98, 'name': 'special:term'}},
    {'pid': 400, 'class': 'quickshell', 'workspace': {'id': 1, 'name': '1'}},
    {'pid': 500, 'class': 'gone', 'workspace': {'id': 1, 'name': '1'}, 'mapped': False},
]
COMMANDS = {100: ['/usr/lib/firefox/firefox'], 200: ['kitty'], 300: ['foot'], 400: None, 500: ['x']}


def run(request, home):
    with patch.dict(os.environ, {'XDG_STATE_HOME': home}), \
            patch('sys.stdin', io.StringIO(json.dumps(request) + '\n')), \
            patch('sys.stdout', new_callable=io.StringIO) as out:
        session.main(['pentad_session.py'])
    return json.loads(out.getvalue())


class SessionTests(unittest.TestCase):
    def test_snapshot_groups_windows_by_process_and_skips_special_and_self(self):
        apps = session.snapshot(ROWS, COMMANDS.get)
        self.assertEqual(apps, [
            {'command': ['/usr/lib/firefox/firefox'], 'class': 'firefox', 'workspaces': ['1', '3']},
            {'command': ['kitty'], 'class': 'kitty', 'workspaces': ['2']}])

    def test_process_command_reads_cmdline_flatpak_and_skips_pentad(self):
        with tempfile.TemporaryDirectory() as root:
            proc = Path(root)
            for pid, cmdline, environ in ((10, b'kitty\0--single-instance\0', b'HOME=/h\0'),
                                          (11, b'bwrap\0--args\0', b'FLATPAK_ID=org.gimp.GIMP\0'),
                                          (12, b'/usr/bin/quickshell\0-p\0x\0', b''),
                                          (13, b'python3\0/usr/share/pentad/tools/pentad-files.py\0', b'')):
                (proc / str(pid)).mkdir()
                (proc / str(pid) / 'cmdline').write_bytes(cmdline)
                (proc / str(pid) / 'environ').write_bytes(environ)
            self.assertEqual(session.process_command(10, proc), ['kitty', '--single-instance'])
            self.assertEqual(session.process_command(11, proc), ['flatpak', 'run', 'org.gimp.GIMP'])
            self.assertIsNone(session.process_command(12, proc))
            self.assertIsNone(session.process_command(13, proc))
            self.assertIsNone(session.process_command(99, proc))

    def test_save_and_load_round_trip_and_empty_save_keeps_the_file(self):
        with tempfile.TemporaryDirectory() as home:
            with patch.object(session, 'clients', lambda: ROWS), patch.object(session, 'process_command', COMMANDS.get):
                self.assertEqual(run({'operation': 'save'}, home), {'ok': True, 'count': 2, 'kept': False})
            path = Path(home) / 'pentad/session.json'
            self.assertEqual(oct(path.stat().st_mode & 0o777), '0o600')
            with patch.object(session, 'clients', lambda: []):
                self.assertEqual(run({'operation': 'save'}, home), {'ok': True, 'count': 0, 'kept': True})
            loaded = run({'operation': 'load'}, home)
            self.assertEqual([app['class'] for app in loaded['apps']], ['firefox', 'kitty'])
            self.assertTrue(loaded['savedAt'])
            self.assertEqual(run({'operation': 'clear'}, home), {'ok': True})
            self.assertEqual(run({'operation': 'load'}, home), {'ok': True, 'savedAt': None, 'apps': []})

    def test_load_once_answers_only_the_first_time_in_a_login(self):
        with tempfile.TemporaryDirectory() as home, tempfile.TemporaryDirectory() as runtime:
            with patch.object(session, 'clients', lambda: ROWS), patch.object(session, 'process_command', COMMANDS.get):
                run({'operation': 'save'}, home)
            with patch.dict(os.environ, {'XDG_RUNTIME_DIR': runtime, 'HYPRLAND_INSTANCE_SIGNATURE': 'abc/1'}):
                first = run({'operation': 'load', 'once': True}, home)
                again = run({'operation': 'load', 'once': True}, home)
                plain = run({'operation': 'load'}, home)
            self.assertEqual(len(first['apps']), 2)
            self.assertEqual(again, {'ok': True, 'savedAt': None, 'apps': [], 'offered': True})
            self.assertEqual(len(plain['apps']), 2)
            self.assertEqual(os.listdir(runtime), ['pentad-session-abc_1.offered'])
            # Another Hyprland instance (the next login) is offered its session again.
            with patch.dict(os.environ, {'XDG_RUNTIME_DIR': runtime, 'HYPRLAND_INSTANCE_SIGNATURE': 'def'}):
                self.assertEqual(len(run({'operation': 'load', 'once': True}, home)['apps']), 2)

    def test_load_drops_malformed_entries(self):
        with tempfile.TemporaryDirectory() as home:
            path = Path(home) / 'pentad/session.json'
            path.parent.mkdir(parents=True)
            path.write_text(json.dumps({'version': 1, 'apps': [
                {'command': ['ok'], 'workspaces': ['1']}, {'command': 'rm -rf', 'workspaces': ['1']},
                {'command': ['x'], 'workspaces': ['$(evil)']}, {'command': [''], 'workspaces': ['1']}, 7]}))
            self.assertEqual(run({'operation': 'load'}, home)['apps'], [{'command': ['ok'], 'class': '', 'workspaces': ['1']}])
            path.write_text('{"version": 2}')
            self.assertEqual(run({'operation': 'load'}, home), {'ok': False, 'reason': 'invalid'})

    def test_work_set_is_private_and_never_touches_session_restore(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(run({'operation': 'work-set-load'}, home), {'ok': True, 'entries': []})
            entries = [{'desktopId': 'firefox.desktop', 'workspace': '2', 'command': ['bad']}]
            self.assertEqual(run({'operation': 'work-set-save', 'entries': entries}, home), {'ok': True, 'count': 1})
            self.assertEqual(run({'operation': 'work-set-load'}, home), {
                'ok': True, 'entries': [{'desktopId': 'firefox.desktop', 'workspace': '2'}]})
            target = Path(home) / 'pentad/work-set.json'
            self.assertEqual(target.stat().st_mode & 0o777, 0o600)
            self.assertFalse((Path(home) / 'pentad/session.json').exists())
            for wrong in [[], [{'desktopId': '../../bad.desktop', 'workspace': '1'}],
                          [{'desktopId': 'good.desktop', 'workspace': 'special:bad'}], entries + entries]:
                before = target.read_bytes()
                self.assertEqual(run({'operation': 'work-set-save', 'entries': wrong}, home),
                                 {'ok': False, 'reason': 'invalid'})
                self.assertEqual(target.read_bytes(), before)

    def test_hyprctl_errors(self):
        with patch.object(session.subprocess, 'run', side_effect=FileNotFoundError()):
            with self.assertRaises(session.SessionError) as caught:
                session.clients()
        self.assertEqual(caught.exception.reason, 'unavailable')
        with patch.object(session.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, 'not json', '')):
            with self.assertRaises(session.SessionError) as caught:
                session.clients()
        self.assertEqual(caught.exception.reason, 'io')


if __name__ == '__main__':
    unittest.main()
