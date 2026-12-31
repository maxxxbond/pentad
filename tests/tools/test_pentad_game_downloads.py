import importlib.util
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location('pentad_game_downloads', TOOLS / 'pentad_game_downloads.py')
downloads = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(downloads)


def manifest(folder, appid, name, flags):
    (folder / f'appmanifest_{appid}.acf').write_text(
        f'"AppState"\n{{\n\t"appid"\t\t"{appid}"\n\t"name"\t\t"{name}"\n\t"StateFlags"\t\t"{flags}"\n}}\n')


class GameDownloadsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.home = Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)
        apps = self.home / '.local/share/Steam/steamapps'
        apps.mkdir(parents=True)
        other = self.home / 'games/steamapps'
        other.mkdir(parents=True)
        (apps / 'libraryfolders.vdf').write_text(
            '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' % (self.home / 'games'))
        manifest(apps, '620', 'Portal 2', 4)
        manifest(apps, '730', 'Counter-Strike 2', 4 | 1024 | 1048576)
        manifest(apps, '440', 'Team Fortress 2', 4 | 1024 | 512)
        manifest(apps, '1493710', 'Proton Experimental', 1048576)
        manifest(other, '570', 'Dota 2', 2 | 256)
        patcher = patch.object(downloads, 'HOME', self.home)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_lists_running_downloads_in_every_library_but_not_paused_ones_or_tools(self):
        games, shaders = downloads.library_activity([])
        titles = sorted(game['title'] for game in games)
        self.assertEqual(shaders, [])
        self.assertEqual(titles, ['Counter-Strike 2', 'Dota 2'])

    def test_reads_the_library_only_while_steam_runs(self):
        proc = self.home / 'proc'
        (proc / '12').mkdir(parents=True)
        (proc / '12' / 'comm').write_text('bash\n')
        (proc / 'self').mkdir()
        self.assertEqual(downloads.steam_processes(proc), (False, []))
        self.assertEqual(downloads.steam_processes(self.home / 'missing'), (False, []))
        with patch.object(downloads, 'libraries') as libraries, \
                patch('sys.stdout', new_callable=io.StringIO) as out:
            downloads.main(proc)
            libraries.assert_not_called()
        self.assertEqual(json.loads(out.getvalue()), {'steam': False, 'downloading': [], 'shaders': []})

    def test_reports_how_far_a_download_and_its_install_are(self):
        state = {'BytesDownloaded': '25', 'BytesToDownload': '100', 'BytesStaged': '0', 'BytesToStage': '100'}
        self.assertEqual(downloads.progress(state, 1048576 | 1024), {'done': 25, 'total': 100, 'phase': 'download'})
        state = {'BytesDownloaded': '100', 'BytesToDownload': '100', 'BytesStaged': '40', 'BytesToStage': '100'}
        self.assertEqual(downloads.progress(state, 2097152), {'done': 40, 'total': 100, 'phase': 'install'})
        self.assertEqual(downloads.progress({}, 256), {'done': 0, 'total': 0, 'phase': 'update'})

    def test_finds_the_games_whose_shaders_steam_processes(self):
        proc = self.home / 'proc'
        for pid, comm, command in (
                ('4', 'steamwebhelper', ''),
                ('5', 'fossilize_repla', '/steam/fossilize_replay --foo /lib/steamapps/shadercache/730/fozpipelinesv6/x.foz'),
                ('6', 'fossilize_repla', '/steam/fossilize_replay /lib/steamapps/shadercache/730/y.foz'),
                ('7', 'bash', '/steamapps/shadercache/570/'),
                ('8', 'fossilize_repla', '/steam/fossilize_replay /lib/steamapps/shadercache/9999/y.foz')):
            (proc / pid).mkdir(parents=True)
            (proc / pid / 'comm').write_text(comm + '\n')
            (proc / pid / 'cmdline').write_bytes(command.replace(' ', '\0').encode())
        (proc / '9').mkdir()  # A PID that disappeared before its name was read.
        with patch.object(downloads, 'libraries', wraps=downloads.libraries) as libraries, \
                patch('sys.stdout', new_callable=io.StringIO) as out:
            downloads.main(proc)
            libraries.assert_called_once_with()
        state = json.loads(out.getvalue())
        self.assertTrue(state['steam'])
        self.assertCountEqual(state['shaders'], [
            {'appid': '730', 'title': 'Counter-Strike 2'},
            {'appid': '9999', 'title': ''},
        ])
        self.assertEqual({game['appid'] for game in state['downloading']}, {'730', '570'})

    def test_download_art_preserves_cover_priority_and_wide_fallback(self):
        cache = self.home / '.local/share/Steam/appcache/librarycache'
        cache.mkdir(parents=True)
        folder = cache / '730' / 'nested'
        folder.mkdir(parents=True)
        cover = folder / 'library_600x900.jpg'
        hero = folder / 'library_hero.jpg'
        logo = folder / 'logo.png'
        for path in (cover, hero, logo): path.write_bytes(b'fixture')
        full = downloads.steam_art(cache, '730')
        self.assertEqual(full[2], cover)
        self.assertEqual(full[3], hero)
        self.assertEqual(full[4], logo)
        original = Path.is_file
        probes = []
        def counted(path):
            probes.append(path.name)
            return original(path)
        with patch.object(Path, 'is_file', counted):
            self.assertEqual(downloads.art('730'), str(cover))
        self.assertNotIn('logo.png', probes)
        self.assertNotIn('library_hero.jpg', probes)
        cover.unlink()
        self.assertEqual(downloads.art('730'), str(hero))
        old_cover = cache / '730_library_capsule.jpg'
        old_cover.write_bytes(b'fixture')
        self.assertEqual(downloads.art('730'), str(old_cover))
        self.assertEqual(downloads.art('9999'), '')

    def test_partial_manifest_cannot_hide_valid_downloads(self):
        apps = self.home / '.local/share/Steam/steamapps'
        (apps / 'appmanifest_999.acf').write_text('"AppState" "incomplete"')
        games, shaders = downloads.library_activity(['999', '730'])
        self.assertEqual({game['appid'] for game in games}, {'730', '570'})
        self.assertEqual(shaders, [{'appid': '999', 'title': ''}, {'appid': '730', 'title': 'Counter-Strike 2'}])


if __name__ == '__main__':
    unittest.main()
