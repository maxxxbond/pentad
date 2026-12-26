import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('pentad_modes', ROOT / 'tools/pentad_modes.py')
MODES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODES)
from pentad_files import Conflict, read_document, write_document, CONFIG_NAMES, STATE_NAMES


class ModesTests(unittest.TestCase):
    def test_journal_uses_atomic_private_state_storage_and_conflicts_preserve_it(self):
        self.assertIn('modes', CONFIG_NAMES)
        self.assertIn('mode-state', STATE_NAMES)
        self.assertNotIn('mode-state', CONFIG_NAMES)
        with tempfile.TemporaryDirectory() as temp:
            state = Path(temp) / 'state'
            journal = json.dumps({'schemaVersion': 1, 'activeId': 'study', 'snapshot': {'example': True}})
            first = write_document(state, 'mode-state', journal, None)
            self.assertEqual((state / 'mode-state.json').stat().st_mode & 0o777, 0o600)
            second = write_document(state, 'mode-state', '{"schemaVersion":1}', first['revision'])
            with self.assertRaises(Conflict):
                write_document(state, 'mode-state', journal, first['revision'])
            self.assertEqual(read_document(state, 'mode-state')['revision'], second['revision'])
            self.assertFalse(any(path.name.endswith('.tmp') for path in state.iterdir()))

    def test_payload_names_are_data(self):
        self.assertEqual(MODES.payload([]), {'action': 'list'})
        self.assertEqual(MODES.payload(['off']), {'action': 'off'})
        self.assertEqual(MODES.payload(['retry']), {'action': 'retry'})
        self.assertEqual(MODES.payload(['My desk']), {'action': 'on', 'name': 'My desk'})
        self.assertEqual(MODES.payload(['$(example); "desk"']), {'action': 'on', 'name': '$(example); "desk"'})
        for args in [['one', 'two'], ['\n'], ['x' * 65]]:
            with self.assertRaises(ValueError):
                MODES.payload(args)

    def test_picture_missing_and_readable(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'picture.png'
            self.assertFalse(MODES.request({'operation': 'picture', 'path': str(path)})['ok'])
            path.write_bytes(b'picture')
            self.assertTrue(MODES.request({'operation': 'picture', 'path': str(path)})['ok'])
            self.assertFalse(MODES.request({'operation': 'picture', 'path': temp})['ok'])

    def test_launch_is_optional_bounded_and_uses_arguments(self):
        with patch.object(MODES.shutil, 'which', return_value=None):
            self.assertEqual(MODES.request({'operation': 'launch', 'apps': ['example.desktop']})['skipped'], ['example.desktop'])
        with patch.object(MODES.shutil, 'which', return_value='/usr/bin/gtk-launch'), patch.object(MODES.subprocess, 'run') as run:
            run.return_value.returncode = 0
            self.assertEqual(MODES.request({'operation': 'launch', 'apps': ['org.example.Editor.desktop']})['skipped'], [])
            self.assertEqual(run.call_args.args[0], ['/usr/bin/gtk-launch', '--', 'org.example.Editor.desktop'])
            self.assertEqual(run.call_args.kwargs['timeout'], 2)
            run.side_effect = subprocess.TimeoutExpired('gtk-launch', 2)
            self.assertEqual(MODES.request({'operation': 'launch', 'apps': ['example.desktop']})['skipped'], ['example.desktop'])
            run.reset_mock()
            self.assertFalse(MODES.request({'operation': 'launch', 'apps': ['../example.desktop']})['ok'])
            run.assert_not_called()

    def test_launcher_with_fake_ipc_only(self):
        with tempfile.TemporaryDirectory(prefix='pentad-modes-cli-') as temp:
            root = Path(temp)
            binary = root / 'bin'
            binary.mkdir()
            capture = root / 'arguments'
            qs = binary / 'qs'
            qs.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$CAPTURE"\nprintf \'{"ok":true,"modes":[{"id":"work","name":"Work"}],"activeId":"work"}\\n\'\n')
            qs.chmod(0o700)
            env = {'PATH': f'{binary}:/usr/bin:/bin', 'HOME': temp, 'CAPTURE': str(capture),
                   'XDG_CONFIG_HOME': str(root / 'config'), 'LANG': 'C'}
            for name, payload in [('list', {'action': 'list'}), ('My desk', {'action': 'on', 'name': 'My desk'}),
                                  ('off', {'action': 'off'}), ('retry', {'action': 'retry'})]:
                reply = subprocess.run([str(ROOT / 'scripts/pentad'), 'mode', name, '--json', '--path', temp],
                                       env=env, text=True, capture_output=True, timeout=30)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertTrue(json.loads(reply.stdout)['ok'])
                args = capture.read_text().splitlines()
                self.assertEqual(args[:3], ['ipc', '--path', temp])
                self.assertEqual(args[-2], 'modes')
                self.assertEqual(json.loads(args[-1]), payload)
            help_reply = subprocess.run([str(ROOT / 'scripts/pentad'), 'mode', 'help'],
                                        env=env, text=True, capture_output=True, timeout=30)
            self.assertEqual(help_reply.returncode, 0, help_reply.stderr)
            self.assertIn('pentad mode', help_reply.stdout)


if __name__ == '__main__':
    unittest.main()
