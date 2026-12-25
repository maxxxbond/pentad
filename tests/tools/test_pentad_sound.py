import importlib.util
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELPER = ROOT / 'tools' / 'pentad_sound.py'
spec = importlib.util.spec_from_file_location('pentad_sound', HELPER)
sound = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sound)


def ask(request, **env):
    reply = subprocess.run([sys.executable, '-I', str(HELPER)], input=json.dumps(request) + '\n', capture_output=True,
                           text=True, timeout=20, check=False, env={**os.environ, **env})
    return json.loads(reply.stdout.splitlines()[-1]) if reply.stdout else None


class SoundHelperTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)

    def program(self, name, body):
        path = self.root / 'bin' / name
        path.parent.mkdir(exist_ok=True)
        path.write_text('#!/bin/sh\n' + body)
        path.chmod(0o755)

    def env(self, **more):
        python = pathlib.Path(sys.executable).parent
        return {'PATH': f'{self.root}/bin:/usr/bin:/bin:{python}', 'XDG_RUNTIME_DIR': str(self.root), 'LADSPA_PATH': str(self.root / 'ladspa'), **more}

    def test_probe_reads_the_version_and_the_plugins(self):
        self.program('pipewire', 'echo "pipewire\nCompiled with libpipewire 1.4.9\nLinked with libpipewire 1.4.9"\n')
        (self.root / 'ladspa').mkdir()
        (self.root / 'ladspa' / 'sc4_1882.so').write_text('')
        reply = ask({'operation': 'probe'}, **self.env())
        self.assertEqual((reply['ok'], reply['pipewire'], reply['version']), (True, True, [1, 4]))
        self.assertEqual(reply['libraries'], {'rnnoise': False, 'sc4': True, 'sc4m': False, 'gate': False})

    def test_headphones_are_found_the_way_people_type_them(self):
        for query, name in (('wh1000xm4', 'WH-1000XM4'), ('hd 600', 'HD 600'), ('sony xm5', 'XM5')):
            presets = ask({'operation': 'headphones', 'query': query, 'limit': 5})['presets']
            self.assertIn(name, presets[0]['name'], query)
            self.assertLessEqual(presets[0]['preamp'], 0)
            self.assertTrue(all(band['type'] in ('PK', 'LSC', 'HSC') for band in presets[0]['bands']))
        self.assertEqual(ask({'operation': 'headphones', 'query': ' ', 'limit': 5})['presets'], [])
        self.assertEqual(ask({'operation': 'headphones', 'query': 'no such model', 'limit': 5})['presets'], [])

    def test_every_bundled_preset_parses(self):
        with open(sound.presets_path(), encoding='utf-8') as source:
            lines = [line for line in source if not line.startswith('#')]
        self.assertGreater(len(lines), 5000)
        self.assertEqual([line for line in lines if sound.parse_preset(line) is None], [])

    def test_run_writes_the_config_and_becomes_pipewire(self):
        self.program('pipewire', f'echo "$@" > {self.root}/args\n')
        config = {'context.modules': [{'name': 'a', 'args': {'x': [1]}}]}
        self.assertIsNone(ask({'operation': 'run', 'name': 'mic', 'config': config}, **self.env()))
        path = self.root / 'pentad' / 'sound' / 'mic.conf'
        self.assertEqual((self.root / 'args').read_text().strip(), f'-c {path}')
        text = path.read_text()
        self.assertTrue(text.startswith('context.modules = '))
        self.assertEqual(json.loads(text.split(' = ', 1)[1]), config['context.modules'])
        # PipeWire's reader overwrites the character after a bracket.
        self.assertNotRegex(text, r'[\]}][\]}]')

    def test_run_refuses_names_and_keys_that_could_leave_the_folder(self):
        self.program('pipewire', 'exit 0\n')
        for request in ({'name': '../x', 'config': {}}, {'name': 'mic', 'config': {'a = b\n': 1}}, {'name': 'mic', 'config': []}):
            self.assertEqual(ask({'operation': 'run', **request}, **self.env())['reason'], 'invalid')
        self.assertEqual(ask({'operation': 'nothing'})['reason'], 'unsupported')

    def test_a_missing_pipewire_is_named(self):
        os.makedirs(self.root / 'empty')
        reply = ask({'operation': 'run', 'name': 'mic', 'config': {}}, **self.env(PATH=str(self.root / 'empty')))
        self.assertEqual(reply['reason'], 'missing-pipewire')

    def test_a_broken_library_does_not_stop_the_scan(self):
        (self.root / 'ladspa').mkdir()
        (self.root / 'ladspa' / 'broken.so').write_text('not a library')
        self.assertEqual(ask({'operation': 'plugins'}, **self.env()), {'ok': True, 'plugins': []})


if __name__ == '__main__':
    unittest.main()
