import importlib.util
import io
import json
import socket
import sys
import tempfile
import threading
import time
import unittest
import urllib.request
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location('pentad_gsi', TOOLS / 'pentad_gsi.py')
gsi = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gsi)


class ConfigTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.library = Path(self.temp.name)
        apps = self.library / 'steamapps'
        apps.mkdir()
        (apps / 'appmanifest_730.acf').write_text('"AppState"\n{\n\t"appid"\t\t"730"\n\t"installdir"\t\t"Counter-Strike Global Offensive"\n}\n')
        self.cfg = apps / 'common' / 'Counter-Strike Global Offensive' / 'game' / 'csgo' / 'cfg'
        self.cfg.mkdir(parents=True)

    def test_installs_once_and_keeps_its_token(self):
        first = gsi.install(31377, [self.library])
        self.assertEqual(first['state'], 'installed')
        text = (self.cfg / gsi.NAME).read_text()
        self.assertIn('"uri"        "http://127.0.0.1:31377/"', text)
        self.assertIn(first['token'], text)
        self.assertEqual(gsi.install(31377, [self.library])['token'], first['token'])
        self.assertEqual(gsi.remove([self.library]), {'state': 'removed'})
        self.assertFalse((self.cfg / gsi.NAME).exists())
        self.assertEqual(gsi.remove([self.library]), {'state': 'missing'})

    def test_without_cs2_nothing_is_written(self):
        self.assertEqual(gsi.install(31377, [Path(self.temp.name) / 'empty'])['state'], 'missing')

    def test_only_states_with_the_token_are_accepted(self):
        self.assertIsNone(gsi.accepted(b'{"auth":{"token":"wrong"}}', 'a' * 32))
        self.assertIsNone(gsi.accepted(b'not json', 'a' * 32))
        self.assertEqual(gsi.accepted(json.dumps({'auth': {'token': 'a' * 32}, 'x': 1}).encode(), 'a' * 32)['x'], 1)


class ServeTest(unittest.TestCase):
    def test_prints_each_posted_state_as_a_line(self):
        with socket.socket() as probe:
            probe.bind(('127.0.0.1', 0))
            port = probe.getsockname()[1]
        out = io.StringIO()
        direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        thread = threading.Thread(target=gsi.serve, args=(port, 'b' * 32, out), daemon=True)
        thread.start()
        body = json.dumps({'auth': {'token': 'b' * 32}, 'player': {'state': {'round_kills': 3}}}).encode()
        for attempt in range(50):
            try:
                with direct.open(urllib.request.Request(f'http://127.0.0.1:{port}/', data=body), timeout=2) as answer:
                    self.assertEqual(answer.status, 200)
                break
            except OSError:
                time.sleep(0.05)
        with self.assertRaises(urllib.error.HTTPError):
            direct.open(urllib.request.Request(f'http://127.0.0.1:{port}/', data=b'{"auth":{}}'), timeout=2)
        self.assertEqual(json.loads(out.getvalue().splitlines()[0])['player']['state']['round_kills'], 3)


if __name__ == '__main__':
    unittest.main()
