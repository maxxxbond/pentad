import test from 'node:test';
import assert from 'node:assert/strict';
import { parseList, primaryDevice, can, batteryLabel, shareableUris, sampleState }
  from '../../quickshell/logic/phone.mjs';

test('a failed or missing reply is unavailable with its reason', () => {
  assert.deepEqual(parseList({ ok: false, reason: 'unavailable' }), { kind: 'unavailable', reason: 'unavailable', devices: [] });
  assert.equal(parseList(null).reason, 'io');
});

test('devices are cleaned: unknown actions dropped, battery clamped, missing names fall back to the id', () => {
  const state = parseList({ ok: true, devices: [
    { id: 'a', name: '', reachable: true, battery: { percent: 140, charging: 1 }, actions: ['share', 'ping', 'ring'] },
    { name: 'no id' }, null] });
  assert.equal(state.devices.length, 1);
  assert.deepEqual(state.devices[0], { id: 'a', name: 'a', type: 'phone', reachable: true,
    battery: { percent: 100, charging: false }, actions: ['ring', 'share'] });
});

test('the primary device is the first reachable one', () => {
  const state = parseList({ ok: true, devices: [{ id: 'far', reachable: false }, { id: 'near', reachable: true }] });
  assert.equal(primaryDevice(state).id, 'near');
  assert.equal(primaryDevice(parseList({ ok: true, devices: [{ id: 'far' }] })), null);
  assert.equal(primaryDevice({ kind: 'unavailable', devices: [] }), null);
});

test('actions need a reachable device that offers them', () => {
  const phone = sampleState().devices[0];
  assert.equal(can(phone, 'ring'), true);
  assert.equal(can({ ...phone, reachable: false }, 'ring'), false);
  assert.equal(can({ ...phone, actions: [] }, 'share'), false);
  assert.equal(can(null, 'share'), false);
});

test('battery label is the percent', () => {
  assert.equal(batteryLabel({ battery: { percent: 76, charging: false } }), '76%');
  assert.equal(batteryLabel({ battery: { percent: 5, charging: true } }), '5%');
  assert.equal(batteryLabel({ battery: null }), '');
});

test('only local files and web links are shared, all or nothing', () => {
  assert.deepEqual(shareableUris(['file:///home/a.png', ' https://x.org ']), { ok: true, uris: ['file:///home/a.png', 'https://x.org'] });
  assert.equal(shareableUris(['file:///a', 'smb://host/b']).ok, false);
  assert.equal(shareableUris([]).ok, false);
  assert.equal(shareableUris(Array(65).fill('file:///a')).ok, false);
});
