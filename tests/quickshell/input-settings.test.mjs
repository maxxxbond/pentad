import test from 'node:test';
import assert from 'node:assert/strict';
import {
  commands, devicesFrom, layoutCatalog, layoutValues, layoutsFrom, parseOption, switchOf, validOverrides, valueOf,
  variantsOf, withOverride, withSwitch,
} from '../../quickshell/logic/input-settings.mjs';

test('options are read from hyprctl getoption in their own kind', () => {
  assert.equal(parseOption('repeat_delay', '{"option":"input:repeat_delay","int":450,"set":true}'), 450);
  assert.equal(parseOption('sensitivity', '{"option":"input:sensitivity","float":-0.25,"set":true}'), -0.25);
  assert.equal(parseOption('touchpad:tap-to-click', '{"int":1}'), true);
  assert.equal(parseOption('kb_layout', '{"str":"us,ua"}'), 'us,ua');
  assert.equal(parseOption('kb_variant', '{"str":"[[EMPTY]]"}'), '');
  assert.equal(parseOption('accel_profile', '{"str":"custom 1 2"}'), '', 'an unknown profile shows as the default');
  assert.equal(parseOption('repeat_delay', 'no such option'), undefined);
});

test('an override wins over the live value, which wins over the default', () => {
  assert.equal(valueOf('repeat_rate', { repeat_rate: 40 }, { repeat_rate: 30 }), 40);
  assert.equal(valueOf('repeat_rate', {}, { repeat_rate: 30 }), 30);
  assert.equal(valueOf('repeat_rate', {}, {}), 25);
  assert.deepEqual(withOverride({ repeat_rate: 40 }, 'repeat_rate', undefined), {});
});

test('overrides are validated by kind and range', () => {
  assert.equal(validOverrides({ repeat_rate: 40, 'touchpad:natural_scroll': true, kb_layout: 'us,ua', accel_profile: 'flat' }), true);
  assert.equal(validOverrides({ repeat_rate: 400 }), false);
  assert.equal(validOverrides({ repeat_rate: 40.5 }), false);
  assert.equal(validOverrides({ kb_layout: 'us; exec rm' }), false);
  assert.equal(validOverrides({ follow_mouse: 1 }), false, 'only the options the page edits');
  assert.equal(validOverrides([]), false);
});

test('commands speak hyprlang or Lua, touchpad options nested', () => {
  const overrides = { repeat_rate: 40, 'touchpad:tap-to-click': false, kb_layout: 'us,ua' };
  assert.deepEqual(commands(overrides, false), [
    ['hyprctl', 'keyword', 'input:repeat_rate', '40'],
    ['hyprctl', 'keyword', 'input:touchpad:tap-to-click', 'false'],
    ['hyprctl', 'keyword', 'input:kb_layout', 'us,ua'],
  ]);
  assert.deepEqual(commands(overrides, true), [['hyprctl', 'eval',
    'hl.config({ input = { ["repeat_rate"] = 40, ["kb_layout"] = "us,ua", touchpad = { ["tap-to-click"] = false } } })']]);
  assert.deepEqual(commands({}, true), []);
});

test('layouts round-trip through kb_layout and kb_variant, four at most', () => {
  const list = layoutsFrom('us,ua', ',winkeys');
  assert.deepEqual(list, [{ code: 'us', variant: '' }, { code: 'ua', variant: 'winkeys' }]);
  assert.deepEqual(layoutValues(list), { kb_layout: 'us,ua', kb_variant: ',winkeys' });
  assert.deepEqual(layoutValues([{ code: 'us', variant: '' }]), { kb_layout: 'us', kb_variant: '' });
  const many = ['us', 'ua', 'de', 'fr', 'pl'].map(code => ({ code, variant: '' }));
  assert.equal(layoutValues(many).kb_layout, 'us,ua,de,fr');
});

test('the layout catalog and variants come from the XKB names', () => {
  const names = { us: 'English (US)', ua: 'Ukrainian', 'ua(winkeys)': 'Ukrainian (Windows)', 'ua(phonetic)': 'Ukrainian (phonetic)' };
  assert.deepEqual(layoutCatalog(names).map(item => item.code), ['us', 'ua']);
  assert.deepEqual(variantsOf('ua', names).map(item => item.variant), ['phonetic', 'winkeys']);
  assert.deepEqual(variantsOf('us', names), []);
});

test('the switch shortcut replaces only the grp option', () => {
  assert.equal(switchOf('caps:escape,grp:alt_shift_toggle'), 'grp:alt_shift_toggle');
  assert.equal(withSwitch('caps:escape,grp:alt_shift_toggle', 'grp:caps_toggle'), 'caps:escape,grp:caps_toggle');
  assert.equal(withSwitch('caps:escape,grp:alt_shift_toggle', ''), 'caps:escape');
  assert.equal(switchOf(''), '');
});

test('devices tell whether a touchpad is there', () => {
  assert.deepEqual(devicesFrom('{"keyboards":[{"name":"at"}],"mice":[{"name":"SYNA2BA6:00 06CB:CE78 Touchpad"},{"name":"logitech-g305"}]}'),
    { keyboard: true, mouse: true, touchpad: true });
  assert.deepEqual(devicesFrom('{"keyboards":[],"mice":[{"name":"logitech-g305"}]}'), { keyboard: false, mouse: true, touchpad: false });
  assert.deepEqual(devicesFrom('nope'), { keyboard: false, mouse: false, touchpad: false });
});
