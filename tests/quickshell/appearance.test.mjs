import test from 'node:test';
import assert from 'node:assert/strict';
import { appCommand, effectiveAppearance, nextSwitch, resolvedAt } from '../../quickshell/logic/appearance.mjs';
import { resolveTheme } from '../../quickshell/logic/theme.mjs';

const auto = { appearance: 'auto', lightFrom: '07:00', darkFrom: '19:00', accent: '#869677', fontFamily: 'Geist', reducedMotion: false };
const at = (hours, minutes = 0) => new Date(2026, 11, 1, hours, minutes, 0, 0);

test('fixed appearances stay as they are', () => {
  assert.equal(effectiveAppearance({ appearance: 'light' }, 0), 'light');
  assert.equal(effectiveAppearance({ appearance: 'dark' }, 720), 'dark');
  assert.equal(effectiveAppearance({}, 720), 'dark', 'an unknown value falls back to dark');
});

test('automatic is light by day and dark by night, also across midnight', () => {
  assert.equal(effectiveAppearance(auto, 6 * 60 + 59), 'dark');
  assert.equal(effectiveAppearance(auto, 7 * 60), 'light');
  assert.equal(effectiveAppearance(auto, 18 * 60 + 59), 'light');
  assert.equal(effectiveAppearance(auto, 19 * 60), 'dark');
  const night = Object.assign({}, auto, { lightFrom: '20:00', darkFrom: '06:00' });
  assert.equal(effectiveAppearance(night, 23 * 60), 'light');
  assert.equal(effectiveAppearance(night, 12 * 60), 'dark');
  assert.equal(effectiveAppearance(Object.assign({}, auto, { lightFrom: 'soon' }), 6 * 60), 'dark', 'a bad time uses the default');
});

test('the resolved document always passes resolveTheme', () => {
  const morning = resolvedAt(auto, at(9));
  assert.equal(morning.appearance, 'light');
  assert.equal(resolveTheme(morning).surface, '#F9FAF7');
  assert.equal(resolvedAt(auto, at(22)).appearance, 'dark');
  assert.equal(auto.appearance, 'auto', 'the saved document is not changed');
});

test('the next switch is the nearer edge', () => {
  assert.equal(nextSwitch(auto, at(18, 30)), 30 * 60000);
  assert.equal(nextSwitch(auto, at(23)), 8 * 3600000);
  assert.equal(nextSwitch({ appearance: 'dark' }, at(12)), null);
});

test('apps are told only when the user wants it', () => {
  assert.deepEqual(appCommand(auto, 'light', '/h/pentad_appearance.py'), ['python3', '-I', '/h/pentad_appearance.py', 'light']);
  assert.equal(appCommand(Object.assign({}, auto, { appThemes: false }), 'dark', '/h/x.py'), null);
});

test('a pale accent is darkened on the light theme and kept on the dark one', () => {
  const light = resolveTheme({ appearance: 'light', accent: '#C9D6BE', fontFamily: 'Geist', reducedMotion: false });
  const dark = resolveTheme({ appearance: 'dark', accent: '#C9D6BE', fontFamily: 'Geist', reducedMotion: false });
  assert.notEqual(light.accent, '#C9D6BE');
  assert.equal(dark.accent, '#C9D6BE');
  const strong = resolveTheme({ appearance: 'light', accent: '#2F5D3A', fontFamily: 'Geist', reducedMotion: false });
  assert.equal(strong.accent, '#2F5D3A', 'an accent that already reads stays exact');
});
