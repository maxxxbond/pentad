import test from 'node:test';
import assert from 'node:assert/strict';
import { BORDER_SIZE, DEFAULT_STYLE, STYLES, borderColor, borderCommands, normalizeStyle } from '../../quickshell/logic/window-borders.mjs';
import { resolveTheme } from '../../quickshell/logic/theme.mjs';

test("window borders are the user's own unless Pentad's are chosen", () => {
  assert.deepEqual(STYLES, ['own', 'pentad']);
  assert.equal(DEFAULT_STYLE, 'pentad');
  assert.equal(normalizeStyle('pentad'), 'pentad');
  for (const bad of [undefined, '', 'Pentad', 1, null]) assert.equal(normalizeStyle(bad), 'pentad');
});

test('a colour becomes one Hyprland reads, with the opacity moved to the end', () => {
  assert.equal(borderColor('#0EA5E9'), 'rgba(0ea5e9ff)');
  assert.equal(borderColor('#800ea5e9'), 'rgba(0ea5e980)');
  assert.equal(borderColor('#0ea5e9', 0.4), 'rgba(0ea5e966)');
  for (const bad of ['', undefined, 'red', '#fff', '#0ea5e9") os.exit("']) assert.equal(borderColor(bad), '');
});

test('the borders are one Lua call or three keywords', () => {
  assert.deepEqual(borderCommands('#445566', true), [['hyprctl', 'eval',
    `hl.config({ general = { border_size = ${BORDER_SIZE}, col = { active_border = "rgba(445566ff)", inactive_border = "rgba(44556666)" } } })`]]);
  assert.deepEqual(borderCommands('#445566', false), [
    ['hyprctl', 'keyword', 'general:border_size', String(BORDER_SIZE)],
    ['hyprctl', 'keyword', 'general:col.active_border', 'rgba(445566ff)'],
    ['hyprctl', 'keyword', 'general:col.inactive_border', 'rgba(44556666)'],
  ]);
  assert.deepEqual(borderCommands('', true), []);
});

test('both themes have a colour the borders can use', () => {
  for (const appearance of ['dark', 'light']) {
    const tokens = resolveTheme({ appearance, accent: '#869677', fontFamily: 'Geist', reducedMotion: false });
    assert.equal(borderCommands(tokens.outline, true).length, 1, `${appearance}: ${tokens.outline}`);
  }
});
