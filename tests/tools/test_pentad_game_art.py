import importlib.util
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
SPEC = importlib.util.spec_from_file_location('pentad_game_art', TOOLS / 'pentad_game_art.py')
art = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(art)


def kv(table):
    """Steam's binary KeyValues, the way the client writes appcache/stats."""
    out = b''
    for key, value in table.items():
        name = key.encode() + b'\0'
        if isinstance(value, dict):
            out += b'\x00' + name + kv(value)
        elif isinstance(value, str):
            out += b'\x01' + name + value.encode() + b'\0'
        elif isinstance(value, float):
            out += b'\x03' + name + struct.pack('<f', value)
        else:
            out += b'\x02' + name + struct.pack('<i', value)
    return out + b'\x08'


SCHEMA = {'1145360': {'gamename': 'Hades', 'stats': {
    '1': {'type': '1', 'name': 'stat_runs', 'id': 1},
    '2': {'type': '4', 'id': 2, 'bits': {
        '0': {'name': 'ACH_FIRST', 'bit': 0, 'display': {'name': {'english': 'First escape', 'ukrainian': 'Перша втеча'}}},
        '1': {'name': 'ACH_RUNS', 'bit': 1, 'display': {'name': {'english': 'Fifty runs', 'ukrainian': 'П’ятдесят забігів'}},
              'progress': {'min_val': '0', 'max_val': '50', 'value': {'operation': 'statvalue', 'operand1': 'stat_runs'}}},
        '2': {'name': 'ACH_SECRET', 'bit': 2, 'display': {'name': {'english': 'Secret'}, 'hidden': '1'},
              'progress': {'max_val': '10', 'value': {'operand1': 'stat_runs'}}},
        '3': {'name': 'ACH_TEN', 'bit': 3, 'display': {'name': {'english': 'Ten runs'}},
              'progress': {'max_val': '10', 'value': {'operand1': 'stat_runs'}}},
        '4': {'name': 'ACH_BOSS', 'bit': 4, 'display': {'name': {'english': 'Beat the boss', 'ukrainian': 'Перемогти боса'},
              'desc': {'english': 'Win against the last boss.', 'ukrainian': 'Здолайте останнього боса.'}}},
    }},
}}}
USER = {'cache': {'crc': 1, '1': {'data': 34}, '2': {'data': 0b1001}}}


class KeyValuesTest(unittest.TestCase):
    def test_round_trip(self):
        self.assertEqual(art.read_kv(kv(USER)), USER)
        self.assertEqual(art.read_kv(kv({'f': 1.5}))['f'], 1.5)
        with self.assertRaises(ValueError):
            art.read_kv(b'\x09bad\0')


class AchievementsTest(unittest.TestCase):
    def test_counts_and_nearest_locked_progress(self):
        result = art.summarize(art.read_kv(kv(SCHEMA)), art.read_kv(kv(USER)), 'ukrainian')
        self.assertEqual(result['total'], 5)
        self.assertEqual(result['unlocked'], 2)
        # Ten runs is unlocked (bit 3), the hidden one stays hidden: only Fifty runs is left to chase.
        self.assertEqual(result['progress'], [{'name': 'П’ятдесят забігів', 'value': 34, 'max': 50}])
        # A locked one that Steam keeps no count for comes with its description and no bar.
        self.assertEqual(result['locked'], [{'name': 'Перемогти боса', 'description': 'Здолайте останнього боса.'}])

    def test_no_stats_file_of_the_player(self):
        result = art.summarize(art.read_kv(kv(SCHEMA)), {}, 'english')
        self.assertEqual((result['total'], result['unlocked']), (5, 0))
        self.assertEqual(result['progress'][0], {'name': 'Fifty runs', 'value': 0, 'max': 50})

    def test_reads_steam_cache_folder(self):
        with tempfile.TemporaryDirectory() as home:
            stats = Path(home) / '.local/share/Steam/appcache/stats'
            stats.mkdir(parents=True)
            (stats / 'UserGameStatsSchema_1145360.bin').write_bytes(kv(SCHEMA))
            (stats / 'UserGameStats_123_1145360.bin').write_bytes(kv(USER))
            with mock.patch.object(art, 'HOME', Path(home)), mock.patch.dict(os.environ, {'LANG': 'en_US.UTF-8'}):
                self.assertEqual(art.achievements('1145360')['unlocked'], 2)
                self.assertEqual(art.achievements('999'), {})
                self.assertEqual(art.achievements('../x'), {})

    def test_game_without_achievements(self):
        self.assertEqual(art.summarize({'1': {'stats': {}}}, {}), {})


class CutoutTest(unittest.TestCase):
    def test_judge(self):
        width, height = 10, 9
        standing = bytes(255 if 3 <= x <= 6 else 0 for _ in range(height) for x in range(width))
        self.assertEqual(art.judge(standing, width, height), '')
        floating = bytes(255 if 3 <= x <= 6 and y < 5 else 0 for y in range(height) for x in range(width))
        self.assertEqual(art.judge(floating, width, height), 'poor')
        everything = bytes([255] * width * height)
        self.assertEqual(art.judge(everything, width, height), 'poor')
        low = bytes(255 if 3 <= x <= 6 and y > 5 else 0 for y in range(height) for x in range(width))
        self.assertEqual(art.judge(low, width, height), 'poor')

    def test_missing_model(self):
        with tempfile.TemporaryDirectory() as folder:
            picture = Path(folder) / 'hero.jpg'
            picture.write_bytes(b'x')
            with mock.patch.object(art, 'VENV_PYTHON', Path(folder) / 'none'), mock.patch.object(art, 'CACHE', Path(folder) / 'c'):
                self.assertEqual(art.cutout(str(picture)), {'cutout': '', 'reason': 'missing'})
            self.assertEqual(art.cutout(str(Path(folder) / 'gone.jpg'))['reason'], 'failed')


if __name__ == '__main__':
    unittest.main()
