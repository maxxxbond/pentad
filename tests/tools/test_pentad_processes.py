import importlib.util
import signal
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_processes.py'
SPEC = importlib.util.spec_from_file_location('pentad_processes', MODULE)
processes = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(processes)

ME = 1000


class FakeProc:
    """A /proc tree with a few processes; `tick` advances their CPU time between samples."""

    def __init__(self):
        self.dir = tempfile.TemporaryDirectory()
        self.root = Path(self.dir.name)
        (self.root / 'meminfo').write_text('MemTotal: 16384000 kB\nMemAvailable: 4096000 kB\nSwapTotal: 8192000 kB\nSwapFree: 4096000 kB\n')
        (self.root / 'loadavg').write_text('1.50 0.80 0.40 2/900 1234\n')
        (self.root / 'uptime').write_text('3600.5 7000.0\n')
        (self.root / 'swaps').write_text('Filename Type Size Used Priority\n/dev/zram0 partition 4096000 1024000 100\n')

    def add(self, pid, name, uid=ME, ticks=0, start=100, pages=2560):
        folder = self.root / str(pid)
        folder.mkdir(exist_ok=True)
        (folder / 'status').write_text(f'Name:\t{name}\nUid:\t{uid}\t{uid}\t{uid}\t{uid}\n')
        (folder / 'statm').write_text(f'10000 {pages} 0 0 0 0 0\n')
        self.set_ticks(pid, name, ticks, start)

    def set_ticks(self, pid, name, ticks, start=100):
        fields = ['S'] + ['0'] * 10 + [str(ticks), '0'] + ['0'] * 6 + [str(start)] + ['0'] * 10
        (self.root / str(pid) / 'stat').write_text(f'{pid} ({name}) ' + ' '.join(fields) + '\n')

    def close(self):
        self.dir.cleanup()


class TopTest(unittest.TestCase):
    def setUp(self):
        self.proc = FakeProc()
        self.proc.add(10, 'firefox', ticks=100)
        self.proc.add(11, 'Hyprland', ticks=0)
        self.proc.add(12, 'evil) (x', ticks=0)
        self.proc.add(13, 'rootthing', uid=0, ticks=0)

    def tearDown(self):
        self.proc.close()

    def test_lists_own_processes_busiest_first_and_marks_protected(self):
        def sleep(_):
            self.proc.set_ticks(10, 'firefox', 140)
        result = processes.top(5, root=str(self.proc.root), uid=ME, sleep=sleep, clock=iter([0.0, 0.4]).__next__)
        names = [row['name'] for row in result['processes']]
        self.assertEqual(names[0], 'firefox')
        self.assertNotIn('rootthing', names)
        self.assertIn('evil) (x', names)
        hypr = next(row for row in result['processes'] if row['name'] == 'Hyprland')
        self.assertTrue(hypr['protected'])
        self.assertGreater(result['processes'][0]['cpu'], 0)

    def test_status_reads_memory_swap_and_zram(self):
        result = processes.status(root=str(self.proc.root))
        self.assertEqual(result['memory'], {'totalMiB': 16000, 'availableMiB': 4000})
        self.assertEqual(result['swap']['usedMiB'], 4000)
        self.assertEqual(result['zram'], {'totalMiB': 4000, 'usedMiB': 1000})
        self.assertEqual(result['load'], [1.5, 0.8, 0.4])


class StopTest(unittest.TestCase):
    def setUp(self):
        self.proc = FakeProc()
        self.proc.add(10, 'firefox', start=100)
        self.proc.add(11, 'Hyprland', start=50)
        self.proc.add(13, 'rootthing', uid=0, start=20)
        self.sent = []

    def tearDown(self):
        self.proc.close()

    def kill(self, pid, sig):
        self.sent.append((pid, sig))
        (self.proc.root / str(pid) / 'stat').unlink()

    def stop(self, pid, start, name, force=False):
        return processes.stop(pid, start, name, force, root=str(self.proc.root), uid=ME, kill=self.kill, sleep=lambda _: None)

    def test_asks_to_close_then_reports_exit(self):
        self.assertEqual(self.stop(10, 100, 'firefox'), {'ok': True, 'exited': True})
        self.assertEqual(self.sent, [(10, signal.SIGTERM)])

    def test_force_kills(self):
        self.stop(10, 100, 'firefox', force=True)
        self.assertEqual(self.sent, [(10, signal.SIGKILL)])

    def test_refuses_a_reused_pid(self):
        self.assertEqual(self.stop(10, 999, 'firefox')['reason'], 'changed')
        self.assertEqual(self.stop(10, 100, 'chrome')['reason'], 'changed')
        self.assertEqual(self.sent, [])

    def test_refuses_desktop_processes_and_other_users(self):
        self.assertEqual(self.stop(11, 50, 'Hyprland')['reason'], 'denied')
        self.assertEqual(self.stop(13, 20, 'rootthing')['reason'], 'denied')
        self.assertEqual(self.stop(1, 1, 'systemd')['reason'], 'invalid-input')
        self.assertEqual(self.sent, [])

    def test_rejects_bad_input(self):
        self.assertEqual(processes.handle({'op': 'stop', 'pid': '10', 'start': 1, 'name': 'x'})['reason'], 'invalid-input')
        self.assertEqual(processes.handle({'op': 'nope'})['reason'], 'invalid-input')
        self.assertEqual(processes.handle(None)['reason'], 'invalid-input')


if __name__ == '__main__':
    unittest.main()
