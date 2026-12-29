import test from 'node:test';
import assert from 'node:assert/strict';
import { DEFAULT_MODE, MODES, RULE_NAME, SETTINGS_RULE_NAME, SETTINGS_WINDOW_MODES, DEFAULT_SETTINGS_WINDOW, normalizeSettingsWindow, floatCommand, normalizeMode, ruleCommand, settingsGeometry, settingsPlacement, settingsRuleCommand, tiledWindows, windowsToTile } from '../../quickshell/logic/window-mode.mjs';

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

test('settings open at a standard size, centred in logical output coordinates', () => {
  const screen = { x: -2560, y: 120, width: 2560, height: 1440 };
  assert.deepEqual(settingsGeometry(screen), { x: -2100, y: 360, width: 1640, height: 960 });
  assert.deepEqual(settingsGeometry({ x: 0, y: 0, width: 1440, height: 900 }), { x: 120, y: 50, width: 1200, height: 800 });
  assert.deepEqual(settingsGeometry({ x: 0, y: 0, width: 420, height: 360 }),
    { x: 0, y: 0, width: 420, height: 360 });
  assert.equal(settingsGeometry(null), null);
  assert.deepEqual(settingsPlacement('0x123', null, false), []);
  assert.deepEqual(settingsPlacement('active', screen, true), []);
  assert.deepEqual(settingsPlacement('0x123', screen, false), [
    'setfloating address:0x123', 'resizewindowpixel exact 1640 960,address:0x123',
    'movewindowpixel exact -2100 360,address:0x123',
  ]);
  const lua = settingsPlacement('0x123', screen, true);
  assert.equal(lua.length, 3);
  assert.ok(lua.every(step => step.includes('window = "address:0x123"')));
  assert.match(lua[1], /resize.*x = 1640, y = 960, relative = false/);
  assert.match(lua[2], /window.center/);
});

test('settings float from their first frame through one exact rule', () => {
  assert.deepEqual(settingsRuleCommand('org.quickshell', 'Pentad Settings', false),
    ['hyprctl', 'keyword', 'windowrule', 'match:class ^(org.quickshell)$, match:title ^(Pentad Settings)$, float on']);
  const lua = settingsRuleCommand('org.quickshell', 'Налаштування Pentad', true);
  assert.equal(lua[0], 'hyprctl');
  assert.equal(lua[1], 'eval');
  assert.ok(lua[2].includes('name = "' + SETTINGS_RULE_NAME + '"'));
  assert.ok(lua[2].includes('title = "^(Налаштування Pentad)$"'));
  assert.ok(lua[2].endsWith('float = true })'));
  // Separators, comments, quotes and regex characters in a translated title cannot break the rule.
  const odd = settingsRuleCommand('pentad', 'A, "b" # (c)\n=d', false)[3];
  assert.equal(odd, 'match:class ^(pentad)$, match:title ^(A. .b. . .c...d)$, float on');
  assert.equal(odd.split(',').length, 3);
  assert.deepEqual(settingsRuleCommand('', 'Pentad Settings', false), []);
  assert.deepEqual(settingsRuleCommand('pentad', '', true), []);
  assert.deepEqual(settingsRuleCommand('pentad', 'x'.repeat(201), false), []);
});

test('the Settings window floats unless the user picks tiled', () => {
  assert.deepEqual(SETTINGS_WINDOW_MODES, ['float', 'tile']);
  assert.equal(DEFAULT_SETTINGS_WINDOW, 'float');
  assert.equal(normalizeSettingsWindow('tile'), 'tile');
  for (const bad of [undefined, '', 'Tile', 'auto', 1, null]) assert.equal(normalizeSettingsWindow(bad), 'float');
});
