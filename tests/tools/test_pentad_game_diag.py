import importlib.util
import json
import os
import signal
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[2] / 'tools'
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location('pentad_game_diag', TOOLS / 'pentad_game_diag.py')
diag = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(diag)
import pentad_play as play  # noqa: E402

START = 1_800_000_000


def frame_log(times, step=0.05):
    """A MangoHud log with one row per `step` seconds."""
    rows = [f'{round(1000 / value)},{value},10,0,90,60,70,0,0,7.5,0,12,0,4,4500,{int(index * step * 1e9)}'
            for index, value in enumerate(times)]
    return '\n'.join(['os,cpu,gpu,ram,kernel,driver,cpuscheduler', 'Arch,Ryzen 7,Radeon RX,32,6.18,Mesa 25,',
                      'fps,frametime,cpu_load,cpu_power,gpu_load,cpu_temp,gpu_temp,gpu_core_clock,gpu_mem_clock,'
                      'gpu_vram_used,gpu_power,ram_used,swap_used,process_rss,cpu_mhz,elapsed'] + rows) + '\n'


def sample(at, **more):
    base = {'t': at, 'cpu': 40, 'game': [200, 6000], 'others': [], 'mem': [12000, 32000], 'psi': [0, 0, 0],
            'gpu': {'busy': 95, 'vram': [8000, 16000], 'temp': 70}, 'mhz': 4500}
    base.update(more)
    return base


class ProcessTest(unittest.TestCase):
    def test_family_is_everything_under_steams_reaper(self):
        table = {1: ('systemd', 0, 0, 0), 10: ('steam', 1, 0, 0), 20: ('reaper', 10, 0, 0), 21: ('proton', 20, 0, 0),
                 22: ('wineserver', 21, 0, 0), 23: ('game.exe', 21, 0, 0), 30: ('chrome', 1, 0, 0), 11: ('steamwebhelper', 10, 0, 0)}
        self.assertEqual(diag.family_of(23, table), {20, 21, 22, 23})

    def test_a_native_game_started_from_a_shell_is_its_own_family(self):
        table = {1: ('systemd', 0, 0, 0), 5: ('bash', 1, 0, 0), 6: ('game', 5, 0, 0), 7: ('helper', 6, 0, 0)}
        self.assertEqual(diag.family_of(6, table), {6, 7})

    def test_reads_proc_and_measures_the_difference(self):
        with tempfile.TemporaryDirectory() as folder:
            proc = Path(folder)

            def write(cpu, game_ticks, other_ticks, swapped):
                for pid, name, parent, ticks in ((50, 'game', 1, game_ticks), (60, 'chrome', 1, other_ticks)):
                    (proc / str(pid)).mkdir(exist_ok=True)
                    (proc / str(pid) / 'stat').write_text(
                        f'{pid} ({name}) S {parent} 1 1 0 -1 0 0 0 0 0 {ticks} 0 0 0 20 0 1 0 100 1000 2560 0\n')
                    (proc / str(pid) / 'io').write_text('read_bytes: 0\nwrite_bytes: 0\n')
                (proc / 'stat').write_text(f'cpu  {cpu} 0 0 {1000 - cpu} 0 0 0 0\n')
                (proc / 'meminfo').write_text('MemTotal: 32768000 kB\nMemAvailable: 1024000 kB\n')
                (proc / 'vmstat').write_text(f'pswpin {swapped}\npswpout 0\n')
                (proc / 'pressure').mkdir(exist_ok=True)
                (proc / 'pressure' / 'io').write_text('some avg10=21.50 avg60=1.00 avg300=0.10 total=1\n')

            clock = iter([100.0, 102.0])
            sampler = diag.Sampler(50, proc=proc, drm=proc / 'none', hwmon=proc / 'none', clock=lambda: next(clock), nvidia=lambda: {})
            write(100, 0, 0, 0)
            self.assertIsNone(sampler.sample())
            write(600, 2 * diag.CLOCK_TICKS * 3, 2 * diag.CLOCK_TICKS, 4000)
            line = sampler.sample()
        self.assertEqual(line['game'][0], 300)
        self.assertEqual(line['others'], [['chrome', 100]])
        self.assertEqual(line['mem'], [1000, 32000])
        self.assertEqual(line['swap'], 2000)
        self.assertEqual(line['psi'][1], 21.5)


class LogTest(unittest.TestCase):
    def test_tail_reads_only_what_is_new_and_cuts_a_huge_log(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'game.log'
            path.write_text('hello\nerr:d3d:fail one\npart')
            tail = diag.LogTail(path, limit=40)
            self.assertEqual(tail.new_lines(), ['hello', 'err:d3d:fail one'])
            with open(path, 'a') as handle:
                handle.write('ial\n' + 'x' * 60 + '\n')
            self.assertEqual(tail.new_lines()[0], 'partial')
            self.assertEqual(path.stat().st_size, 0)

    def test_error_lines_hide_the_home_folder(self):
        lines = ['info: fine', r'err:module:import_dll Library steam_api64.dll (which is needed by L"C:\\users\\max\\game.exe") not found',
                 'Failed to open /home/max/.local/share/x']
        found, count = diag.error_lines(lines)
        self.assertEqual(count, 2)
        self.assertNotIn('info', found[0])
        self.assertEqual(diag.clean_line('open /home/max/.steam/x', home='/home/max'), 'open ~/.steam/x')
        self.assertEqual(diag.clean_line(r'C:\users\max\AppData', home='/home/max'), r'C:\users\user\AppData')

    def test_launch_variables_keep_a_persons_own(self):
        self.assertEqual(diag.launch_environment({'PROTON_LOG': '1'}), {})
        extra = diag.launch_environment({'DXVK_LOG_LEVEL': 'debug'})
        self.assertEqual(extra['WINEDEBUG'], 'fixme-all')
        self.assertEqual(extra['DXVK_LOG_PATH'], 'none')
        self.assertNotIn('DXVK_LOG_LEVEL', extra)

    def test_events_are_checked(self):
        self.assertEqual(diag.parse_event('{"event": "clip-saved", "label": "Clip saved"}'), {'event': 'clip-saved', 'label': 'Clip saved'})
        self.assertIsNone(diag.parse_event('{"event": "rm -rf"}'))
        self.assertIsNone(diag.parse_event('nonsense'))


class FramesTest(unittest.TestCase):
    def test_rows_get_wall_clock_times_from_the_files_end(self):
        series, system = diag.frame_series(frame_log([5.0] * 100), START + 60)
        self.assertEqual(len(series), 100)
        self.assertAlmostEqual(series[-1][0], START + 60)
        self.assertAlmostEqual(series[0][0], START + 60 - 99 * 0.05)
        self.assertEqual(system['gpu'], 'Radeon RX')

    def test_a_long_frame_among_short_ones_is_a_stutter(self):
        times = [5.0] * 400 + [90.0, 120.0] + [5.0] * 400 + [60.0] + [5.0] * 100
        series, _ = diag.frame_series(frame_log(times), START + 100)
        found = diag.stutters(series)
        self.assertEqual(len(found), 2)
        self.assertEqual(found[0]['worst'], 120)
        self.assertAlmostEqual(found[0]['seconds'], 0.05)

    def test_a_slow_but_steady_game_does_not_stutter(self):
        series, _ = diag.frame_series(frame_log([33.0, 35.0, 31.0, 40.0] * 300), START + 100)
        self.assertEqual(diag.stutters(series), [])


class CausesTest(unittest.TestCase):
    def setUp(self):
        self.calm = [sample(START + index * 2) for index in range(60)]
        self.usual = diag.usual_load(self.calm)

    def why(self, **more):
        samples = self.calm[:30] + [sample(START + 60, **more)] + self.calm[31:]
        return [item['cause'] for item in diag.causes_at(START + 61, START + 61.2, samples, [], diag.usual_load(samples))]

    def test_full_video_memory(self):
        self.assertEqual(self.why(gpu={'busy': 95, 'vram': [15900, 16000], 'temp': 70}), ['vram'])

    def test_another_program_is_named(self):
        samples = self.calm[:30] + [sample(START + 60, others=[['chrome', 180]])] + self.calm[31:]
        found = diag.causes_at(START + 61, START + 61.2, samples, [], diag.usual_load(samples))
        self.assertEqual(found[0], {'cause': 'process', 'name': 'chrome', 'value': 180})

    def test_a_program_that_is_always_busy_is_not_blamed(self):
        samples = [sample(START + index * 2, others=[['obs', 120]]) for index in range(60)]
        self.assertEqual(diag.causes_at(START + 61, START + 61.2, samples, [], diag.usual_load(samples)), [])

    def test_steams_shader_processing(self):
        self.assertEqual(self.why(others=[['fossilize_repla', 700]]), ['shaders'])

    def test_memory_disk_heat_and_processor(self):
        self.assertEqual(self.why(mem=[200, 32000]), ['memory'])
        self.assertEqual(self.why(psi=[0, 30, 0], disk=[['steam', 80]]), ['disk'])
        self.assertEqual(self.why(gpu={'busy': 95, 'vram': [8000, 16000], 'temp': 96}), ['heat'])
        self.assertEqual(self.why(cpu=97), ['cpu'])

    def test_the_game_loading(self):
        self.assertEqual(self.why(gpu={'busy': 40, 'vram': [8000, 16000], 'temp': 70}, game=[420, 6000]), ['loading'])

    def test_errors_and_an_event_just_before(self):
        samples = self.calm[:30] + [sample(START + 60, log=['err:d3d fail'], logs=12)] + self.calm[31:]
        events = [{'t': START + 59, 'event': 'clip-saved', 'label': 'Clip saved'}]
        found = diag.causes_at(START + 61, START + 61.2, samples, events, self.usual)
        self.assertEqual([item['cause'] for item in found], ['errors', 'event'])
        self.assertEqual(found[1]['name'], 'Clip saved')

    def test_nothing_measured_gives_nothing(self):
        self.assertEqual(diag.causes_at(START + 500, START + 501, self.calm, [], self.usual), [])


class CrashTest(unittest.TestCase):
    def test_a_device_lost_in_the_log_is_named(self):
        crash = diag.find_crash({'code': 1, 'signal': 0}, ['info: ok', 'err:   DxvkSubmissionQueue: Command submission failed: VK_ERROR_DEVICE_LOST'], [], 600)
        self.assertEqual(crash['cause'], 'gpu-lost')
        self.assertIn('VK_ERROR_DEVICE_LOST', crash['evidence'])
        self.assertFalse(crash['early'])

    def test_the_kernel_killing_the_game_for_memory_wins(self):
        crash = diag.find_crash({'code': None, 'signal': 9}, ['Unhandled exception'], ['Out of memory: Killed process 4242 (game.exe)'], 900)
        self.assertEqual(crash['cause'], 'memory')

    def test_a_missing_library_is_named(self):
        crash = diag.find_crash({'code': 53, 'signal': 0},
                                ['err:module:import_dll Library steam_api64.dll (which is needed by L"game.exe") not found'], [], 5)
        self.assertEqual((crash['cause'], crash['detail'], crash['early']), ('missing', 'steam_api64.dll', True))

    def test_a_segfault_signal_without_a_log(self):
        crash = diag.find_crash({'code': None, 'signal': int(signal.SIGSEGV)}, [], [], 300)
        self.assertEqual(crash['cause'], 'access')

    def test_a_normal_quit_is_not_a_crash(self):
        self.assertIsNone(diag.find_crash({'code': 0, 'signal': 0}, ['warn: Failed to load optional thing', 'Fatal error ignored'], [], 300))
        self.assertIsNone(diag.find_crash({'code': None, 'signal': 15}, ['info: bye'], [], 300))
        self.assertIsNone(diag.find_crash({}, [], [], 300))

    def test_an_odd_exit_code_alone_is_not_a_crash(self):
        self.assertIsNone(diag.find_crash({'code': 3, 'signal': 0}, ['info: shutting down'], [], 300))


class ReportTest(unittest.TestCase):
    def make(self, folder, log_lines, code=1, times=None):
        root, frames, timeline = Path(folder) / 'diag', Path(folder) / 'frames', Path(folder) / 'timeline'
        path, handle = diag.open_log('steam-730', START, root)
        os.write(handle, ('\n'.join(log_lines) + '\n').encode())
        os.close(handle)
        diag.write_run(dict(key='steam-730', pid=77, started=START, log=str(path), proton='Proton 9.0', ended=START + 120,
                            code=code, signal=0), root)
        samples = [sample(START + index * 2) for index in range(60)]
        samples[20] = sample(START + 40, others=[['chrome', 240]], log=['err: thing 0x12 failed'], logs=1)
        (root / f'samples-{START}.jsonl').write_text(''.join(json.dumps(item) + '\n' for item in samples))
        if times:
            frames.mkdir()
            log = frames / 'game_2027-01-15_08-00-00.csv'
            log.write_text(frame_log(times))
            os.utime(log, (START + 100, START + 100))
        return diag.build_report(START, 'steam-730', 'Counter-Strike 2', START + 120, root, frames, timeline, kernel=lambda *_: []), root, timeline

    def test_a_crash_with_stutters_makes_a_report_and_timeline_marks(self):
        # 2000 rows of 50 ms end at START+100, so row 800 is at START+40: when chrome got busy.
        times = [5.0] * 800 + [140.0] + [5.0] * 1199
        with tempfile.TemporaryDirectory() as folder:
            report, root, timeline = self.make(folder, ['info: start', 'wine: Unhandled page fault on read access to 0000000000000000'], times=times)
            text = Path(report['reportPath']).read_text()
            marks = [json.loads(line) for line in (timeline / f'diagnostics-{START}.jsonl').read_text().splitlines()]
        self.assertEqual(report['crash']['cause'], 'access')
        self.assertEqual(report['played'], 120)
        self.assertEqual(report['lag']['count'], 1)
        self.assertEqual(report['lag']['causes'][0]['cause'], 'process')
        self.assertEqual(report['lag']['causes'][0]['name'], 'chrome')
        self.assertEqual(report['lag']['episodes'][0]['text'], 'Another program took the processor: chrome; The game started printing errors')
        self.assertIn('What happened: The game crashed on its own (memory access error)', text)
        self.assertIn('Proton: Proton 9.0', text)
        self.assertIn('1x Another program took the processor: chrome', text)
        self.assertIn('Unhandled page fault', text)
        self.assertEqual([mark['kind'] for mark in marks], ['error', 'stutter', 'crash'])
        self.assertEqual(marks[1]['source'], 'diagnostics')
        self.assertEqual(marks[1]['detail']['cause'], 'process')
        self.assertAlmostEqual(marks[1]['t'], (START + 40) * 1000, delta=100)

    def test_a_clean_session_writes_nothing(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / 'diag'
            root.mkdir()
            report = diag.build_report(START, 'steam-1', 'Game', START + 300, root, Path(folder) / 'frames', Path(folder) / 'timeline',
                                       kernel=lambda *_: [])
            self.assertIsNone(report['crash'])
            self.assertIsNone(report['lag'])
            self.assertNotIn('reportPath', report)
            self.assertFalse((Path(folder) / 'timeline').exists())

    def test_old_files_are_removed(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'logs').mkdir()
            old, new = root / 'logs' / 'old.log', root / 'samples-1.jsonl'
            old.write_text('x')
            new.write_text('x')
            os.utime(old, (START, START))
            os.utime(new, (START + 8 * 86400, START + 8 * 86400))
            diag.prune(root, now=START + 8 * 86400)
            self.assertFalse(old.exists())
            self.assertTrue(new.exists())


class PlayTest(unittest.TestCase):
    def test_the_game_runs_as_a_child_with_its_output_and_exit_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)

            class Diag:
                launch_environment = staticmethod(diag.launch_environment)
                proton_of = staticmethod(diag.proton_of)
                open_log = staticmethod(lambda key, started: diag.open_log(key, started, root))
                write_run = staticmethod(lambda record: diag.write_run(record, root))

            code = play.play_watched([sys.executable, '-c', 'import os,sys; print(os.environ["WINEDEBUG"]); sys.stderr.write("boom\\n"); sys.exit(7)'],
                                     dict(os.environ), 'steam-730', diag=Diag)
            runs = diag.runs_between(0, 1e12, root)
            log = Path(runs[0]['log']).read_text()
        self.assertEqual(code, 7)
        self.assertEqual((runs[0]['code'], runs[0]['signal'], runs[0]['key']), (7, 0, 'steam-730'))
        self.assertEqual(sorted(log.split()), ['boom', 'fixme-all'])

    def test_diagnostics_alone_ask_for_the_launch_option(self):
        settings = dict(upscale=False, fpsLimit=0, lowLatency=False, screen='', frameStats=False, diagnostics=True, profiles={})
        self.assertTrue(play.hook_wanted(settings, mangohud=False))
        self.assertFalse(play.hook_wanted(dict(settings, diagnostics=False), mangohud=False))


if __name__ == '__main__':
    unittest.main()
