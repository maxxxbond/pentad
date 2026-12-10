import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_stores as stores


class StoresTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.conf = self.root / 'pacman.conf'
        self.conf.write_text('[options]\n[core]\n[extra]\n')
        self.env = {'PATH': str(self.bin), 'HOME': str(self.root), 'XDG_DATA_HOME': str(self.root / 'data'),
                    'PENTAD_SYSTEM_FLATPAK': str(self.root / 'system'), 'PENTAD_PACMAN_CONF': str(self.conf)}
        patcher = patch.object(stores, 'aur_helper', return_value='')
        patcher.start()
        self.addCleanup(patcher.stop)

    def tool(self, name):
        path = self.bin / name
        path.write_text('#!/bin/sh\n')
        path.chmod(0o755)

    def entry(self, key):
        return next(item for item in stores.status(self.env)['stores'] if item['id'] == key)

    def test_nothing_to_install_with(self):
        self.assertEqual(self.entry('steam'), {'id': 'steam', 'installed': False, 'way': ''})

    def test_steam_needs_multilib_for_pacman(self):
        self.tool('pacman')
        self.assertEqual(self.entry('steam')['way'], '')
        self.assertEqual(self.entry('lutris')['way'], 'pacman')
        self.conf.write_text('[extra]\n\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n')
        self.assertEqual(self.entry('steam')['way'], 'pacman')

    def test_commented_multilib_does_not_count(self):
        self.tool('pacman')
        self.conf.write_text('#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n')
        self.assertFalse(stores.repo_enabled('multilib', self.env))

    def test_heroic_from_aur_helper_else_flatpak(self):
        self.tool('pacman')
        self.assertEqual(self.entry('heroic')['way'], '')
        self.tool('flatpak')
        self.assertEqual(self.entry('heroic')['way'], 'flatpak')
        with patch.object(stores, 'aur_helper', return_value='paru'):
            self.assertEqual(self.entry('heroic')['way'], 'aur')

    def test_installed_by_command_or_flatpak(self):
        self.tool('lutris')
        self.assertTrue(self.entry('lutris')['installed'])
        (self.root / 'data/flatpak/app/com.heroicgameslauncher.hgl').mkdir(parents=True)
        self.assertTrue(self.entry('heroic')['installed'])
        (self.root / 'system/app/com.valvesoftware.Steam').mkdir(parents=True)
        self.assertTrue(self.entry('steam')['installed'])

    def test_install_runs_pacman_in_a_terminal_and_waits(self):
        self.tool('pacman')
        self.tool('kitty')
        ran = []
        with patch.object(stores.os, 'geteuid', return_value=1000):
            reply = stores.install('lutris', self.env, runner=lambda argv: ran.append(argv) or 0)
        self.assertEqual(reply, {'ok': True, 'installed': False})
        self.assertEqual(ran[0][:2], ['kitty', '--'])
        self.assertEqual(ran[0][-5:], ['sudo', 'pacman', '-S', '--needed', 'lutris'])

    def test_flatpak_install_is_per_user_from_flathub(self):
        self.tool('flatpak')
        self.tool('foot')
        ran = []
        stores.install('heroic', self.env, runner=lambda argv: ran.append(argv) or 0)
        self.assertIn('--user', ran[0][-4])
        self.assertEqual(ran[0][-2:], [stores.FLATHUB, 'com.heroicgameslauncher.hgl'])

    def test_install_reasons(self):
        self.assertEqual(stores.install('origin', self.env)['reason'], 'unknown-store')
        self.assertEqual(stores.install('steam', self.env)['reason'], 'no-way')
        self.tool('flatpak')
        self.assertEqual(stores.install('steam', self.env)['reason'], 'no-terminal')


if __name__ == '__main__':
    unittest.main()
