import test from 'node:test';
import assert from 'node:assert/strict';
import { readingOrder, reasons, reservedHeight, shown, step } from '../../quickshell/logic/bar-behaviour.mjs';

test('without auto-hide the bar is always shown and keeps its space', () => {
  assert.equal(shown(false, {}), true);
  assert.equal(reservedHeight(false, 40, false), 40);
});

test('with auto-hide the bar hides until one reason brings it back, and windows take the full height', () => {
  assert.equal(shown(true, {}), false);
  assert.equal(shown(true, undefined), false);
  for (const reason of reasons) assert.equal(shown(true, { [reason]: true }), true, reason);
  assert.equal(shown(true, { pointer: 1, edge: 'yes' }), false, 'only true counts');
  assert.equal(reservedHeight(true, 40, false), 0);
});

test('the preview never reserves space', () => {
  assert.equal(reservedHeight(false, 40, true), 0);
});

test('arrow keys step and wrap, Home and End jump, nothing focused starts at an end', () => {
  assert.equal(step(4, 1, 'next'), 2);
  assert.equal(step(4, 3, 'next'), 0);
  assert.equal(step(4, 0, 'previous'), 3);
  assert.equal(step(4, -1, 'next'), 0);
  assert.equal(step(4, -1, 'previous'), 3);
  assert.equal(step(4, 2, 'home'), 0);
  assert.equal(step(4, 0, 'end'), 3);
  assert.equal(step(4, 9, 'next'), 0, 'a stale index starts over');
  assert.equal(step(0, 0, 'next'), -1);
});

test('stops are read left to right; empty, invisible or off-bar parts are left out', () => {
  const items = [{ x: 900, width: 30 }, { x: 12, width: 30 }, { x: 400, width: 0 }, { x: -50, width: 20 },
    { x: 2000, width: 10 }, { x: 12, width: 20 }, null];
  assert.deepEqual(readingOrder(items, 1920), [1, 5, 0]);
});
