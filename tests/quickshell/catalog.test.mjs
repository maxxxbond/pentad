import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { defaults } from '../../quickshell/logic/config.mjs';
import { entryMetadata, entryState, filters, iconUrl, matching, maxBytes, parseIndex, themeLook, validEntry, widgetPermissions } from '../../quickshell/logic/catalog.mjs';

const entry = { id: 'example.clock', kind: 'widget', name: 'Clock', summary: 'A small clock', author: 'Example',
  url: 'https://example.org/clock', path: '', commit: 'a'.repeat(40), license: 'MIT', spotlight: false };
const index = entries => JSON.stringify({ schemaVersion: 1, entries });

test('index drops hostile and unknown entries independently and keeps the first valid id', () => {
  const bad = [null, [], { ...entry, kind: 'future' }, { ...entry, name: '<img src=x>' },
    { ...entry, summary: 'line\nbreak' }, { ...entry, author: '\u202eauthor' },
    { ...entry, id: '__proto__' }, { ...entry, path: '../escape' }, { ...entry, path: 'a/.git' },
    { ...entry, path: '/absolute' }, { ...entry, icon: 'https://example.org/x.svg' }, { ...entry, icon: 123 },
    { ...entry, minPentad: ['1.0.0'] }, { ...entry, script: 'run' }, { ...entry, kind: 'theme', spotlight: true }];
  const parsed = parseIndex(index([...bad, entry, { ...entry, name: 'Duplicate' }]));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.entries, [entry]);
  assert.equal(parsed.dropped, bad.length + 1);
});

test('index bounds bytes and entries and handles newer versions without throwing', () => {
  assert.equal(parseIndex(' '.repeat(maxBytes + 1)).ok, false);
  assert.equal(parseIndex('"' + 'é'.repeat(maxBytes / 2) + '"').reason, 'too-large');
  assert.equal(parseIndex(index(Array(1001).fill(entry))).ok, false);
  assert.equal(parseIndex(JSON.stringify({ schemaVersion: 2, entries: [entry] })).ok, false);
  assert.equal(parseIndex('{').ok, false);
  assert.equal(parseIndex('\ud800').ok, false);
  assert.equal(parseIndex(index([])).ok, true);
  assert.equal(parseIndex(index([{ ...entry, path: '../escape' }])).ok, false);
  assert.equal(parseIndex(index([{ ...entry, summary: 'x'.repeat(maxBytes) }])).ok, false);
});

test('only HTTPS repositories and full nonzero commits are installable', () => {
  for (const url of ['file:///tmp/repo', 'http://example.org/repo', 'https://user@example.org/repo',
    'https://example.org/repo?x=1', 'https://example.org/a/../repo', 'https://example.org/repo#main',
    'https://example.org/repo%0aevil']) assert.equal(validEntry({ ...entry, url }), false, url);
  for (const commit of ['main', 'a'.repeat(7), 'A'.repeat(40), '0'.repeat(40), '--upload-pack=bad'])
    assert.equal(validEntry({ ...entry, commit }), false, commit);
  assert.equal(validEntry(entry), true);
  assert.equal(validEntry({ ...entry, kind: 'translation', id: 'xx-YY' }), true);
  assert.equal(validEntry({ ...entry, commit: '0'.repeat(40) }, { allowPlaceholder: true }), true);
});

test('search, Spotlight filter and update state use human text and pinned commits', () => {
  const source = { ...entry, id: 'example.search', spotlight: true };
  assert.deepEqual(matching([entry, source], 'SMALL example', 'spotlight'), [source]);
  assert.deepEqual(matching([entry], 'absent', 'all'), []);
  assert.equal(filters.length, 6);
  assert.equal(entryState(entry, []), 'Get');
  assert.equal(entryState(entry, [{ ...entry }]), 'Installed');
  assert.equal(entryState(entry, [{ ...entry, commit: 'b'.repeat(40) }]), 'Update');
  assert.equal(iconUrl(entry, '/icons/'), '/icons/extension-symbolic.svg');
  assert.equal(iconUrl({ ...entry, icon: 'https://example.org/x' }, '/icons/'), '/icons/extension-symbolic.svg');
  assert.deepEqual(entryMetadata({ ...entry, local: false, document: {} }), entry);
});

test('theme imports allow only look, keep accessibility and ignore missing fonts', () => {
  const theme = { schemaVersion: 1, id: 'example.look', name: 'Look', theme: { appearance: 'light', accent: '#ABCDEF', fontFamily: 'Example Sans' } };
  const current = { ...defaults.theme, reducedMotion: true };
  const parsed = themeLook(theme, current, []);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.fontFamily, current.fontFamily);
  assert.equal(parsed.value.reducedMotion, true);
  assert.equal(parsed.value.ownAccent, '#ABCDEF');
  assert.equal(themeLook(theme, current, ['Example Sans']).value.fontFamily, 'Example Sans');
  for (const key of ['appThemes', 'reducedMotion', 'wallpaper', 'command', 'lightFrom', '__proto__']) {
    const look = JSON.parse(JSON.stringify(theme));
    Object.defineProperty(look.theme, key, { value: true, enumerable: true });
    assert.equal(themeLook(look).ok, false, key);
  }
  assert.equal(themeLook({ ...theme, theme: { accent: 'red' } }).ok, false);
  assert.equal(themeLook({ ...theme, theme: { fontFamily: {} } }).ok, false);
});

test('widget consent comes from a validated manifest, with credentials and programs', () => {
  const manifest = { id: entry.id, name: entry.name, version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['system'],
    capabilities: ['image.ocr'], credentials: { key: 'secret://example/key' }, requires: [{ command: 'example-program' }] };
  const permissions = widgetPermissions(manifest);
  assert.ok(permissions);
  assert.ok(permissions[0].source.includes('user rights'));
  assert.ok(permissions.some(item => item.name === 'image.ocr'));
  assert.ok(permissions.some(item => item.name === 'key'));
  assert.ok(permissions.some(item => item.name === 'example-program'));
  assert.equal(widgetPermissions({ id: entry.id }), null);
});

test('example themes pass the actual look validator', () => {
  for (const name of ['dusk', 'daylight']) {
    const theme = JSON.parse(readFileSync(new URL(`../../packages/theme/v1/examples/${name}/pentad-theme.json`, import.meta.url), 'utf8'));
    assert.equal(themeLook(theme).ok, true, name);
  }
});

test('shipped catalog has reviewed nonzero commits and no dropped entries', () => {
  const raw = readFileSync(new URL('../../packages/catalog/v1/index.json', import.meta.url), 'utf8');
  const parsed = parseIndex(raw);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.dropped, 0, 'Replace all three zero seed hashes with reviewed full commits before shipping');
  assert.ok(parsed.entries.length >= 3);
});
