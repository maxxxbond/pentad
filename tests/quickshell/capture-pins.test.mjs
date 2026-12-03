import test from 'node:test';
import assert from 'node:assert/strict';
import { addPin, movePin, zoomPin, resetZoom, removePin, rehome, overflow, isPinFile, placePin,
  MAX_PINS, MIN_SCALE, MAX_SCALE, KEEP_VISIBLE } from '../../quickshell/logic/capture-pins.mjs';

const screen = { width: 1920, height: 1080 };
const file = n => '/run/user/1000/pentad-pins/pin-' + String(n).padStart(32, '0') + '.png';
const entry = (n, extra) => Object.assign({ id: 'pin-' + n, path: file(n), output: 'DP-1', x: 100, y: 200, width: 300, height: 150 }, extra);

test('only private pin files are accepted', () => {
  assert.equal(isPinFile(file(1)), true);
  for (const path of ['relative/pentad-pins/pin-' + '0'.repeat(32) + '.png', '/home/me/Pictures/shot.png',
    '/run/user/1000/pentad-pins/pin-xyz.png', '/run/user/1000/pentad-pins/../pentad-pins/pin-' + '0'.repeat(32) + '.png', 42])
    assert.equal(isPinFile(path), false, String(path));
});

test('a pin is added where the area was taken, at its own size', () => {
  const pins = addPin([], entry(1), screen);
  assert.deepEqual(pins, [{ id: 'pin-1', path: file(1), output: 'DP-1', x: 100, y: 200, width: 300, height: 150, scale: 1 }]);
  assert.equal(addPin(pins, entry(1), screen), pins, 'same id twice');
  assert.equal(addPin(pins, entry(2, { path: file(1) }), screen), pins, 'same file twice');
  assert.equal(addPin(pins, entry(3, { width: 0 }), screen), pins);
  assert.equal(addPin(pins, entry(4, { path: '/tmp/x.png' }), screen), pins);
});

test('the oldest pin gives way past the limit, and overflow names it first', () => {
  let pins = [];
  for (let i = 0; i < MAX_PINS; i++) pins = addPin(pins, entry(i), screen);
  assert.deepEqual(overflow(pins).map(pin => pin.id), ['pin-0']);
  pins = addPin(pins, entry(99), screen);
  assert.equal(pins.length, MAX_PINS);
  assert.equal(pins[0].id, 'pin-1');
  assert.equal(pins.at(-1).id, 'pin-99');
  assert.deepEqual(overflow([]), []);
});

test('moving keeps part of the pin on the output', () => {
  let pins = addPin([], entry(1), screen);
  pins = movePin(pins, 'pin-1', 5000, -300, screen);
  assert.equal(pins[0].x, screen.width - KEEP_VISIBLE);
  assert.equal(pins[0].y, 0);
  pins = movePin(pins, 'pin-1', -5000, 5000, screen);
  assert.equal(pins[0].x, KEEP_VISIBLE - 300);
  assert.equal(pins[0].y, screen.height - KEEP_VISIBLE);
  assert.equal(movePin(pins, 'missing', 1, 1, screen), pins);
  assert.equal(movePin(pins, 'pin-1', NaN, 1, screen), pins);
});

test('zoom keeps the point under the pointer and stays within limits', () => {
  let pins = addPin([], entry(1), screen);
  pins = zoomPin(pins, 'pin-1', 2, 0, 0, screen);
  assert.equal(pins[0].scale, 2);
  assert.equal(pins[0].x, 100);
  assert.equal(pins[0].y, 200);
  pins = resetZoom(pins, 'pin-1', screen);
  pins = zoomPin(pins, 'pin-1', 2, 300, 150, screen);
  assert.equal(pins[0].x, -200);
  assert.equal(pins[0].y, 50);
  for (let i = 0; i < 20; i++) pins = zoomPin(pins, 'pin-1', 2, 0, 0, screen);
  assert.equal(pins[0].scale, MAX_SCALE);
  const same = zoomPin(pins, 'pin-1', 2, 0, 0, screen);
  assert.equal(same, pins, 'no change past the limit');
  for (let i = 0; i < 20; i++) pins = zoomPin(pins, 'pin-1', 0.5, 0, 0, screen);
  assert.equal(pins[0].scale, MIN_SCALE);
  pins = resetZoom(pins, 'pin-1', screen);
  assert.equal(pins[0].scale, 1);
  assert.equal(resetZoom(pins, 'pin-1', screen), pins);
});

test('closing and losing an output', () => {
  let pins = addPin(addPin([], entry(1), screen), entry(2, { output: 'HDMI-A-1' }), screen);
  assert.deepEqual(removePin(pins, 'pin-1').map(pin => pin.id), ['pin-2']);
  assert.equal(removePin(pins, 'nope'), pins);
  const moved = rehome(pins, ['DP-1']);
  assert.deepEqual(moved.map(pin => pin.output), ['DP-1', 'DP-1']);
  assert.equal(rehome(pins, ['DP-1', 'HDMI-A-1']), pins);
  assert.equal(rehome(pins, []), pins);
});

test('placement without a known screen leaves the position alone', () => {
  const pin = { id: 'a', x: -9999, y: 9999, width: 10, height: 10, scale: 1 };
  assert.deepEqual(placePin(pin, null), pin);
  assert.deepEqual(placePin(pin, { width: 100, height: 100 }), Object.assign({}, pin, { x: 0, y: 90 }));
});
