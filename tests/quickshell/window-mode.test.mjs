import test from 'node:test';
import assert from 'node:assert/strict';
import { DEFAULT_MODE, MODES, RULE_NAME, floatCommand, normalizeMode, ruleCommand, tiledWindows, windowsToTile } from '../../quickshell/logic/window-mode.mjs';

test('window mode is tile or float, tile by default', () => {
  assert.deepEqual(MODES, ['tile', 'float']);
  assert.equal(DEFAULT_MODE, 'tile');
  assert.equal(normalizeMode('float'), 'float');
  for (const bad of [undefined, '', 'Float', 'stack', 1, null]) assert.equal(normalizeMode(bad), 'tile');
});

test('the floating rule is one named Lua rule or one keyword', () => {
  assert.deepEqual(ruleCommand(true), ['hyprctl', 'eval', `hl.window_rule({ name = "${RULE_NAME}", match = { class = ".*" }, float = true })`]);
  assert.deepEqual(ruleCommand(false), ['hyprctl', 'keyword', 'windowrule', 'match:class .*, float on']);
});

test('a window floats or tiles by its exact address, and nothing else gets through', () => {
  assert.deepEqual(floatCommand('0x55aa01', true, true),
    ['hyprctl', 'dispatch', 'hl.dsp.window.float({ window = "address:0x55aa01", action = "on" })']);
  assert.deepEqual(floatCommand('0x55aa01', false, true),
    ['hyprctl', 'dispatch', 'hl.dsp.window.float({ window = "address:0x55aa01", action = "off" })']);
  assert.deepEqual(floatCommand('0x55aa01', true, false), ['hyprctl', 'dispatch', 'setfloating', 'address:0x55aa01']);
  assert.deepEqual(floatCommand('0x55aa01', false, false), ['hyprctl', 'dispatch', 'settiled', 'address:0x55aa01']);
  for (const bad of ['', 'activewindow', '0x1" }) os.execute("x', '55aa01', undefined])
    assert.deepEqual(floatCommand(bad, true, true), []);
});

const client = (address, changes = {}) => ({ address, mapped: true, hidden: false, floating: false, fullscreen: 0,
  workspace: { id: 1, name: '1' }, ...changes });

test('switching to floating lifts only ordinary tiled windows', () => {
  const list = [
    client('0xa1'),
    client('0xa2', { floating: true }),
    client('0xa3', { fullscreen: 2 }),
    client('0xa4', { workspace: { id: -98, name: 'special:scratch' } }),
    client('0xa5', { hidden: true }),
    client('0xa6', { mapped: false }),
    client('not-an-address'),
    client('0xa7', { workspace: { id: 9001, name: '9001' } }),
  ];
  assert.deepEqual(tiledWindows(JSON.stringify(list)), ['0xa1', '0xa7']);
  assert.deepEqual(tiledWindows('not json'), []);
  assert.deepEqual(tiledWindows('{"clients":[]}'), []);
});

test('switching back tiles the lifted windows that still float', () => {
  const now = JSON.stringify([client('0xa1', { floating: true }), client('0xa2'), client('0xa4', { floating: true, fullscreen: 1 })]);
  assert.deepEqual(windowsToTile(['0xa1', '0xa2', '0xa3', '0xa4'], now), ['0xa1']);
  assert.deepEqual(windowsToTile(null, now), []);
  assert.deepEqual(windowsToTile(['0xa1'], 'garbage'), []);
});
