import test from 'node:test';
import assert from 'node:assert/strict';
import {
  command, commands, fromProfile, identity, layoutSize, movedToSide, normalized, outputsFrom, parseMode, placed, problem,
  profileKey, refreshRates, resolutions, sameLayout, scales, suggestedScale, validProfiles, withChange, withProfile,
} from '../../quickshell/logic/display-layout.mjs';

const laptop = {
  id: 0, name: 'eDP-1', description: 'BOE 0x0BCA', make: 'BOE', model: '0x0BCA', serial: '',
  width: 2880, height: 1800, refreshRate: 120.0, x: 0, y: 0, scale: 1.5, transform: 0, disabled: false, vrr: false,
  availableModes: ['2880x1800@120.00Hz', '2880x1800@60.00Hz', '1920x1200@60.00Hz'],
};
const desk = {
  id: 1, name: 'DP-1', description: 'Dell Inc. DELL U2723QE ABC123', make: 'Dell Inc.', model: 'DELL U2723QE', serial: 'ABC123',
  width: 3840, height: 2160, refreshRate: 59.997, x: 1920, y: 0, scale: 2, transform: 0, disabled: false, vrr: false,
  availableModes: ['3840x2160@60.00Hz', '3840x2160@30.00Hz', '2560x1440@59.95Hz', '1920x1080@60.00Hz', 'bogus'],
};

test('modes parse from hyprctl text and odd entries are skipped', () => {
  assert.deepEqual(parseMode('2560x1440@164.96Hz'), { width: 2560, height: 1440, refresh: 164.96 });
  assert.deepEqual(parseMode('1920x1080'), { width: 1920, height: 1080, refresh: 60 });
  assert.equal(parseMode('preferred'), null);
});

test('outputs keep the hardware identity, modes largest first, and the live mode even when unlisted', () => {
  const [first, second] = outputsFrom([desk, laptop]);
  assert.equal(first.name, 'eDP-1', 'sorted left to right');
  assert.equal(second.id, 'Dell Inc. DELL U2723QE ABC123');
  assert.equal(second.label, 'Dell Inc. DELL U2723QE');
  assert.deepEqual(resolutions(second).map(item => item.width), [3840, 2560, 1920]);
  assert.deepEqual(refreshRates(second, 3840, 2160), [60, 30]);
  assert.equal(identity({ name: 'HDMI-A-1', make: 'Unknown', model: '', description: '' }), 'HDMI-A-1');
  assert.deepEqual(outputsFrom(null), []);
});

test('scales are the ones that keep whole layout pixels', () => {
  assert.deepEqual(scales(1920, 1080), [1, 1.25, 4 / 3, 1.5, 1.6, 5 / 3, 2, 2.5, 3]);
  assert.ok(!scales(1366, 768).includes(1.25), '1366 / 1.25 is not a whole number');
  assert.ok(scales(2880, 1800).includes(1.5) && scales(2880, 1800).includes(1.6));
  assert.equal(suggestedScale(3840, 2160), 2);
  assert.equal(suggestedScale(1920, 1080), 1);
});

test('rotation swaps the sides and scale shrinks them', () => {
  const [screen] = outputsFrom([laptop]);
  assert.deepEqual(layoutSize(screen), { width: 1920, height: 1200 });
  assert.deepEqual(layoutSize(Object.assign({}, screen, { transform: 1 })), { width: 1200, height: 1920 });
});

test('a dragged display snaps against a neighbour and never overlaps it', () => {
  const outputs = outputsFrom([laptop, desk]);
  const left = placed(outputs, 'DP-1', -1900, 30);
  const dell = left.find(output => output.name === 'DP-1');
  const panel = left.find(output => output.name === 'eDP-1');
  assert.equal(dell.x, 0, 'the layout starts at the origin again');
  assert.equal(panel.x, 1920, 'the laptop now sits to the right');
  assert.equal(dell.y, 0, 'top edges snap');
  assert.equal(problem(left), '');
  const above = placed(outputs, 'DP-1', 100, -2100);
  assert.equal(above.find(output => output.name === 'eDP-1').y, 1080);
});

test('the keyboard moves a display to one side of all the others', () => {
  const outputs = outputsFrom([laptop, desk]);
  const at = (layout, name) => { const found = layout.find(output => output.name === name); return [found.x, found.y]; };
  // The laptop is 1920x1200 at the origin and the Dell 1920x1080 to its right.
  const left = movedToSide(outputs, 'DP-1', 'left');
  assert.deepEqual(at(left, 'DP-1'), [0, 0]);
  assert.deepEqual(at(left, 'eDP-1'), [1920, 0]);
  const up = movedToSide(left, 'DP-1', 'up');
  assert.deepEqual(at(up, 'DP-1')[1], 0);
  assert.equal(at(up, 'eDP-1')[1], 1080, 'the laptop is now below');
  const down = movedToSide(up, 'DP-1', 'down');
  assert.equal(at(down, 'eDP-1')[1], 0);
  assert.equal(at(down, 'DP-1')[1], 1200);
  for (const layout of [left, up, down]) assert.equal(problem(layout), '');
  // Already on that side, alone, switched off, or an unknown side: nothing moves.
  assert.deepEqual(movedToSide(outputs, 'DP-1', 'right'), outputs);
  assert.deepEqual(movedToSide(outputsFrom([laptop]), 'eDP-1', 'left'), outputsFrom([laptop]));
  assert.equal(movedToSide(outputs, 'DP-1', 'sideways'), outputs);
  assert.equal(movedToSide(outputs, 'HDMI-A-9', 'left'), outputs);
  const off = outputs.map(output => output.name === 'DP-1' ? Object.assign({}, output, { enabled: false }) : output);
  assert.equal(movedToSide(off, 'DP-1', 'left'), off);
});

test('with three displays in a row the keyboard puts one past both others', () => {
  const third = Object.assign({}, desk, { id: 2, name: 'HDMI-A-1', serial: 'XYZ789', description: 'Dell Inc. DELL U2723QE XYZ789', x: 3840 });
  const moved = movedToSide(outputsFrom([laptop, desk, third]), 'HDMI-A-1', 'left');
  const xs = Object.fromEntries(moved.map(output => [output.name, output.x]));
  assert.deepEqual(xs, { 'HDMI-A-1': 0, 'eDP-1': 1920, 'DP-1': 3840 });
  assert.equal(problem(moved), '');
});

test('a larger mode pushes the display on its right along', () => {
  const outputs = outputsFrom([laptop, desk]);
  const next = withChange(outputs, 'eDP-1', { scale: 1 });
  assert.equal(next.find(output => output.name === 'DP-1').x, 2880);
  assert.equal(problem(next), '');
  const odd = withChange(outputs, 'DP-1', { width: 2560, height: 1440, refresh: 59.95, scale: 2 });
  assert.equal(odd.find(output => output.name === 'DP-1').scale, 2);
});

test('switching every display off or overlapping two is refused', () => {
  const outputs = outputsFrom([laptop, desk]);
  assert.equal(problem(outputs.map(output => Object.assign({}, output, { enabled: false }))), 'no-display');
  assert.equal(problem(outputs.map(output => Object.assign({}, output, { x: 0 }))), 'overlap');
  assert.equal(problem(withChange(outputs, 'eDP-1', { enabled: false })), '');
});

test('commands speak Lua or hyprlang and enable before they disable', () => {
  const [screen] = outputsFrom([laptop]);
  assert.deepEqual(command(screen, false), ['hyprctl', 'keyword', 'monitor', 'eDP-1,2880x1800@120.00,0x0,1.5,transform,0,vrr,0']);
  assert.deepEqual(command(screen, true), ['hyprctl', 'eval',
    'hl.monitor({ output = "eDP-1", mode = "2880x1800@120.00", position = "0x0", scale = 1.5, transform = 0, vrr = 0 })']);
  assert.deepEqual(command(Object.assign({}, screen, { enabled: false }), true), ['hyprctl', 'eval', 'hl.monitor({ output = "eDP-1", disabled = true })']);
  const both = outputsFrom([laptop, desk]);
  const ordered = commands(withChange(both, 'eDP-1', { enabled: false }), false);
  assert.match(ordered[0][3], /^DP-1,/);
  assert.equal(ordered[1][3], 'eDP-1,disable');
  assert.deepEqual(command(Object.assign({}, screen, { name: 'X"1' }), true).slice(2)[0].slice(0, 26), 'hl.monitor({ output = "X\\"');
});

test('a kept layout comes back for the same displays and only for them', () => {
  const outputs = outputsFrom([laptop, desk]);
  const changed = placed(outputs, 'DP-1', -1900, 0);
  const profiles = withProfile({}, changed, '2026-12-01T10:00:00Z');
  assert.equal(validProfiles(profiles), true);
  assert.equal(profileKey(outputs), 'BOE 0x0BCA + Dell Inc. DELL U2723QE ABC123');
  const restored = fromProfile(profiles, outputs);
  assert.ok(sameLayout(restored, changed));
  assert.equal(fromProfile(profiles, outputsFrom([laptop])), null, 'the laptop alone has no profile yet');
});

test('a saved mode the display lost keeps the current mode', () => {
  const outputs = outputsFrom([laptop, desk]);
  const profiles = withProfile({}, withChange(outputs, 'DP-1', { width: 1920, height: 1080, refresh: 60, scale: 1 }), 'a');
  const reduced = outputsFrom([laptop, Object.assign({}, desk, { availableModes: ['3840x2160@60.00Hz'] })]);
  const restored = fromProfile(profiles, reduced);
  assert.equal(restored.find(output => output.name === 'DP-1').width, 3840);
});

test('profiles are validated and bounded', () => {
  assert.equal(validProfiles({}), true);
  assert.equal(validProfiles({ a: { outputs: { x: { enabled: true, width: 1920, height: 1080, refresh: 60, x: 0, y: 0, scale: 1, transform: 5, vrr: 0 } } } }), false);
  assert.equal(validProfiles([]), false);
  let profiles = {};
  const [screen] = outputsFrom([laptop]);
  for (let i = 0; i < 40; i++)
    profiles = withProfile(profiles, [Object.assign({}, screen, { id: 'panel ' + i })], String(i).padStart(2, '0'));
  assert.equal(Object.keys(profiles).length, 32);
  assert.ok(!('panel 0' in profiles) && 'panel 39' in profiles);
});

test('normalizing ignores switched off displays', () => {
  const outputs = outputsFrom([laptop, desk]).map(output => output.name === 'eDP-1'
    ? Object.assign({}, output, { enabled: false, x: -5000 }) : output);
  assert.equal(normalized(outputs).find(output => output.name === 'DP-1').x, 0);
});
