import assert from 'node:assert/strict';
import test from 'node:test';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { commitCheck } from '../../quickshell/logic/settings-bindings.mjs';
import { keepOwnAccent } from '../../quickshell/logic/theme.mjs';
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
  const off = commit({ theme: picked, wallpaper: defaults.wallpaper }, 'themePalette', 'pentad');
  assert.equal(off.accent, '#5A7FD6');
  assert.equal(off.ownAccent, '');
});

test('Settings undo of the palette goes through the same path', () => {
  const before = theme({ palette: 'wallpaper', accent: '#C0703A', ownAccent: '#5A7FD6' });
  const back = commit({ theme: before, wallpaper: defaults.wallpaper }, 'themePalette', 'pentad');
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

test('while the accent follows the wallpaper, leaving wallpaper colours keeps it', () => {
  const before = { theme: theme({ palette: 'wallpaper', accent: '#C0703A', ownAccent: '#5A7FD6' }),
    wallpaper: Object.assign({}, defaults.wallpaper, { accentFromWallpaper: true }) };
  const off = commit(before, 'themePalette', 'pentad');
  assert.equal(off.accent, '#C0703A');
  assert.equal(off.ownAccent, '#5A7FD6');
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
  for (const palette of ['pentad', 'wallpaper']) for (const follows of [false, true]) {
    const keys = shown(docs({ palette }, { accentFromWallpaper: follows }));
    const editors = keys.filter(key => key === 'accent' || key === 'wallpaperAccent');
    assert.deepEqual(editors, [palette === 'pentad' && !follows ? 'accent' : 'wallpaperAccent'], `${palette} ${follows}`);
    assert.equal(keys.includes('accentFromWallpaper'), palette === 'pentad');
  }
  assert.ok(!pages.find(entry => entry.id === 'wallpaper').sections.some(section => section.id === 'colors'));
});
