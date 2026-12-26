import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_epic as epic

APPIMAGE_HEAD = b'\x7fELF\x02\x01\x01\x00AI\x02' + b'\x00' * 7 + b'\x3e\x00' + b'\x00' * 44


class FakeAnswer(io.BytesIO):
    def __init__(self, body, length=None):
        super().__init__(body)
        self.headers = {'Content-Length': str(len(body) if length is None else length)}

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.close()


class FakeOpener:
    def __init__(self, body):
        self.body = body

    def open(self, request, timeout):
        return FakeAnswer(self.body)


class EpicTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.home = Path(self.directory.name)
        self.env = {'HOME': str(self.home), 'XDG_DATA_HOME': str(self.home / 'data'), 'XDG_DATA_DIRS': str(self.home / 'none')}
        for name in ('MIN_BYTES', 'CHUNK'):
            item = patch.object(epic, name, 64)
            item.start()
            self.addCleanup(item.stop)
        for name in ('extract_icon', 'register_scheme', 'refresh_menu'):
            item = patch.object(epic, name, return_value=None)
            item.start()
            self.addCleanup(item.stop)

    def run_install(self, body):
        out = io.StringIO()
        with patch.object(epic.urllib.request, 'build_opener', return_value=FakeOpener(body)):
            code = epic.install(self.env, out)
        return code, [json.loads(line) for line in out.getvalue().splitlines()]

    def test_appimage_mark(self):
        self.assertTrue(epic.is_appimage(APPIMAGE_HEAD))
        self.assertFalse(epic.is_appimage(b'<html>' + b'\x00' * 60))
        self.assertFalse(epic.is_appimage(b'\x7fELF\x02\x01\x01\x00\x00\x00\x00' + b'\x00' * 53))

    def test_status_names_the_library_the_launcher_misses(self):
        self.assertEqual(epic.status(self.env)['needs'], [])
        self.run_install(APPIMAGE_HEAD + b'x' * 200)
        with patch.object(epic, 'has_library', return_value=False):
            self.assertEqual(epic.status(self.env)['needs'], ['libatomic'])
        with patch.object(epic, 'has_library', return_value=True):
            self.assertEqual(epic.status(self.env)['needs'], [])

    def test_install_keeps_an_appimage_and_adds_a_menu_entry(self):
        code, steps = self.run_install(APPIMAGE_HEAD + b'x' * 200)
        self.assertEqual(code, 0)
        self.assertEqual(steps[-1]['step'], 'done')
        appimage = epic.appimage_path(self.env)
        self.assertTrue(appimage.stat().st_mode & 0o100)
        entry = epic.desktop_path(self.env).read_text()
        self.assertIn(f'Exec=', entry)
        self.assertIn(str(appimage), entry)
        self.assertIn('MimeType=x-scheme-handler/com.epicgames.launcher;', entry)
        self.assertEqual(epic.status(self.env), {'installed': True, 'ours': True, 'path': str(appimage), 'needs': []})

    def test_an_error_page_is_not_kept(self):
        code, steps = self.run_install(b'<html>' + b'x' * 200)
        self.assertEqual(code, 1)
        self.assertEqual(steps[-1], {'step': 'failed', 'reason': 'not-appimage'})
        self.assertFalse(epic.appimage_path(self.env).exists())
        self.assertFalse(list(epic.install_dir(self.env).glob('*.part')))
        self.assertFalse(epic.status(self.env)['installed'])

    def test_a_short_download_fails(self):
        code, steps = self.run_install(b'x' * 10)
        self.assertEqual((code, steps[-1]['reason']), (1, 'size'))

    def test_redirects_stay_on_epic(self):
        handler = epic.OnlyEpic()
        with self.assertRaises(epic.urllib.error.HTTPError):
            handler.redirect_request(None, None, 303, '', {}, 'https://example.com/EpicGamesLauncher.AppImage')
        with self.assertRaises(epic.urllib.error.HTTPError):
            handler.redirect_request(None, None, 303, '', {}, 'http://content-download-egs.distro.on.epicgames.com/x')

    def test_finds_a_launcher_installed_another_way(self):
        apps = self.home / 'none/applications'
        apps.mkdir(parents=True)
        (apps / 'epic.desktop').write_text('[Desktop Entry]\nExec=/opt/epic-games-launcher/EpicGamesLauncher %u\n')
        (apps / 'heroic.desktop').write_text('[Desktop Entry]\nExec=heroic --epic-games-launcher\n')
        self.assertEqual(epic.status(self.env), {'installed': True, 'ours': False, 'path': str(apps / 'epic.desktop'), 'needs': []})

    def test_remove_takes_out_what_install_added(self):
        self.run_install(APPIMAGE_HEAD + b'x' * 200)
        epic.remove(self.env, io.StringIO())
        self.assertFalse(epic.desktop_path(self.env).exists())
        self.assertFalse(epic.install_dir(self.env).exists())


if __name__ == '__main__':
    unittest.main()
