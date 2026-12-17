import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../../quickshell/services/SystemSettings.qml', import.meta.url), 'utf8');

function fixture() {
  const pending = [], operations = [], events = [], later = [];
  const state = {
    time: { ok: true, ntp: false, timezone: 'UTC' },
    reading: {}, preview: false, safeMode: false, error: '', serial: 0,
    Qt: { callLater: callback => later.push(callback) },
    request(payload, reply) {
      operations.push(payload.operation);
      pending.push({ operation: payload.operation, reply });
    },
    commandFinished(id, result) { events.push([id, result.ok, result.reason]); },
  };
  state.root = state;
  const offset = source.indexOf('    function read(');
  assert.notEqual(offset, -1, 'SystemSettings read method');
  vm.runInContext(source.slice(offset, source.lastIndexOf('\n}')), vm.createContext(state), { timeout: 1000 });
  const count = key => pending.filter(entry => entry.operation === key).length;
  function finish(key, result) {
    const index = pending.findIndex(entry => entry.operation === key);
    assert.ok(index >= 0, 'expected a pending ' + key + ' request');
    pending.splice(index, 1)[0].reply(result);
  }
  return { system: state, finish, count, operations, events, later };
}

test('a time read finishing after a confirmed NTP change cannot strand the old value', () => {
  const f = fixture();
  f.system.refreshTime();
  const id = f.system.setNtp(true);
  f.finish('set-ntp', { ok: true });
  assert.deepEqual(f.events, [[id, true, undefined]]);
  assert.equal(f.count('time'), 1, 'keep one read in flight');
  f.finish('time', { ok: true, ntp: false, timezone: 'Stale UTC snapshot' });
  assert.equal(f.system.time.timezone, 'UTC', 'do not publish the superseded snapshot');
  assert.equal(f.count('time'), 1, 'start one fresh read after draining the stale reply');
  f.finish('time', { ok: true, ntp: true, timezone: 'UTC' });
  assert.equal(f.system.time.ntp, true);
  assert.deepEqual(f.operations, ['time', 'set-ntp', 'time']);
});

test('a read that completed before the write is refreshed immediately on success', () => {
  const f = fixture();
  f.system.refreshTime();
  f.system.setNtp(true);
  f.finish('time', { ok: true, ntp: false, timezone: 'UTC' });
  assert.equal(f.count('time'), 0);
  f.finish('set-ntp', { ok: true });
  f.system.refreshTime(); // A second page asking for the same read should not dirty it.
  assert.equal(f.count('time'), 1);
  f.finish('time', { ok: true, ntp: true, timezone: 'UTC' });
  assert.equal(f.system.time.ntp, true);
  assert.equal(f.count('time'), 0);
});

test('two confirmed writes to one read key coalesce and do not touch another key', () => {
  const f = fixture();
  f.system.refreshTime();
  f.system.refreshDefaultApps();
  f.system.refreshTime(); // Normal mount/reopen requests still deduplicate.
  f.system.setNtp(true);
  f.system.setTimezone('Europe/Berlin');
  f.finish('set-timezone', { ok: true });
  f.finish('set-ntp', { ok: true }); // Writes can answer out of request order.
  assert.equal(f.count('time'), 1);
  f.finish('default-apps', { ok: true, categories: [{ category: 'web' }] });
  assert.equal(f.system.defaultApps.categories[0].category, 'web');
  assert.equal(f.count('default-apps'), 0, 'must not retrigger unrelated reads');
  f.finish('time', { ok: false, reason: 'timeout' });
  assert.equal(f.system.time.timezone, 'UTC', 'superseded failure does not clear a confirmed value');
  assert.equal(f.count('time'), 1);
  f.finish('time', { ok: true, ntp: true, timezone: 'Europe/Berlin' });
  assert.equal(f.system.time.timezone, 'Europe/Berlin');
  assert.equal(f.count('time'), 0);
  assert.equal(f.operations.filter(key => key === 'time').length, 2);
});

test('each read key can be invalidated while the other completes', () => {
  const f = fixture();
  f.system.refreshTime();
  f.system.refreshDefaultApps();
  f.system.setNtp(false);
  f.system.setDefaultApp('web', 'example.browser.desktop');
  f.finish('set-default-app', { ok: true });
  f.finish('set-ntp', { ok: true });
  f.finish('default-apps', { ok: false, reason: 'timeout' });
  assert.equal(f.count('default-apps'), 1);
  f.finish('default-apps', { ok: true, categories: [{ category: 'web', current: 'example.browser.desktop' }] });
  assert.equal(f.count('time'), 1, 'an unrelated fresh read leaves the time invalidation pending');
  f.finish('time', { ok: true, ntp: true, timezone: 'Stale UTC snapshot' });
  assert.equal(f.system.time.ntp, false);
  assert.equal(f.count('time'), 1);
  f.finish('time', { ok: true, ntp: false, timezone: 'UTC' });
  assert.equal(f.system.defaultApps.categories[0].current, 'example.browser.desktop');
  assert.equal(f.count('time') + f.count('default-apps'), 0);
});

test('a later write during the follow-up read invalidates that read too', () => {
  const f = fixture();
  f.system.refreshTime();
  f.system.setNtp(true);
  f.finish('set-ntp', { ok: true });
  f.finish('time', { ok: true, ntp: false, timezone: 'UTC' });
  f.system.setTimezone('Europe/Berlin');
  f.finish('set-timezone', { ok: true });
  f.finish('time', { ok: true, ntp: true, timezone: 'UTC' });
  assert.equal(f.system.time.ntp, false, 'neither superseded reply is published');
  f.finish('time', { ok: true, ntp: true, timezone: 'Europe/Berlin' });
  assert.equal(f.system.time.timezone, 'Europe/Berlin');
  assert.equal(f.operations.filter(key => key === 'time').length, 3);
});

test('failed and read-only writes retain their existing acknowledgement and refresh policy', () => {
  const f = fixture();
  f.system.refreshTime();
  const denied = f.system.setNtp(true);
  f.finish('set-ntp', { ok: false, reason: 'denied' });
  f.finish('time', { ok: true, ntp: false, timezone: 'UTC' });
  assert.equal(f.system.error, 'denied');
  assert.equal(f.count('time'), 0, 'a denied write does not invalidate a running read');
  f.system.safeMode = true;
  const blocked = f.system.setNtp(true);
  f.later.shift()();
  assert.deepEqual(f.events, [[denied, false, 'denied'], [blocked, false, 'safe-mode']]);
  assert.deepEqual(f.operations, ['time', 'set-ntp']);
});
