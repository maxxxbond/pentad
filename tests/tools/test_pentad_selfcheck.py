import importlib.util
import io
import json
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_selfcheck.py'
SPEC = importlib.util.spec_from_file_location('pentad_selfcheck', MODULE)
selfcheck = importlib.util.module_from_spec(SPEC)
sys.modules['pentad_selfcheck'] = selfcheck
SPEC.loader.exec_module(selfcheck)


class SelfCheckTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.bin = Path(folder.name)
        self.env = {'PATH': folder.name}

    def program(self, name, body='exit 0'):
        path = self.bin / name
        path.write_text('#!/bin/sh\n' + body + '\n')
        path.chmod(path.stat().st_mode | stat.S_IXUSR)

    def ask(self, request):
        out = io.StringIO()
        selfcheck.main(io.StringIO(json.dumps(request) + '\n'), out, self.env)
        return json.loads(out.getvalue())

    def test_names_what_a_feature_lacks(self):
        self.program('wl-copy')
        reply = self.ask({'operation': 'check', 'features': ['Clipboard history', 'Text recognition']})
        self.assertEqual(reply['missing'], {
            'Clipboard history': [{'name': 'cliphist', 'packages': ['cliphist']},
                                  {'name': 'wl-paste', 'packages': ['wl-clipboard']}],
            'Text recognition': [{'name': 'tesseract', 'packages': ['tesseract', 'tesseract-data-eng']}]})
        self.assertFalse(reply['canInstall'])
        self.assertEqual(reply['keyboard'], {})
        self.program('cliphist')
        self.assertEqual(self.ask({'operation': 'check', 'features': ['Clipboard history']})['missing'],
                         {'Clipboard history': [{'name': 'wl-paste', 'packages': ['wl-clipboard']}]})
        self.program('wl-paste')
        self.assertEqual(self.ask({'operation': 'check', 'features': ['Clipboard history']})['missing'], {})

    def test_one_of_several_programs_is_enough(self):
        request = {'operation': 'check', 'features': ['Translation']}
        self.assertEqual([need['name'] for need in self.ask(request)['missing']['Translation']], ['trans'])
        self.program('jq')
        self.assertEqual(self.ask(request)['missing'], {})

    def test_reads_the_layout_hyprland_uses(self):
        self.program('hyprctl', 'echo "{\\"option\\": \\"$2\\", \\"str\\": \\"us\\"}"')
        self.program('pacman')
        self.program('pkexec')
        reply = self.ask({'operation': 'check', 'features': [], 'keyboard': True})
        self.assertEqual(json.loads(reply['keyboard']['kb_layout']), {'option': 'input:kb_layout', 'str': 'us'})
        self.assertEqual(sorted(reply['keyboard']), ['kb_layout', 'kb_options', 'kb_variant'])
        self.assertTrue(reply['canInstall'])

    def dead(self, text, *running, fragment=None):
        """What dead_shell says about a Hyprland config while these command lines run."""
        folder = Path(tempfile.mkdtemp(dir=self.bin))
        (folder / '.config/hypr').mkdir(parents=True)
        (folder / '.config/hypr/binds.lua').write_text(text)
        if fragment:
            (folder / '.config/hypr/pentad.lua').write_text(fragment)
        for number, command in enumerate(('init', *running), 1):
            (folder / f'proc/{number}').mkdir(parents=True)
            (folder / f'proc/{number}/cmdline').write_bytes(b''.join(word.encode() + b'\0' for word in command.split()))
            (folder / f'proc/{number}/comm').write_text(command.split()[0] + '\n')
        return selfcheck.dead_shell({'HOME': str(folder)}, folder)

    def test_bindings_of_a_shell_that_does_not_run(self):
        text = ('local call = "noctalia msg "\n'
                'hl.bind("XF86AudioMute", hl.dsp.exec_cmd(call .. "volume-mute"), { locked = true })\n')
        self.assertEqual(self.dead(text), {'name': 'Noctalia', 'path': '~/.config/hypr/binds.lua'})
        self.assertEqual(self.dead('hl.bind("Print", hl.dsp.exec_cmd("qs -c noctalia-shell ipc call x y"))\n')['name'], 'Noctalia')

    def test_bindings_that_pentad_setup_took_the_keys_from_are_no_problem(self):
        text = ('local call = "noctalia msg "\n'
                'hl.bind("SUPER + L", hl.dsp.exec_cmd(call .. "session lock"))\n'
                'hl.bind("SUPER + Tab", hl.dsp.exec_cmd(call .. "window-switcher"))\n')
        shipped = Path(__file__).resolve().parents[2] / 'quickshell/defaults/hyprland-quickshell.lua'
        setup = f'hl.unbind("SUPER + L")\ndofile("{shipped}")\n'
        self.assertIsNone(self.dead(text, fragment=setup))
        self.assertIsNotNone(self.dead(text + 'hl.bind("Print", hl.dsp.exec_cmd(call .. "shot"))\n', fragment=setup))

    def test_a_shell_that_runs_or_is_not_bound_is_no_problem(self):
        bound = 'hl.bind("Print", hl.dsp.exec_cmd("noctalia msg screenshot"))\n'
        self.assertIsNone(self.dead('hl.exec_cmd("noctalia")\n-- ' + bound))
        self.assertIsNone(self.dead('hl.bind("Print", hl.dsp.global("pentad:screenshot"))\n'))
        self.assertIsNone(self.dead(bound, 'noctalia'))
        self.assertIsNone(self.dead(bound, 'qs -c noctalia-shell'))
        self.assertIsNone(selfcheck.dead_shell({}, self.bin))

    def test_hyprctl_that_fails_leaves_the_layout_out(self):
        self.program('hyprctl', 'exit 1')
        self.assertEqual(self.ask({'operation': 'check', 'features': [], 'keyboard': True})['keyboard'], {})

    def folders(self, home, **wanted):
        self.env['HOME'] = str(home)
        return self.ask({'operation': 'check', 'features': [], 'folders': wanted})['folders']

    def home(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        return Path(folder.name).resolve()

    def test_a_folder_that_could_be_created_is_fine_and_stays_uncreated(self):
        home = self.home()
        self.assertEqual(self.folders(home, screenshots='', recordings='', clips=''), {})
        self.assertEqual(list(home.iterdir()), [])

    def test_a_link_that_leads_nowhere_is_left_to_the_person(self):
        home = self.home()
        (home / 'Pictures').symlink_to(home / 'missing')
        self.assertEqual(self.folders(home, screenshots='', recordings=''), {})

    def test_a_file_in_the_way(self):
        home = self.home()
        (home / 'Pictures').write_text('')
        self.assertEqual(self.folders(home, recordings=''), {'recordings': {'reason': 'file', 'path': str(home / 'Pictures')}})

    @unittest.skipIf(os.geteuid() == 0, 'root writes everywhere')
    def test_a_folder_without_write_access(self):
        home = self.home()
        (home / 'shots').mkdir(mode=0o500)
        self.assertEqual(self.folders(home, screenshots=str(home / 'shots')), {
            'screenshots': {'reason': 'readonly', 'path': str(home / 'shots')}})

    def test_uses_the_folder_the_desktop_names(self):
        home = self.home()
        (home / 'Filme').write_text('')
        self.program('xdg-user-dir', f'[ "$1" = VIDEOS ] && echo {home}/Filme || echo {home}')
        self.assertEqual(self.folders(home, screenshots='', clips=''), {'clips': {'reason': 'file', 'path': str(home / 'Filme')}})

    def test_ignores_folders_it_does_not_know(self):
        self.assertEqual(self.folders(self.home(), other='', clips='relative', screenshots=3), {})

    def test_refuses_anything_else(self):
        for request in ({'operation': 'install'}, [], {'operation': 'check', 'features': 'all'}):
            self.assertEqual(self.ask(request), {'ok': False, 'reason': 'invalid'})


if __name__ == '__main__':
    unittest.main()
