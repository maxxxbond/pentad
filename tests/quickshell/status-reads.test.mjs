import test from 'node:test';
import assert from 'node:assert/strict';
import { withConsumer, withoutConsumer, createReadGate } from '../../quickshell/logic/status-reads.mjs';

test('named owners are idempotent and only real changes replace the observable snapshot', () => {
  const empty = Object.create(null);
  const settings = withConsumer(empty, 'settings');
  const both = withConsumer(settings, 'card');
  assert.deepEqual(Object.keys(empty), []);
  assert.deepEqual(Object.keys(settings), ['settings']);
  assert.deepEqual(Object.keys(both), ['settings', 'card']);
  assert.equal(withConsumer(both, 'card'), both);
  assert.equal(withConsumer(both, ''), both);
  assert.equal(withoutConsumer(both, 'missing'), both);
  const remaining = withoutConsumer(both, 'settings');
  assert.deepEqual(Object.keys(remaining), ['card']);
  assert.equal(withoutConsumer(remaining, 'settings'), remaining);
  assert.deepEqual(Object.keys(withoutConsumer(remaining, 'card')), []);
  assert.deepEqual(Object.keys(both), ['settings', 'card']);
});

test('owner IDs are data, including names inherited by ordinary objects', () => {
  let owners = {};
  for (const id of ['constructor', 'toString', '__proto__']) owners = withConsumer(owners, id);
  assert.deepEqual(Object.keys(owners), ['constructor', 'toString', '__proto__']);
  for (const id of Object.keys(owners)) owners = withoutConsumer(owners, id);
  assert.deepEqual(Object.keys(owners), []);
});

test('twenty arrivals during a status read request exactly one trailing read', () => {
  const gate = createReadGate();
  assert.ok(gate.begin());
  for (let i = 0; i < 20; i++) assert.equal(gate.begin(), false);
  assert.ok(gate.finish());
  assert.ok(gate.begin());
  assert.equal(gate.finish(), false);
  assert.ok(gate.begin(), 'an independent read can start after settlement');
  assert.equal(gate.finish(), false);
});

test('a trailing read can queue one further burst; other adapter instances stay independent', () => {
  const a = createReadGate(), b = createReadGate();
  assert.ok(a.begin());
  assert.ok(b.begin());
  assert.equal(a.begin(), false);
  assert.equal(b.finish(), false);
  assert.ok(a.finish());
  assert.ok(a.begin());
  for (let i = 0; i < 20; i++) assert.equal(a.begin(), false);
  assert.ok(a.finish());
  assert.ok(a.begin());
  assert.equal(a.finish(), false);
});
