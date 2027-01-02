import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

const components = new URL('../../quickshell/components/', import.meta.url);
const registry = JSON.parse(readFileSync(new URL('../../docs/development/component-inventory.json', import.meta.url), 'utf8'));
const files = readdirSync(components).filter(file => file.endsWith('.qml')).map(file => file.slice(0, -4)).sort();
const moduleExports = readFileSync(new URL('qmldir', components), 'utf8');
const entries = new Map(registry.components.map(entry => [entry.name, entry]));
const source = name => readFileSync(new URL(name + '.qml', components), 'utf8');
const withoutComments = text => text.replace(/^\s*\/\/.*$/gm, '').trim();
const aliases = { PentadSwitch: 'PentadToggle', PentadSelectionChip: 'PentadChip' };

test('all shared QML files have one deliberate layer classification', () => {
  assert.equal(registry.schemaVersion, 1);
  assert.equal(entries.size, registry.components.length);
  assert.deepEqual([...entries.keys()].sort(), files);
  for (const [name, entry] of entries) {
    assert.match(name, /^[A-Z][A-Za-z0-9]+$/);
    assert.ok(['internal-primitive', 'semantic-control', 'composition'].includes(entry.layer), name);
    assert.ok(['existing', 'legacy-compatible', 'canonical-alias'].includes(entry.status), name);
  }
});

test('canonical semantic aliases are additive, have no behavior overrides, and reference legacy implementations', () => {
  for (const [name, implementation] of Object.entries(aliases)) {
    assert.deepEqual(entries.get(name), { name, layer: 'semantic-control', status: 'canonical-alias', implementation });
    assert.deepEqual(entries.get(implementation), { name: implementation, layer: 'semantic-control', status: 'legacy-compatible', canonical: name });
    assert.equal(withoutComments(source(name)).replace(/\s+/g, ' '), `import QtQuick ${implementation} {}`);
    for (const exported of [name, implementation]) assert.ok(moduleExports.split('\n').includes(`${exported} 1.0 ${exported}.qml`), exported);
  }
  assert.match(source('PentadToggle'), /^Switch\s*\{/m);
  assert.match(source('PentadChip'), /^AbstractButton\s*\{/m);
  assert.match(source('PentadChip'), /checkable:\s*false/);
});

test('button still has the four semantic variants; tabs and selection are not aliases', () => {
  const button = source('PentadButton');
  assert.match(button, /property string variant: "secondary"/);
  for (const variant of ['primary', 'quiet', 'danger']) assert.ok(button.includes(`variant === "${variant}"`));
  for (const name of ['PentadSmoothTabs', 'PentadSegmented', 'PentadHint', 'PentadToolTip', 'PentadSpringDropdown', 'PentadComboBox']) {
    assert.equal(entries.get(name).status, 'existing');
    assert.ok(source(name).length > 500, name);
  }
});

test('pilot internal sites intentionally use the canonical names', () => {
  const cases = [
    ['features/settings/SettingsToggleChips.qml', /delegate: PentadSelectionChip\s*\{/, /delegate: PentadChip\s*\{/],
    ['features/settings/SettingsChipSet.qml', /component ChoiceChip: PentadSelectionChip\s*\{/, /component ChoiceChip: PentadChip\s*\{/],
  ];
  for (const [file, canonical, legacy] of cases) {
    const text = readFileSync(new URL('../../quickshell/' + file, import.meta.url), 'utf8');
    assert.match(text, canonical);
    assert.doesNotMatch(text, legacy);
  }
  // Calendar maintains exact owner-pinned shared view bytes; retain its compatible legacy
  // switch until the Calendar owner migrates. calendar-owner.test.mjs verifies both hashes.
  const ownerCalendar = readFileSync(new URL('../../quickshell/features/calendar/CalendarEditor.qml', import.meta.url), 'utf8');
  assert.match(ownerCalendar, /PentadToggle\s*\{\s*id: allDay/);
  assert.doesNotMatch(ownerCalendar, /PentadSwitch\s*\{\s*id: allDay/);
});

test('both legacy and canonical types are exercised by the native fixture', () => {
  const fixture = readFileSync(new URL('../../quickshell/tests/component-naming.qml', import.meta.url), 'utf8');
  for (const type of Object.entries(aliases).flat()) assert.match(fixture, new RegExp(`\\b${type}\\s*\\{`));
  assert.match(fixture, /PENTAD_TEST/);
  assert.match(readFileSync(new URL('../../scripts/test-quickshell.mjs', import.meta.url), 'utf8'), /'component-naming'/);
});
