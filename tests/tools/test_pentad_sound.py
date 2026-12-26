import importlib.util
import json
import math
import os
import pathlib
import random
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
        self.assertEqual(reply['libraries'], {'rnnoise': False, 'sc4': True, 'sc4m': False, 'gate': False,
                                              'deepfilter': False, 'lsp': False})
        self.assertIn('sample', reply)

    def voice(self, loud=0.1, room=0.0005, bright=0.02, quiet=3, speech=8):
        """A room, then words of 0.6 s with short pauses."""
        rate, noise = sound.SAMPLE_RATE_HZ, random.Random(1)
        samples = []
        for at in range(int((quiet + speech) * rate)):
            seconds = at / rate - quiet
            talks = seconds > 0 and seconds % 0.8 < 0.6
            samples.append(noise.uniform(-room, room) + (loud * math.sin(2 * math.pi * 200 * seconds)
                                                         + bright * math.sin(2 * math.pi * 5000 * seconds) if talks else 0))
        return samples

    def test_measuring_tells_the_voice_from_the_room(self):
        usual, quiet = sound.measure(self.voice(), 3), sound.measure(self.voice(loud=0.01, bright=0.0001), 3)
        self.assertTrue(usual['ok'])
        self.assertAlmostEqual(usual['speech'], -23, delta=1.5)
        self.assertAlmostEqual(usual['noise'], -71, delta=2)
        self.assertAlmostEqual(usual['speech'] - quiet['speech'], 20, delta=1.5)
        self.assertGreater(usual['bright'], quiet['bright'] + 15)
        self.assertLess(usual['soft'], usual['speech'] + 0.1)
        self.assertEqual(sound.measure(self.voice(loud=0, bright=0), 3)['reason'], 'silent')
        self.assertEqual(sound.measure([0.0] * 1000, 3)['reason'], 'short')

    def test_a_sample_is_recorded_measured_played_and_removed(self):
        recording, path = self.root / 'recording.wav', self.root / 'pentad' / 'sound' / 'sample.wav'
        sound.write_wav(str(recording), self.voice(quiet=1, speech=3))
        # The recorder writes to its last argument until it is interrupted.
        self.program('pw-record', f'for last; do :; done\ncp {recording} "$last"\ntrap "exit 0" INT\nwhile :; do sleep 0.05; done\n')
        self.program('pw-play', f'echo "$@" > {self.root}/args\n')
        reply = ask({'operation': 'sample', 'quiet': 1, 'speech': 2}, **self.env())
        self.assertTrue(reply['ok'], reply)
        self.assertAlmostEqual(len(sound.read_wav(str(path))) / sound.SAMPLE_RATE_HZ, 3 + sound.LEAD_IN, delta=0.01)
        self.assertIsNone(ask({'operation': 'play', 'filters': True}, **self.env()))
        self.assertIn(f'--target {sound.SAMPLE_NODE} {path}', (self.root / 'args').read_text())
        self.assertIsNone(ask({'operation': 'play', 'filters': False}, **self.env()))
        self.assertNotIn('--target', (self.root / 'args').read_text())
        self.assertEqual(ask({'operation': 'forget'}, **self.env()), {'ok': True})
        self.assertFalse(path.exists())
        path.write_bytes(b'left by an earlier shell')
        ask({'operation': 'probe'}, **self.env())
        self.assertTrue(path.exists())
        ask({'operation': 'probe', 'first': True}, **self.env())
        self.assertFalse(path.exists())
        self.assertEqual(ask({'operation': 'play', 'filters': False}, **self.env())['reason'], 'missing')

    def test_a_sample_without_a_voice_is_not_kept(self):
        recording = self.root / 'recording.wav'
        sound.write_wav(str(recording), self.voice(loud=0, bright=0, quiet=1, speech=3))
        self.program('pw-record', f'for last; do :; done\ncp {recording} "$last"\ntrap "exit 0" INT\nwhile :; do sleep 0.05; done\n')
        self.assertEqual(ask({'operation': 'sample', 'quiet': 1, 'speech': 2}, **self.env()), {'ok': False, 'reason': 'silent'})
        self.program('pw-record', 'exit 1\n')
        self.assertEqual(ask({'operation': 'sample', 'quiet': 1, 'speech': 2}, **self.env())['reason'], 'io')
        self.assertFalse((self.root / 'pentad' / 'sound' / 'sample.wav').exists())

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

    def graph(self, filtered=False):
        """What pw-dump prints for one player on one device, through a filter chain or straight."""
        node = lambda key, state, props, rate, form: {'id': key, 'type': 'PipeWire:Interface:Node', 'info': {
            'state': state, 'props': props, 'params': {'Format': [{'mediaSubtype': 'raw', 'format': form, 'rate': rate, 'channels': 2}],
                                                       'Props': [{'softVolumes': [1.0, 1.0]}]}}}
        link = lambda key, source, target: {'id': key, 'type': 'PipeWire:Interface:Link', 'info': {
            'output-node-id': source, 'input-node-id': target}}
        objects = [node(10, 'running', {'node.name': 'dac', 'node.description': 'DAC', 'media.class': 'Audio/Sink'}, 48000, 'S16LE'),
                   node(20, 'running', {'node.name': 'player', 'application.name': 'Player', 'media.class': 'Stream/Output/Audio'}, 96000, 'S24LE'),
                   node(21, 'idle', {'node.name': 'quiet', 'media.class': 'Stream/Output/Audio'}, 44100, 'F32LE')]
        if filtered:
            objects += [node(30, 'running', {'node.name': 'pentad.fx.out-1', 'media.class': 'Audio/Sink'}, 48000, 'F32P'),
                        node(31, 'running', {'node.name': 'pentad.fx.out-1.stream', 'media.class': 'Stream/Output/Audio'}, 48000, 'F32P'),
                        link(40, 20, 30), link(41, 31, 10)]
        else:
            objects.append(link(40, 20, 10))
        objects.append({'id': 50, 'type': 'PipeWire:Interface:Metadata', 'props': {'metadata.name': 'settings'}, 'metadata': [
            {'subject': 0, 'key': 'clock.rate', 'value': 48000}, {'subject': 0, 'key': 'clock.allowed-rates', 'value': '[ 48000 ]'}]})
        (self.root / 'graph.json').write_text(json.dumps(objects))
        self.program('pw-dump', f'cat "{self.root}/graph.json"\n')

    def test_a_path_leads_through_the_filters_to_the_device(self):
        for filtered in (False, True):
            self.graph(filtered)
            paths = ask({'operation': 'path'}, **self.env())['paths']
            self.assertEqual([(path['app'], path['format'], path['filtered'], path['device']['name'], path['device']['format']) for path in paths],
                             [('Player', [96000, 24, 2], filtered, 'dac', [48000, 16, 2])])

    def test_a_path_without_pipewire_is_unavailable(self):
        self.program('pw-dump', 'echo "can not connect" >&2; exit 1\n')
        self.assertEqual(ask({'operation': 'path'}, **self.env()), {'ok': False, 'reason': 'unavailable'})

    def test_following_the_rate_remembers_what_was_allowed(self):
        self.graph()
        self.program('pw-metadata', f'printf "%s " "$@" >> "{self.root}/calls"; echo >> "{self.root}/calls"\n')
        on = ask({'operation': 'follow', 'on': True, 'before': []}, **self.env())
        self.assertEqual((on['ok'], on['before'], on['rates'][-1]), (True, [48000], 192000))
        again = ask({'operation': 'follow', 'on': True, 'before': [44100, 48000]}, **self.env())
        self.assertEqual(again['before'], [44100, 48000])
        off = ask({'operation': 'follow', 'on': False, 'before': [44100, 48000]}, **self.env())
        self.assertEqual((off['before'], off['rates']), ([], [44100, 48000]))
        self.assertEqual((self.root / 'calls').read_text().splitlines()[-1].strip(), '-n settings 0 clock.allowed-rates [ 44100 48000 ]')

    def test_a_broken_library_does_not_stop_the_scan(self):
        (self.root / 'ladspa').mkdir()
        (self.root / 'ladspa' / 'broken.so').write_text('not a library')
        self.assertEqual(ask({'operation': 'plugins'}, **self.env()), {'ok': True, 'plugins': []})


if __name__ == '__main__':
    unittest.main()
