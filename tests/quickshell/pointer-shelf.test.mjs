import test from 'node:test';
import assert from 'node:assert/strict';
import { MODES, GRIP, place, collected, dragUris, next } from '../../quickshell/logic/pointer-shelf.mjs';

test('the card opens away from the nearest screen edges, with its corner under the pointer', () => {
  assert.deepEqual(place(400, 300, 1920, 1080, 32), { right: false, bottom: false, marginX: 400 - GRIP.x - 32, marginY: 300 - GRIP.y - 32 });
  assert.deepEqual(place(1800, 1000, 1920, 1080, 32), { right: true, bottom: true, marginX: 120 - GRIP.x - 32, marginY: 80 - GRIP.y - 32 });
  // At the very edge the margin never goes negative, so the card stays on the screen.
  assert.deepEqual(place(2, 1079, 1920, 1080, 32), { right: false, bottom: true, marginX: 0, marginY: 0 });
  assert.deepEqual(place(5000, -40, 1920, 1080, 0), { right: true, bottom: false, marginX: 0, marginY: 0 });
});

test('with no pointer position the card opens in the upper middle', () => {
  const spot = place(NaN, NaN, 1920, 1080, 32);
  assert.deepEqual(spot, { right: false, bottom: false, marginX: 960 - GRIP.x - 32, marginY: 360 - GRIP.y - 32 });
  assert.deepEqual(place(10, 10, 0, 0, 32), { right: false, bottom: false, marginX: 0, marginY: 0 });
});

test('the stack holds what arrived since the shelf opened, newest first', () => {
  const entries = [{ id: 'a' }, { id: 'b' }, { id: 'c' }, null, { id: 4 }];
  assert.deepEqual(collected(entries, ['a']), [{ id: 'c' }, { id: 'b' }]);
  assert.deepEqual(collected(entries, ['a', 'b', 'c']), []);
  assert.deepEqual(collected(null, null), []);
});

test('dragging the stack carries each file or address once, and no notes', () => {
  const uriOf = entry => entry.uri;
  assert.deepEqual(dragUris([{ uri: 'file:///a' }, { uri: '' }, { uri: 'https://x.test/' }, { uri: 'file:///a' }, {}], uriOf),
    ['file:///a', 'https://x.test/']);
  assert.deepEqual(dragUris(undefined, uriOf), []);
});

test('a drag makes the waiting card a target, a wait makes it the list, a kept item makes it the stack', () => {
  assert.equal(next('probe', 'drag'), 'target');
  assert.equal(next('probe', 'wait'), 'list');
  assert.equal(next('target', 'wait'), 'target', 'the probe running out does not take the target away');
  assert.equal(next('list', 'drag'), 'list', 'the list has its own drop zone');
  for (const mode of MODES) assert.equal(next(mode, 'kept'), 'stack');
  assert.equal(next('stack', 'list'), 'list');
  assert.equal(next('stack', 'drag'), 'stack');
  assert.equal(next('nonsense', 'other'), 'probe');
});
