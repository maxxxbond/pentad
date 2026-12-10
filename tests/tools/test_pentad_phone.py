import importlib.util
import io
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_phone.py'
SPEC = importlib.util.spec_from_file_location('pentad_phone', MODULE)
phone = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(phone)


class FakeBus:
    """Answers busctl calls the way `busctl --json=short` prints them."""

    def __init__(self, devices):
        self.devices = devices
        self.calls = []

    def __call__(self, *args):
        self.calls.append(args)
        verb, path = args[0], args[2]
        if verb == 'call' and args[4] == 'devices':
            return {'type': 'as', 'data': [list(self.devices)]}
        if verb == 'call' and args[4] == 'forceOnNetworkChange':
            return {'type': '', 'data': []}
        device_id = path.split('/')[4] if path.count('/') >= 4 else ''
        device = self.devices.get(device_id)
        if device is None:
            raise phone.PhoneError('failed')
        if verb == 'call' and args[4] == 'loadedPlugins':
            return {'type': 'as', 'data': [device['plugins']]}
        if verb == 'call':
            return {'type': '', 'data': []}
        name = args[4]
        if path.endswith('/battery'):
            value = device.get(name)
            if value is None:
                raise phone.PhoneError('failed')
            return {'type': 'i' if name == 'charge' else 'b', 'data': value}
        return {'type': 's', 'data': device[name]}


def run(request, bus):
    with patch.object(phone, 'busctl', bus), patch('sys.stdin', io.StringIO(json.dumps(request) + '\n')), \
            patch('sys.stdout', new_callable=io.StringIO) as out:
        phone.main(['pentad_phone.py'])
    return json.loads(out.getvalue())


PIXEL = {'name': 'Pixel', 'type': 'phone', 'isReachable': True, 'charge': 81, 'isCharging': False,
         'plugins': ['kdeconnect_battery', 'kdeconnect_findmyphone', 'kdeconnect_share', 'kdeconnect_ping']}
TABLET = {'name': 'Tab', 'type': 'tablet', 'isReachable': False, 'plugins': []}


class PhoneTests(unittest.TestCase):
    def test_lists_paired_devices_reachable_first_with_battery_and_actions(self):
        reply = run({'operation': 'list'}, FakeBus({'tab_1': TABLET, 'pixel_2': PIXEL}))
        self.assertTrue(reply['ok'])
        self.assertEqual([item['id'] for item in reply['devices']], ['pixel_2', 'tab_1'])
        self.assertEqual(reply['devices'][0]['battery'], {'percent': 81, 'charging': False})
        self.assertEqual(reply['devices'][0]['actions'], ['ring', 'share'])
        self.assertIsNone(reply['devices'][1]['battery'])
        self.assertEqual(reply['devices'][1]['actions'], [])

    def test_the_device_query_asks_for_paired_devices_only(self):
        bus = FakeBus({})
        self.assertEqual(run({'operation': 'list'}, bus), {'ok': True, 'devices': []})
        self.assertEqual(bus.calls[0][3:], ('org.kde.kdeconnect.daemon', 'devices', 'bb', 'false', 'true'))

    def test_a_missing_daemon_or_busctl_is_unavailable(self):
        def missing(*args):
            raise phone.PhoneError('unavailable')
        self.assertEqual(run({'operation': 'list'}, missing), {'ok': False, 'reason': 'unavailable'})
        with patch.object(phone.subprocess, 'run', side_effect=FileNotFoundError()):
            with self.assertRaises(phone.PhoneError) as caught:
                phone.busctl('call')
        self.assertEqual(caught.exception.reason, 'unavailable')

    def test_busctl_errors_map_to_reasons(self):
        absent = subprocess.CompletedProcess([], 1, '', 'Call failed: The name org.kde.kdeconnect was not provided')
        with patch.object(phone.subprocess, 'run', return_value=absent):
            with self.assertRaises(phone.PhoneError) as caught:
                phone.busctl('call')
        self.assertEqual(caught.exception.reason, 'unavailable')
        with patch.object(phone.subprocess, 'run', side_effect=subprocess.TimeoutExpired('busctl', 4)):
            with self.assertRaises(phone.PhoneError) as caught:
                phone.busctl('call')
        self.assertEqual(caught.exception.reason, 'timeout')

    def test_actions_call_the_device_plugins(self):
        bus = FakeBus({'pixel_2': PIXEL})
        self.assertEqual(run({'operation': 'ring', 'device': 'pixel_2'}, bus), {'ok': True})
        self.assertEqual(bus.calls[-1][2:5], ('/modules/kdeconnect/devices/pixel_2/findmyphone',
                                              'org.kde.kdeconnect.device.findmyphone', 'ring'))
        reply = run({'operation': 'share', 'device': 'pixel_2', 'urls': ['file:///tmp/a b.png', 'https://x.org']}, bus)
        self.assertEqual(reply, {'ok': True, 'count': 2})
        self.assertEqual(bus.calls[-1][5:], ('s', 'https://x.org'))
        self.assertEqual(run({'operation': 'clipboard', 'device': 'pixel_2'}, bus), {'ok': True})

    def test_discover_asks_the_daemon_to_look_again(self):
        bus = FakeBus({})
        self.assertEqual(run({'operation': 'discover'}, bus), {'ok': True})
        self.assertEqual(bus.calls[-1][2:5], ('/modules/kdeconnect', 'org.kde.kdeconnect.daemon', 'forceOnNetworkChange'))

    def test_rejects_unsafe_input(self):
        bus = FakeBus({'pixel_2': PIXEL})
        self.assertEqual(run({'operation': 'ring', 'device': '../x'}, bus)['reason'], 'invalid-device')
        self.assertEqual(run({'operation': 'share', 'device': 'pixel_2', 'urls': ['javascript:alert(1)']}, bus)['reason'],
                         'invalid-urls')
        self.assertEqual(run({'operation': 'share', 'device': 'pixel_2', 'urls': []}, bus)['reason'], 'invalid-urls')
        self.assertEqual(run({'operation': 'nope', 'device': 'pixel_2'}, bus)['reason'], 'unknown-operation')
        self.assertEqual(bus.calls, [])


if __name__ == '__main__':
    unittest.main()
