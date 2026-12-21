import os
import runpy
import sys
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/bench-startup.py'
BENCH = runpy.run_path(str(SCRIPT))
PAIRS = BENCH['PAIRS']
FRAME = "import os; print('qml: PENTAD_FIRST_BAR_FRAME', os.environ['PENTAD_FRAME_TOKEN'], flush=True)"


class StartupTests(unittest.TestCase):
    def test_budget_boundary_and_outliers(self):
        compare = BENCH['compare']
        threshold = 100 + BENCH['BUDGET_PERCENT']
        self.assertFalse(compare([(100, threshold)] * PAIRS)['regression'])
        self.assertTrue(compare([(100, threshold + 1)] * PAIRS)['regression'])
        for slow, expected in ((8, False), (9, True)):
            pairs = [(100, threshold + 1)] * slow + [(100, 100)] * (PAIRS - slow)
            self.assertEqual(compare(pairs)['regression'], expected)
        steady = compare([(100, 100)] * (PAIRS - 1) + [(100, 1000)])
        self.assertFalse(steady['regression'])
        self.assertEqual(steady['median_change_percent'], 0)
        self.assertEqual(steady['median_absolute_deviation_percent_points'], 0)

    def test_runner_speed_changes_cancel_within_pairs(self):
        result = BENCH['compare']([(100 * i, 120 * i) for i in range(1, PAIRS + 1)])
        self.assertTrue(result['regression'])
        self.assertEqual(result['median_change_percent'], 20)

    def test_incomplete_or_invalid_pairs_never_pass(self):
        for pairs in ([], [(1, 1)], [(1, 0)] * PAIRS, [(float('nan'), 1)] * PAIRS):
            with self.subTest(pairs=pairs), self.assertRaises(ValueError):
                BENCH['compare'](pairs)

    def test_refuses_to_launch_outside_private_harness(self):
        with patch.dict(os.environ, {}, clear=True), self.assertRaisesRegex(ValueError, 'private'):
            BENCH['main'](Path.cwd())

    @unittest.skipUnless(sys.platform == 'linux', 'uses Linux procfs')
    def test_requires_matching_frame_and_clean_exit(self):
        for code in ("print('Configuration Loaded')", "print('qml: PENTAD_FIRST_BAR_FRAME stale')",
                     FRAME + '; raise SystemExit(1)', FRAME + "; print('TypeError: fixture')"):
            with self.subTest(code=code), self.assertRaises(ValueError):
                BENCH['measure']([sys.executable, '-c', code], {})

    @unittest.skipUnless(sys.platform == 'linux', 'uses Linux procfs')
    def test_timeout_and_recovery_with_loud_process(self):
        with self.assertRaises(TimeoutError):
            BENCH['measure']([sys.executable, '-c', 'import time; time.sleep(2)'], {}, timeout=0.1)
        code = "print('x' * 100000); " + FRAME
        self.assertGreater(BENCH['measure']([sys.executable, '-c', code], {}), 0)


if __name__ == '__main__':
    unittest.main()
