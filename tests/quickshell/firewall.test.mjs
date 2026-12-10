import test from 'node:test';
import assert from 'node:assert/strict';
import * as Firewall from '../../quickshell/logic/firewall.mjs';

const running = (extra = {}) => Firewall.parseStatus(Object.assign({ ok: true, installed: true, running: true, enabled: true,
  zone: 'public', interface: 'enp9s0', connection: 'Wired', services: ['dhcpv6-client', 'ssh'], ports: [],
  available: ['ssh', 'kdeconnect', 'mdns', 'syncthing'] }, extra));

test('the status reply becomes a state', () => {
  assert.equal(Firewall.parseStatus(null).kind, 'unavailable');
  assert.equal(Firewall.parseStatus({ ok: false, reason: 'timeout' }).reason, 'timeout');
  assert.equal(Firewall.parseStatus({ ok: true, installed: false }).kind, 'missing');
  assert.deepEqual(Firewall.parseStatus({ ok: true, installed: true, running: false, enabled: false }), { kind: 'stopped', enabled: false });
  const state = running({ ports: ['53317/tcp', 'junk', 7] });
  assert.equal(state.kind, 'running');
  assert.deepEqual(state.ports, ['53317/tcp']);
});

test('apps unknown to this firewalld are left out, port apps always show', () => {
  const ids = Firewall.apps(running()).map(item => item.id);
  assert.deepEqual(ids, ['kdeconnect', 'localsend', 'syncthing', 'ssh', 'mdns']);
  assert.deepEqual(Firewall.apps(Firewall.parseStatus({ ok: true, installed: false })), []);
});

test('an app is let in by its service or by all of its ports', () => {
  const state = running({ services: ['kdeconnect'], ports: ['53317/tcp'] });
  assert.equal(Firewall.allowed(Firewall.app('kdeconnect'), state), true);
  assert.equal(Firewall.allowed(Firewall.app('localsend'), state), false);
  assert.equal(Firewall.allowed(Firewall.app('localsend'), running({ ports: ['53317/udp', '53317/tcp'] })), true);
});

test('the phone is blocked only by a running firewall that knows KDE Connect', () => {
  assert.equal(Firewall.blocks(running(), 'kdeconnect'), true);
  assert.equal(Firewall.blocks(running({ services: ['kdeconnect'] }), 'kdeconnect'), false);
  assert.equal(Firewall.blocks(running({ available: ['ssh'] }), 'kdeconnect'), false);
  assert.equal(Firewall.blocks(Firewall.parseStatus({ ok: true, installed: true, running: false }), 'kdeconnect'), false);
  assert.equal(Firewall.blocks(null, 'kdeconnect'), false);
});

test('rules opened by hand are listed apart, the built-in DHCP rule is not', () => {
  const state = running({ services: ['dhcpv6-client', 'ssh', 'samba'], ports: ['8080/tcp', '53317/tcp', '53317/udp'] });
  assert.deepEqual(Firewall.otherRules(state), [{ kind: 'service', value: 'samba' }, { kind: 'port', value: '8080/tcp' }]);
  assert.equal(Firewall.allowedCount(state), 4);
});

test('zone choice is home, public or neither', () => {
  assert.equal(Firewall.zoneChoice(running({ zone: 'home' })), 'home');
  assert.equal(Firewall.zoneChoice(running({ zone: 'work' })), '');
});

test('typed ports', () => {
  assert.deepEqual(Firewall.parsePort('8080', 'both'), ['8080/tcp', '8080/udp']);
  assert.deepEqual(Firewall.parsePort(' 3000 - 3010 ', 'tcp'), ['3000-3010/tcp']);
  assert.deepEqual(Firewall.parsePort('53', 'udp'), ['53/udp']);
  for (const bad of ['', '0', '70000', '10-5', 'http', '80/tcp']) assert.equal(Firewall.parsePort(bad, 'tcp'), null, bad);
});

test('every failure has words', () => {
  for (const reason of ['denied', 'timeout', 'whatever']) assert.ok(Firewall.errorText(reason).length > 0);
  assert.equal(Firewall.sampleState().kind, 'running');
});

test('rules that cannot be read without a password are unknown, never blocked', () => {
  const state = running({ rules: false, services: ['ssh'] });
  assert.equal(state.rules, false);
  assert.deepEqual(state.services, []);
  assert.equal(Firewall.blocks(state, 'kdeconnect'), false);
  assert.equal(Firewall.allowed(Firewall.app('ssh'), state), false);
  assert.deepEqual(Firewall.otherRules(state), []);
  assert.equal(running().rules, true);
});
