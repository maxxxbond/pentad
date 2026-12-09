import test from 'node:test';
import assert from 'node:assert/strict';
import { MAX_TILES, canPin, needsPolling, parseBarTiles, toggleBarTile } from '../../quickshell/logic/bar-tiles.mjs';
import { defaultQuickMenu } from '../../quickshell/logic/control-model.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

test('every pinnable tile is a control center tile, levels and capture are not pinnable', () => {
  const ids = defaultQuickMenu.items.map(item => item.definitionId);
  for (const key of ['night', 'dnd', 'vpn', 'energy']) assert.ok(canPin(key) && ids.includes(key));
  for (const key of ['brightness', 'audio-output', 'audio-input', 'screenshot', 'nope']) assert.equal(canPin(key), false);
});

test('a saved list keeps known keys once, in order, up to the limit', () => {
  assert.deepEqual(parseBarTiles(['night', 'night', 'bogus', 3, 'dnd']), ['night', 'dnd']);
  assert.deepEqual(parseBarTiles('night'), []);
  assert.equal(parseBarTiles(['network', 'bluetooth', 'vpn', 'airplane', 'inhibit', 'overnight', 'night']).length, MAX_TILES);
});

test('toggling pins at the end and unpins', () => {
  assert.deepEqual(toggleBarTile([], 'night'), ['night']);
  assert.deepEqual(toggleBarTile(['night', 'dnd'], 'night'), ['dnd']);
  assert.deepEqual(toggleBarTile(['night'], 'audio-output'), ['night']);
  const full = ['network', 'bluetooth', 'vpn', 'airplane', 'inhibit', 'overnight'];
  assert.deepEqual(toggleBarTile(full, 'night'), full);
});

test('only service-backed tiles keep the quick settings polling', () => {
  assert.equal(needsPolling(['dnd', 'inhibit']), false);
  assert.equal(needsPolling(['dnd', 'night']), true);
});

test('the layout file keeps and cleans the pinned tiles', () => {
  assert.deepEqual(defaults.layout.barTiles, []);
  const parsed = parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { barTiles: ['night', 'x', 'night'] })));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value.barTiles, ['night']);
});
