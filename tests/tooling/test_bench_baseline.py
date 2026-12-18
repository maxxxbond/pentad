import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/bench-baseline.py'
SPEC = importlib.util.spec_from_file_location('bench_baseline', SCRIPT)
BENCH = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BENCH)


def stat(pid, user=0, system=0, start=80, state=b'S'):
    fields = [state, *([b'0'] * 19)]
    for index, value in ((11, user), (12, system), (19, start)):
        fields[index] = str(value).encode()
    return str(pid).encode() + b' (odd) comm\n(name)) ' + b' '.join(fields)


class BaselineTests(unittest.TestCase):
    def test_stat_parsing_excludes_child_runtime_and_handles_comm(self):
        self.assertEqual(BENCH.process_stat(stat(42, 17, 7)), (42, b'S', 80, 24))
        with self.assertRaises(ValueError):
            BENCH.process_stat(b'42 (short) S 0')

    def test_summarize_real_units_and_separate_clocks(self):
        before = (80, 100, 1_000_000_000, 3140, {(1, 70): 2, (2, 75): 3})
        after = (80, 125, 6_000_000_000, 3142, {(1, 70): 5, (2, 75): 6})
        result = BENCH.summarize(before, after, 100, 1_200_000_000, 7_000_000_000)
        self.assertEqual(result['interval_cpu_percent_one_core'], 5.0)
        self.assertEqual(result['startup_to_frame_queued_ms'], 400)
        self.assertEqual(result['observed_thread_wakeups'], 6)
        self.assertEqual(result['observed_thread_wakeups_per_minute'], 72)
        self.assertEqual(result['idle_pss_kib_after'], 3142)

    def test_missing_and_changed_wakeups_are_not_zero(self):
        before = (80, 100, 1_000_000_000, None, {(1, 70): 2})
        for wakes in (None, {(1, 71): 6}, {(1, 70): 1}):
            with self.subTest(wakes=wakes):
                result = BENCH.summarize(before, (80, 101, 2_000_000_000, None, wakes), 100)
                self.assertIsNone(result['observed_thread_wakeups'])
                self.assertIsNone(result['idle_pss_kib_after'])
                self.assertIsNone(result['startup_to_frame_queued_ms'])
        result = BENCH.summarize(before, (80, 100, 2_000_000_000, 1, {(1, 70): 2}), 100)
        self.assertEqual(result['observed_thread_wakeups'], 0)

    def test_reuse_and_out_of_range_frame_stamp_fail(self):
        before = (80, 100, 1_000_000_000, 3140, None)
        with self.assertRaisesRegex(ValueError, 'reused'):
            BENCH.summarize(before, (81, 101, 2_000_000_000, 3140, None), 100)
        for ready in (1, 7_000_000_001):
            with self.assertRaisesRegex(ValueError, 'stamp'):
                BENCH.summarize(before, (80, 101, 2_000_000_000, 3140, None), 100, ready, 7_000_000_000)

    def test_reads_kernel_wakeups_not_context_switches(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proc = root / '42'
            task = proc / 'task/42'
            task.mkdir(parents=True)
            scheduler = root / 'sys/kernel/sched_schedstats'
            scheduler.parent.mkdir(parents=True)
            (proc / 'stat').write_bytes(stat(42))
            (proc / 'smaps_rollup').write_bytes(b'Rss: 996 kB\nPss: 700 kB\nPss_Anon: 200 kB\n')
            (task / 'stat').write_bytes(stat(42))
            (task / 'sched').write_bytes(b'nr_switches : 90\nstats.nr_wakeups : 7\n')
            scheduler.write_bytes(b'1\n')
            result = BENCH.snapshot(proc)
            self.assertEqual(result[3:], (700, {(42, 80): 7}))
            scheduler.write_bytes(b'0\n')
            self.assertIsNone(BENCH.snapshot(proc)[4])
            scheduler.write_bytes(b'1\n')
            (task / 'sched').write_bytes(b'nr_switches : 90\n')
            self.assertIsNone(BENCH.snapshot(proc)[4])

    @unittest.skipUnless(sys.platform == 'linux', 'uses Linux procfs')
    def test_cli_measures_disposable_process_without_controlling_it(self):
        with subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(2)']) as fixture:
            run = subprocess.run([sys.executable, str(SCRIPT), '--pid', str(fixture.pid),
                                  '--seconds', '0.25'], capture_output=True, text=True, timeout=5)
            self.assertIsNone(fixture.poll())
            fixture.terminate()
            fixture.wait(timeout=5)
        self.assertEqual(run.returncode, 0, run.stderr)
        output = json.loads(run.stdout)
        self.assertGreaterEqual(output['interval_seconds'], 0.24)
        self.assertGreaterEqual(output['interval_cpu_percent_one_core'], 0)
        self.assertIsNone(output['startup_to_frame_queued_ms'])
        self.assertNotIn('pid', output)

    @unittest.skipUnless(sys.platform == 'linux', 'uses Linux procfs')
    def test_cli_refuses_missing_process_without_emitting_zero_report(self):
        run = subprocess.run([sys.executable, str(SCRIPT), '--pid', str(2**31 - 1), '--seconds', '0.25'],
                             capture_output=True, text=True, timeout=5)
        self.assertEqual(run.returncode, 1)
        self.assertEqual(run.stdout, '')
        self.assertIn('Measurement unavailable', run.stderr)

    def test_cli_rejects_nonfinite_interval(self):
        run = subprocess.run([sys.executable, str(SCRIPT), '--pid', '1', '--seconds', 'nan'],
                             capture_output=True, text=True, timeout=5)
        self.assertEqual(run.returncode, 2)
        self.assertEqual(run.stdout, '')


if __name__ == '__main__':
    unittest.main()
