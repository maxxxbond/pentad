import test from 'node:test';
import assert from 'node:assert/strict';
import { typeName, addressOf, fromUPower, fromBluetooth, merge, isLow, barDevices, step, warningMessage,
  displayName, kindIcon, notifyIcon, summary, RESET_ABOVE } from '../../quickshell/logic/device-batteries.mjs';

const pad = (overrides = {}) => Object.assign({ type: 12, typeName: 'Gaming Input', model: 'Wireless Controller',
  nativePath: 'ps-controller-battery-a0:ab:51:12:34:56', percentage: 0.64, state: 'discharging',
  isLaptopBattery: false, powerSupply: false }, overrides);

test('type names come from Quickshell or the D-Bus number', () => {
  assert.equal(typeName(12, 'Gaming Input'), 'gaminginput');
  assert.equal(typeName(17, ''), 'headset');
  assert.equal(typeName(99, ''), 'unknown');
  assert.equal(typeName(undefined, 'Line Power'), 'linepower');
});

test('addresses are found in every UPower spelling', () => {
  assert.equal(addressOf('/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF'), 'AA:BB:CC:DD:EE:FF');
  assert.equal(addressOf('ps-controller-battery-a0:ab:51:12:34:56'), 'A0:AB:51:12:34:56');
  assert.equal(addressOf('hidpp_battery_0'), '');
});

test('only accessories with a known charge are read', () => {
  assert.deepEqual(fromUPower(pad()), { id: 'A0:AB:51:12:34:56', address: 'A0:AB:51:12:34:56', kind: 'gamepad',
    label: 'Wireless Controller', percent: 64, charging: false, source: 'upower' });
  assert.equal(fromUPower(pad({ isLaptopBattery: true })), null);
  assert.equal(fromUPower(pad({ powerSupply: true })), null);
  assert.equal(fromUPower(pad({ type: 1, typeName: 'Line Power' })), null);
  assert.equal(fromUPower(pad({ type: 3, typeName: 'Ups' })), null);
  assert.equal(fromUPower(pad({ percentage: NaN })), null);
  assert.equal(fromUPower(pad({ state: 'charging' })).charging, true);
  assert.equal(fromUPower(pad({ nativePath: 'hidpp_battery_0', typeName: 'Mouse', type: 5 })).id, 'hidpp_battery_0');
});

test('Bluetooth readings need a connection and a charge', () => {
  assert.equal(fromBluetooth({ id: 'AA:BB:CC:DD:EE:FF', label: 'Buds', kind: 'earbuds', connected: false, battery: 50 }), null);
  assert.equal(fromBluetooth({ id: 'AA:BB:CC:DD:EE:FF', label: 'Buds', kind: 'earbuds', connected: true, battery: null }), null);
  assert.equal(fromBluetooth({ id: 'AA:BB:CC:DD:EE:FF', label: 'Buds', kind: 'earbuds', connected: true, battery: 50 }).percent, 50);
});

test('the same device from both sources is kept once, with the Bluetooth name', () => {
  const list = merge(
    [pad(), { type: 17, typeName: 'Headset', model: '', nativePath: '/org/bluez/hci0/dev_11_22_33_44_55_66',
      percentage: 0.4, state: 'discharging' }, { type: 5, typeName: 'Mouse', model: 'G305', nativePath: 'hidpp_battery_0',
      percentage: 0.9, state: 'discharging' }],
    [{ id: '11:22:33:44:55:66', label: 'Arctis Nova', kind: 'headset', connected: true, battery: 40 },
      { id: '77:88:99:AA:BB:CC', label: 'Buds', kind: 'earbuds', connected: true, battery: 80 }]);
  assert.deepEqual(list.map(item => [item.kind, item.label, item.source]), [
    ['gamepad', 'Wireless Controller', 'upower'],
    ['headset', 'Arctis Nova', 'upower'],
    ['earbuds', 'Buds', 'bluetooth'],
    ['mouse', 'G305', 'upower'],
  ]);
});

test('the bar shows gamepads and headsets, and nothing when switched off', () => {
  const list = merge([pad(), { type: 5, typeName: 'Mouse', model: 'G305', nativePath: 'x', percentage: 0.9 }], []);
  assert.deepEqual(barDevices(list, true).map(item => item.kind), ['gamepad']);
  assert.deepEqual(barDevices(list, false), []);
});

test('low means 20% or less and not charging', () => {
  assert.equal(isLow({ percent: 20, charging: false }), true);
  assert.equal(isLow({ percent: 21, charging: false }), false);
  assert.equal(isLow({ percent: 5, charging: true }), false);
});

test('each device warns once per level until it charges or climbs back', () => {
  const at = (percent, charging = false) => [{ id: 'pad', kind: 'gamepad', label: 'Pad', percent, charging }];
  let warned = {};
  const fired = [];
  for (const [percent, charging] of [[40], [20], [25], [20], [10], [15], [10], [5], [50, true], [20]]) {
    const next = step(at(percent, charging), warned);
    warned = next.warned;
    for (const warning of next.warnings) fired.push(`${warning.level.id}@${percent}`);
  }
  assert.deepEqual(fired, ['low@20', 'critical@10', 'low@20']);
  assert.ok(RESET_ABOVE > 20);
  // A device that drops off keeps its entry, so reconnecting does not warn again.
  assert.deepEqual(step([], { pad: 'low' }).warned, { pad: 'low' });
  // Two devices warn separately; starting low warns once at the deepest level.
  const two = step([{ id: 'a', percent: 8, charging: false }, { id: 'b', percent: 18, charging: false }], {});
  assert.deepEqual(two.warnings.map(item => `${item.reading.id}:${item.level.id}`), ['a:critical', 'b:low']);
});

test('names, icons and messages', () => {
  assert.equal(displayName({ kind: 'gamepad', label: '' }), 'Gamepad');
  assert.equal(displayName({ kind: 'toy', label: '' }), 'Accessory');
  assert.equal(kindIcon('gamepad'), 'sports-esports-symbolic.svg');
  assert.equal(kindIcon('nope'), 'bluetooth-symbolic.svg');
  assert.equal(notifyIcon('headset'), 'audio-headset');
  assert.equal(notifyIcon('nope'), 'battery-caution');
  const reading = { id: 'pad', kind: 'gamepad', label: 'DualSense', percent: 9, charging: false };
  assert.deepEqual(warningMessage({ reading, level: { id: 'critical' } }),
    { title: 'DualSense battery critically low', body: '9% left. Charge it soon.', urgency: 'critical' });
  assert.equal(warningMessage({ reading, level: { id: 'low' } }).title, 'DualSense battery low');
  assert.equal(summary(reading), 'DualSense 9%');
  assert.equal(summary(Object.assign({}, reading, { charging: true })), 'DualSense 9%, charging');
});
