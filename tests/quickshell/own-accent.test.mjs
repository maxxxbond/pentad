import assert from 'node:assert/strict';
import test from 'node:test';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { commitCheck } from '../../quickshell/logic/settings-bindings.mjs';
import { keepOwnAccent, migrateAccentSource, rememberAccent } from '../../quickshell/logic/theme.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';

const item = key => pages.flatMap(page => page.sections.flatMap(section => section.items)).find(entry => entry.key === key);
const theme = extra => Object.assign({}, defaults.theme, { accent: '#5A7FD6' }, extra);
const docs = (themeExtra, wallpaperExtra) => ({ theme: theme(themeExtra), wallpaper: Object.assign({}, defaults.wallpaper, wallpaperExtra) });
const commit = (documents, key, value) => {
  const result = commitCheck(documents, item(key), value);
  assert.equal(result.ok, true, result.message);
  return result.document;
};

test('turning wallpaper colours on remembers the accent, turning them off brings it back', () => {
  const on = commit(docs(), 'themePalette', 'wallpaper');
  assert.equal(on.ownAccent, '#5A7FD6');
  // The wallpaper then picks its own accent; the remembered one stays.
  const picked = keepOwnAccent(on, Object.assign({}, on, { accent: '#C0703A' }), 'wallpaper', false);
  assert.equal(picked.ownAccent, '#5A7FD6');
  const off = commit({ theme: picked, wallpaper: defaults.wallpaper }, 'themePalette', 'own');
  assert.equal(off.accent, '#5A7FD6');
  assert.equal(off.ownAccent, '');
});

test('Settings undo of the palette goes through the same path', () => {
  const before = theme({ palette: 'wallpaper', accent: '#C0703A', ownAccent: '#5A7FD6' });
  const back = commit({ theme: before, wallpaper: defaults.wallpaper }, 'themePalette', 'own');
  assert.equal(back.accent, '#5A7FD6');
});

test('a wallpaper swatch keeps the first own accent across several picks', () => {
  let document = commit(docs(), 'wallpaperAccent', '#C0703A');
  assert.equal(document.ownAccent, '#5A7FD6');
  document = commit({ theme: document, wallpaper: defaults.wallpaper }, 'wallpaperAccent', '#3AA0C0');
  assert.equal(document.ownAccent, '#5A7FD6');
  // Tapping the remembered colour is the way back: nothing is left to remember.
  document = commit({ theme: document, wallpaper: defaults.wallpaper }, 'wallpaperAccent', '#5A7FD6');
  assert.equal(document.accent, '#5A7FD6');
  assert.equal(document.ownAccent, '');
});

test('the Accent color field is a new own accent', () => {
  const document = commit(docs({ ownAccent: '#5A7FD6', accent: '#C0703A' }), 'accent', '#AA4488');
  assert.equal(document.accent, '#AA4488');
  assert.equal(document.ownAccent, '');
});

test('the older Accent follows wallpaper switch becomes the wallpaper palette source once', () => {
  const moved = migrateAccentSource(theme({ accent: '#5A7FD6' }), Object.assign({}, defaults.wallpaper, { accentFromWallpaper: true }));
  assert.equal(moved.theme.palette, 'wallpaper');
  assert.equal(moved.theme.ownAccent, '#5A7FD6');
  assert.equal(moved.wallpaper.accentFromWallpaper, false);
  const already = migrateAccentSource(theme({ palette: 'wallpaper' }), Object.assign({}, defaults.wallpaper, { accentFromWallpaper: true }));
  assert.equal(already.theme, null);
  assert.equal(already.wallpaper.accentFromWallpaper, false);
  assert.equal(migrateAccentSource(theme(), defaults.wallpaper), null);
});

test('a colour picked in the colour field joins the saved colours; the Pentad sage and repeats do not', () => {
  let document = commit(docs(), 'accent', '#AA4488');
  assert.deepEqual(document.savedAccents, ['#AA4488']);
  document = commit({ theme: document, wallpaper: defaults.wallpaper }, 'accent', '#3A7BD5');
  assert.deepEqual(document.savedAccents, ['#3A7BD5', '#AA4488']);
  document = commit({ theme: document, wallpaper: defaults.wallpaper }, 'accent', '#aa4488');
  assert.deepEqual(document.savedAccents, ['#3A7BD5', '#AA4488']);
  document = commit({ theme: document, wallpaper: defaults.wallpaper }, 'accent', '#869677');
  assert.deepEqual(document.savedAccents, ['#3A7BD5', '#AA4488']);
  assert.equal(rememberAccent(Array.from({ length: 9 }, (_, i) => '#10101' + i), '#ABCDEF').length, 8);
  assert.equal(rememberAccent(['#111111'], 'blue')[0], '#111111');
  assert.equal(parseDocument('theme', JSON.stringify(Object.assign({}, defaults.theme, { savedAccents: ['blue'] }))).ok, false);
});

test("a theme saved with the older pentad source reads as the user's own colour", () => {
  const parsed = parseDocument('theme', JSON.stringify(Object.assign({}, defaults.theme, { palette: 'pentad' })));
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.palette, 'own');
});

test('unrelated theme edits keep the remembered accent', () => {
  const document = commit(docs({ ownAccent: '#5A7FD6', accent: '#C0703A' }), 'appearance', 'light');
  assert.equal(document.ownAccent, '#5A7FD6');
  assert.equal(document.accent, '#C0703A');
});

test('old theme documents without the field read as nothing remembered; a broken value is refused', () => {
  const old = Object.assign({}, defaults.theme);
  delete old.ownAccent;
  const parsed = parseDocument('theme', JSON.stringify(old));
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.ownAccent, '');
  assert.equal(parseDocument('theme', JSON.stringify(Object.assign({}, old, { ownAccent: 'blue' }))).ok, false);
});

test('the Colors section shows exactly one accent editor in every state', async () => {
  const { conditionHolds, readValue } = await import('../../quickshell/logic/settings-bindings.mjs');
  const page = pages.find(entry => entry.id === 'appearance');
  const all = page.sections.flatMap(section => section.items);
  const shown = documents => all.filter(entry => !entry.visibleWhen || conditionHolds(entry.visibleWhen, key => {
    const other = all.find(candidate => candidate.key === key);
    return other ? readValue(documents, other) : undefined;
  })).map(entry => entry.key);
  for (const palette of ['own', 'wallpaper']) {
    const keys = shown(docs({ palette }));
    const editors = keys.filter(key => key === 'accent' || key === 'wallpaperAccent');
    assert.deepEqual(editors, [palette === 'own' ? 'accent' : 'wallpaperAccent'], palette);
    // Recolouring the image is offered only with the user's own colour.
    assert.equal(keys.includes('wallpaperTint'), palette === 'own');
  }
  assert.equal(pages.some(entry => entry.id === 'wallpaper'), false);
});
