import importlib.util
import io
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_battery.py'
SPEC = importlib.util.spec_from_file_location('pentad_battery', MODULE)
battery = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(battery)

BAT = '/org/freedesktop/UPower/devices/battery_BAT0'
AC = '/org/freedesktop/UPower/devices/line_power_AC'


class FakeUPower:
    """Answers `busctl --system --json=short` calls the way UPower 1.90 does."""

    def __init__(self, supported=True, enabled=False, thresholds=True):
        self.props = {AC: {'Type': 1, 'PowerSupply': True},
                      BAT: {'Type': 2, 'PowerSupply': True, 'ChargeStartThreshold': 75, 'ChargeEndThreshold': 80,
                            'ChargeThresholdEnabled': enabled}}
        if thresholds:
            self.props[BAT]['ChargeThresholdSupported'] = supported
        self.calls = []

    def __call__(self, *args):
        self.calls.append(args)
        args = [arg for arg in args if not arg.startswith('--')]
        if args[0] == 'call' and args[4] == 'EnumerateDevices':
            return {'type': 'ao', 'data': [[AC, BAT]]}
        if args[0] == 'call' and args[4] == 'EnableChargeThreshold':
            self.props[BAT]['ChargeThresholdEnabled'] = args[6] == 'true'
            return None
        if args[0] == 'get-property':
            values = self.props[args[2]]
            if args[4] not in values:
                raise battery.BatteryError('unsupported')
            return {'type': 'x', 'data': values[args[4]]}
        raise AssertionError(args)


def run(request, bus):
    with patch.object(battery, 'busctl', bus), patch('sys.stdin', io.StringIO(json.dumps(request) + '\n')), \
            patch('sys.stdout', new_callable=io.StringIO) as out:
        battery.main(['pentad_battery.py'])
    return json.loads(out.getvalue())


class BatteryTests(unittest.TestCase):
    def test_status_reads_the_laptop_battery_thresholds(self):
        self.assertEqual(run({'operation': 'status'}, FakeUPower(enabled=True)),
                         {'ok': True, 'supported': True, 'enabled': True, 'start': 75, 'end': 80, 'device': BAT})

    def test_unsupported_battery_or_old_upower(self):
        self.assertFalse(run({'operation': 'status'}, FakeUPower(supported=False))['supported'])
        self.assertFalse(run({'operation': 'status'}, FakeUPower(thresholds=False))['supported'])
        self.assertEqual(run({'operation': 'set-limit', 'enabled': True}, FakeUPower(supported=False)),
                         {'ok': False, 'reason': 'unsupported'})

    def test_set_limit_calls_upower_and_reads_back(self):
        bus = FakeUPower()
        reply = run({'operation': 'set-limit', 'enabled': True}, bus)
        self.assertTrue(reply['enabled'])
        call = [args for args in bus.calls if 'EnableChargeThreshold' in args][0]
        self.assertEqual(call[-2:], ('b', 'true'))
        self.assertIn('--allow-interactive-authorization=yes', call)
        self.assertEqual(run({'operation': 'set-limit', 'enabled': 'yes'}, bus), {'ok': False, 'reason': 'invalid-request'})

    def test_no_battery(self):
        bus = FakeUPower()
        del bus.props[BAT]
        bus.props[BAT] = {'Type': 2, 'PowerSupply': False}
        self.assertEqual(run({'operation': 'status'}, bus), {'ok': False, 'reason': 'no-battery'})

    def test_busctl_errors_map_to_reasons(self):
        cases = [(FileNotFoundError(), 'unavailable'), (subprocess.TimeoutExpired('busctl', 5), 'timeout')]
        for effect, reason in cases:
            with patch.object(battery.subprocess, 'run', side_effect=effect):
                with self.assertRaises(battery.BatteryError) as caught:
                    battery.busctl('call')
            self.assertEqual(caught.exception.reason, reason)
        for stderr, reason in (('Unknown property ChargeThresholdSupported', 'unsupported'),
                               ('Access denied: NotAuthorized', 'denied'), ('boom', 'failed')):
            done = subprocess.CompletedProcess([], 1, '', stderr)
            with patch.object(battery.subprocess, 'run', return_value=done):
                with self.assertRaises(battery.BatteryError) as caught:
                    battery.busctl('call')
            self.assertEqual(caught.exception.reason, reason)


if __name__ == '__main__':
    unittest.main()
