import importlib.util
import io
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_firewall.py'
SPEC = importlib.util.spec_from_file_location('pentad_firewall', MODULE)
fw = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fw)


def done(stdout='', code=0, stderr=''):
    return subprocess.CompletedProcess([], code, stdout, stderr)


class FakeSystem:
    """Answers firewall-cmd, ip, nmcli and systemctl the way they print."""

    def __init__(self, running=True, zone_of_interface='public', services='dhcpv6-client ssh',
                 ports='53317/tcp', available='ssh kdeconnect mdns syncthing', deny=False, readable=True):
        self.running = running
        self.zone_of_interface = zone_of_interface
        self.services = services
        self.ports = ports
        self.available = available
        self.deny = deny
        self.readable = readable
        self.calls = []

    def __call__(self, argv, timeout=fw.TIMEOUT):
        self.calls.append(list(argv))
        program, args = argv[0], argv[1:]
        if program == 'pkcheck':
            return done() if self.readable else done('', 2, 'Authorization requires authentication')
        if program == 'pkexec':
            if self.deny:
                return done('', 126)
            program, args = args[0], args[1:]
            if program == 'install':
                return done()
        if program == 'ip':
            return done(json.dumps([{'dst': 'default', 'dev': 'enp9s0'}]))
        if program == 'nmcli' and 'show' in args:
            return done('7d0c3a2e-1111-4222-8333-944455556666:Wired connection 1:enp9s0\n'
                        'a1b2c3d4-0000-4000-8000-000000000000:tailscale0:tailscale0\n')
        if program == 'nmcli':
            return done()
        if program == 'systemctl':
            if args[0] == 'is-active':
                return done('active\n') if self.running else done('inactive\n', 3)
            return done('enabled\n') if args[0] == 'is-enabled' else done()
        if program == 'busctl':
            method, rest = args[7], args[9:]
            if method == 'getZoneOfInterface':
                return done(json.dumps({'type': 's', 'data': [self.zone_of_interface]}))
            if method == 'getDefaultZone':
                return done(json.dumps({'type': 's', 'data': ['public']}))
            if method == 'listServices':
                return done(json.dumps({'type': 'as', 'data': [self.available.split()]}))
            if method == 'getServices':
                return done(json.dumps({'type': 'as', 'data': [self.services.split()]}))
            if method == 'getPorts':
                return done(json.dumps({'type': 'aas', 'data': [[port.split('/') for port in self.ports.split()]]}))
            return done('', 1, 'unknown method')
        if args == ['--state'] or args[0].startswith('--get') or args[-1].startswith('--list'):
            raise AssertionError('firewall-cmd must not be used to read: ' + ' '.join(argv))
        if self.deny:
            return done('', 11, 'Authorization failed.')
        return done()


def ask(request, system, which=True, client=None):
    with patch.object(fw, 'run', system), \
            patch.object(fw.shutil, 'which', lambda name: '/usr/bin/' + name if which else None), \
            patch.object(fw, 'client', lambda: client), \
            patch('sys.stdin', io.StringIO(json.dumps(request) + '\n')), \
            patch('sys.stdout', new_callable=io.StringIO) as out:
        fw.main(['pentad_firewall.py'])
        return json.loads(out.getvalue())


class Status(unittest.TestCase):
    def test_without_firewalld(self):
        self.assertEqual(ask({'operation': 'status'}, FakeSystem(), which=False), {'ok': True, 'installed': False})

    def test_stopped(self):
        reply = ask({'operation': 'status'}, FakeSystem(running=False))
        self.assertEqual(reply, {'ok': True, 'installed': True, 'running': False, 'enabled': True})

    def test_running_reads_the_zone_of_the_default_route(self):
        reply = ask({'operation': 'status'}, FakeSystem(zone_of_interface='home'))
        self.assertEqual(reply['zone'], 'home')
        self.assertEqual(reply['interface'], 'enp9s0')
        self.assertEqual(reply['connection'], 'Wired connection 1')
        self.assertEqual(reply['services'], ['dhcpv6-client', 'ssh'])
        self.assertEqual(reply['ports'], ['53317/tcp'])
        self.assertIn('kdeconnect', reply['available'])

    def test_rules_are_not_read_when_that_would_ask_for_a_password(self):
        system = FakeSystem(readable=False)
        reply = ask({'operation': 'status'}, system)
        self.assertTrue(reply['running'])
        self.assertIs(reply['rules'], False)
        self.assertNotIn('services', reply)
        self.assertFalse([call for call in system.calls if 'getServices' in call or 'getPorts' in call])
        self.assertIs(ask({'operation': 'status'}, FakeSystem())['rules'], True)

    def test_interface_without_zone_uses_the_default_zone(self):
        reply = ask({'operation': 'status'}, FakeSystem(zone_of_interface=''))
        self.assertEqual(reply['zone'], 'public')


class Changes(unittest.TestCase):
    def test_service_is_changed_now_and_for_good(self):
        system = FakeSystem()
        reply = ask({'operation': 'service', 'service': 'kdeconnect', 'enabled': True}, system)
        self.assertEqual(reply, {'ok': True, 'zone': 'public'})
        writes = [call for call in system.calls if any(arg.startswith('--add-service') for arg in call)]
        self.assertEqual(writes, [['firewall-cmd', '--zone=public', '--add-service=kdeconnect'],
                                  ['firewall-cmd', '--permanent', '--zone=public', '--add-service=kdeconnect']])

    def test_unknown_and_malformed_services_are_refused(self):
        self.assertEqual(ask({'operation': 'service', 'service': 'telnet', 'enabled': True}, FakeSystem())['reason'],
                         'unknown-service')
        self.assertEqual(ask({'operation': 'service', 'service': 'x; rm -rf', 'enabled': True}, FakeSystem())['reason'],
                         'invalid-service')

    def test_denied_password(self):
        reply = ask({'operation': 'service', 'service': 'kdeconnect', 'enabled': True}, FakeSystem(deny=True))
        self.assertEqual(reply['reason'], 'denied')

    def test_ports_are_checked(self):
        system = FakeSystem()
        self.assertTrue(ask({'operation': 'ports', 'ports': ['53317/tcp', '53317/udp'], 'enabled': False}, system)['ok'])
        self.assertIn(['firewall-cmd', '--permanent', '--zone=public', '--remove-port=53317/udp'], system.calls)
        for bad in (['70000/tcp'], ['10-5/tcp'], ['80/icmp'], ['80'], [], ['1/tcp'] * 17):
            self.assertEqual(ask({'operation': 'ports', 'ports': bad, 'enabled': True}, FakeSystem())['reason'],
                             'invalid-port', bad)

    def test_zone_goes_to_networkmanager_and_firewalld(self):
        system = FakeSystem()
        self.assertEqual(ask({'operation': 'zone', 'zone': 'home'}, system), {'ok': True, 'zone': 'home'})
        self.assertIn(['nmcli', 'connection', 'modify', '7d0c3a2e-1111-4222-8333-944455556666', 'connection.zone', 'home'],
                      system.calls)
        self.assertIn(['firewall-cmd', '--zone=home', '--change-interface=enp9s0'], system.calls)
        self.assertEqual(ask({'operation': 'zone', 'zone': 'trusted'}, FakeSystem())['reason'], 'invalid-zone')

    def test_writes_need_a_running_firewall(self):
        reply = ask({'operation': 'service', 'service': 'ssh', 'enabled': True}, FakeSystem(running=False))
        self.assertEqual(reply['reason'], 'not-running')

    def test_running_switch_uses_systemd(self):
        system = FakeSystem(running=False)
        self.assertTrue(ask({'operation': 'running', 'enabled': True}, system)['ok'])
        self.assertIn(['pkexec', 'systemctl', 'enable', '--now', 'firewalld.service'], system.calls)
        self.assertEqual(ask({'operation': 'running', 'enabled': False}, FakeSystem(deny=True))['reason'], 'denied')

    def test_reveal_installs_the_read_rule_with_one_password(self):
        system = FakeSystem(readable=False)
        self.assertTrue(ask({'operation': 'reveal'}, system)['ok'])
        install = [call for call in system.calls if call[:2] == ['pkexec', 'install']]
        self.assertEqual(len(install), 1)
        self.assertEqual(install[0][-1], fw.RULE_PATH)
        self.assertEqual(ask({'operation': 'reveal'}, FakeSystem(deny=True))['reason'], 'denied')

    def test_rule_matches_the_packaged_file(self):
        packaged = MODULE.parents[1] / 'packaging/polkit/49-pentad-firewall.rules'
        self.assertEqual(packaged.read_text(), fw.RULE)


class Client(unittest.TestCase):
    """With firewalld's Python client the whole change goes through one connection."""

    class Zone:
        def __init__(self, log):
            self.log = log

        def addService(self, service):
            self.log.append(('permanent', 'addService', service))
            raise RuntimeError('ALREADY_ENABLED: kdeconnect')

    class Fake:
        def __init__(self):
            self.log = []

        def addService(self, zone, service):
            self.log.append(('runtime', 'addService', zone, service))

        def config(self):
            outer = self

            class Config:
                def getZoneByName(self, name):
                    return Client.Zone(outer.log)
            return Config()

    def test_already_enabled_is_not_an_error(self):
        fake = self.Fake()
        reply = ask({'operation': 'service', 'service': 'kdeconnect', 'enabled': True}, FakeSystem(), client=fake)
        self.assertEqual(reply, {'ok': True, 'zone': 'public'})
        self.assertEqual(fake.log, [('runtime', 'addService', 'public', 'kdeconnect'),
                                    ('permanent', 'addService', 'kdeconnect')])

    def test_not_authorized(self):
        fake = self.Fake()
        fake.addService = lambda zone, service: (_ for _ in ()).throw(RuntimeError('NotAuthorizedException: config'))
        reply = ask({'operation': 'service', 'service': 'kdeconnect', 'enabled': True}, FakeSystem(), client=fake)
        self.assertEqual(reply['reason'], 'denied')


if __name__ == '__main__':
    unittest.main()
