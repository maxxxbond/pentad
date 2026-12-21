import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location('pentad_game_stats', TOOLS / 'pentad_game_stats.py')
stats = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(stats)


def log(rows):
    return '\n'.join(['os,cpu,gpu,ram,kernel,driver,cpuscheduler', 'Linux,7800X3D,RX 9070,32,6.18,Mesa,',
                      'fps,frametime,cpu_load,gpu_load,cpu_temp,gpu_temp,elapsed'] + rows) + '\n'


class FramesTest(unittest.TestCase):
    def test_mean_rate_and_one_percent_low(self):
        rows = [f'250,4.0,10,90,60,70,{i}' for i in range(990)] + [f'50,20.0,10,90,60,70,{i}' for i in range(10)]
        times = stats.frame_times(log(rows))
        self.assertEqual(len(times), 1000)
        result = stats.stats(times)
        self.assertEqual(result['low1'], 50)
        self.assertEqual(result['fps'], round(1000 / ((990 * 4 + 10 * 20) / 1000)))
        self.assertEqual(stats.stats([4.0] * 5), {})
        self.assertEqual(stats.frame_times('no header'), [])

    def test_reads_only_logs_of_this_game_and_forgets_old_ones(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            now = 1_000_000_000
            fresh, earlier, old = folder / 'cs2_1.csv', folder / 'cs2_0.csv', folder / 'dota_0.csv'
            fresh.write_text(log([f'200,5.0,1,1,1,1,{i}' for i in range(100)]))
            earlier.write_text(log([f'100,10.0,1,1,1,1,{i}' for i in range(100)]))
            old.write_text(log([]))
            os.utime(fresh, (now - 10, now - 10))
            os.utime(earlier, (now - 4000, now - 4000))
            os.utime(old, (now - 8 * 24 * 3600, now - 8 * 24 * 3600))
            self.assertEqual(stats.frames(now - 3600, folder, now), {'fps': 200, 'low1': 200, 'samples': 100})
            self.assertFalse(old.exists())
            self.assertEqual(stats.frames(now, folder, now), {})


class TemperatureTest(unittest.TestCase):
    def test_reads_the_edge_sensor_of_the_card_with_the_most_memory(self):
        with tempfile.TemporaryDirectory() as directory:
            drm = Path(directory)
            for card, vram, edge in (('card0', '536870912', '52000'), ('card1', '17163091968', '64000')):
                monitor = drm / card / 'device' / 'hwmon' / 'hwmon3'
                monitor.mkdir(parents=True)
                (drm / card / 'device' / 'mem_info_vram_total').write_text(vram)
                (monitor / 'temp1_input').write_text(edge)
                (monitor / 'temp1_label').write_text('edge')
                (monitor / 'temp2_input').write_text('90000')
                (monitor / 'temp2_label').write_text('junction')
            (drm / 'card1-DP-1').mkdir()
            self.assertEqual(stats.temperature(drm, run=None), 64)

    def test_without_sensors_it_says_zero(self):
        with tempfile.TemporaryDirectory() as directory:
            original = stats.shutil.which
            stats.shutil.which = lambda name: None
            try:
                self.assertEqual(stats.temperature(Path(directory)), 0)
            finally:
                stats.shutil.which = original



class SensorsTest(unittest.TestCase):
    def test_finds_the_biggest_card_and_the_processor_package_sensor(self):
        with tempfile.TemporaryDirectory() as directory:
            drm, hwmon = Path(directory) / 'drm', Path(directory) / 'hwmon'
            for card, vram in (('card0', '536870912'), ('card1', '17163091968')):
                monitor = drm / card / 'device' / 'hwmon' / 'hwmon3'
                monitor.mkdir(parents=True)
                (drm / card / 'device' / 'mem_info_vram_total').write_text(vram)
                (drm / card / 'device' / 'mem_info_vram_used').write_text('1024')
                (monitor / 'temp1_input').write_text('50000')
                (monitor / 'temp1_label').write_text('edge')
            for name, sensors in (('nvme', [('Composite', '40000')]), ('k10temp', [('Tccd1', '60000'), ('Tctl', '70000')])):
                monitor = hwmon / ('hwmon' + name)
                monitor.mkdir(parents=True)
                (monitor / 'name').write_text(name)
                for index, (label, value) in enumerate(sensors, 1):
                    (monitor / f'temp{index}_input').write_text(value)
                    (monitor / f'temp{index}_label').write_text(label)
            found = stats.sensors(drm, hwmon)
            card = drm / 'card1' / 'device'
            self.assertEqual(found['vramUsed'], str(card / 'mem_info_vram_used'))
            self.assertEqual(found['vramTotal'], str(card / 'mem_info_vram_total'))
            self.assertEqual(found['gpuTemp'], str(card / 'hwmon' / 'hwmon3' / 'temp1_input'))
            self.assertEqual(found['cpuTemp'], str(hwmon / 'hwmonk10temp' / 'temp2_input'))

    def test_reports_nothing_without_sensors(self):
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / 'none'
            self.assertEqual(stats.sensors(missing, missing), {'vramUsed': '', 'vramTotal': '', 'gpuTemp': '', 'cpuTemp': ''})

if __name__ == '__main__':
    unittest.main()
