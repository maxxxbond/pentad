import test from 'node:test';
import assert from 'node:assert/strict';
import { actionPhase, inkRole, CopyReceipt } from '../../quickshell/logic/action-feedback.mjs';

test('busy wins over a stale outcome; a lost/failed result is never success', () => {
  for (const error of [true, false]) for (const success of [true, false])
    assert.equal(actionPhase(true, error, success), 'pending');
  assert.equal(actionPhase(false, true, true), 'error');
  assert.equal(actionPhase(false, false, false), 'idle');
  assert.equal(actionPhase(false, false, true), 'success');
  assert.equal(inkRole('success'), 'success');
  assert.equal(inkRole('error'), 'error');
  assert.equal(inkRole('pending'), 'accent');
});

test('accepting a request is not a copy; reject repeats and ignore duplicate receipts', () => {
  const request = new CopyReceipt(), states = [], callbacks = [];
  const copy = text => request.copy(text, (value, done) => {
    assert.equal(value, 'selection'); callbacks.push(done); return true;
  }, state => states.push(state));
  assert.equal(copy(''), false);
  assert.equal(copy('selection'), true);
  assert.deepEqual(states, ['pending']);
  assert.equal(copy('selection'), false);
  assert.equal(callbacks.length, 1);
  callbacks[0]({ ok: true }); callbacks[0]({ ok: false });
  assert.deepEqual(states, ['pending', 'success']);
});

test('unavailable writer and explicit failures allow retry; malformed replies are not confirmed', () => {
  const request = new CopyReceipt(), states = [];
  for (const writer of [null, () => false, (_, done) => { done({}); return true; }, (_, done) => { done({ ok: false }); return true; }])
    assert.equal(request.copy('item', writer, state => states.push(state)), true);
  assert.deepEqual(states, Array(4).fill(['pending', 'error']).flat());
  request.copy('item', (_, done) => { done({ ok: true }); return true; }, state => states.push(state));
  assert.equal(states.at(-1), 'success');
});

test('retargeting/destroy discards late callbacks and equal values in another row stay independent', () => {
  const first = new CopyReceipt(), second = new CopyReceipt(), a = [], b = [], callbacks = [];
  const writer = (_, done) => { callbacks.push(done); return true; };
  first.copy('same', writer, state => a.push(state));
  second.copy('same', writer, state => b.push(state));
  first.reset();
  first.copy('next', writer, state => a.push(state));
  callbacks[0]({ ok: true }); callbacks[1]({ ok: false });
  assert.deepEqual(a, ['pending', 'pending']);
  assert.deepEqual(b, ['pending', 'error']);
  first.reset(); callbacks[2]({ ok: true });
  assert.deepEqual(a, ['pending', 'pending']);
});
