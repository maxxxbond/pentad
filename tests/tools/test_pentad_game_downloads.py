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
        titles = sorted(game['title'] for game in downloads.downloading())
        self.assertEqual(titles, ['Counter-Strike 2', 'Dota 2'])

    def test_reads_the_library_only_while_steam_runs(self):
        proc = self.home / 'proc'
        (proc / '12').mkdir(parents=True)
        (proc / '12' / 'comm').write_text('bash\n')
        (proc / 'self').mkdir()
        self.assertFalse(downloads.steam_running(proc))
        (proc / '34').mkdir()
        (proc / '34' / 'comm').write_text('steamwebhelper\n')
        self.assertTrue(downloads.steam_running(proc))
        self.assertFalse(downloads.steam_running(self.home / 'missing'))
        with patch.object(downloads, 'steam_running', return_value=False), \
                patch('sys.stdout', new_callable=io.StringIO) as out:
            downloads.main()
        self.assertEqual(json.loads(out.getvalue()), {'steam': False, 'downloading': []})


if __name__ == '__main__':
    unittest.main()
