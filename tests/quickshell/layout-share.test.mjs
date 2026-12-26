import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { applyLayout, exportLayout, missingWidgets, parseLayout } from '../../quickshell/logic/layout-share.mjs';
import { applyOperations } from '../../quickshell/logic/layout-ops.mjs';
import { sectionEntries } from '../../quickshell/logic/layout-edit.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { openZoneIds, zoneIds } from '../../quickshell/logic/pentads.mjs';

const widgetsDir = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = {};
for (const name of readdirSync(widgetsDir)) {
  const manifest = JSON.parse(readFileSync(new URL(`${name}/manifest.json`, widgetsDir), 'utf8'));
  catalog[manifest.id] = { manifest };
}
const external = { id: 'someone.rates', name: 'Rates', version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['system'], pentads: ['right'],
  defaults: { currency: 'EUR', apiKey: '' }, settingsFields: [{ key: 'currency', kind: 'text', label: 'Currency' }, { key: 'apiKey', kind: 'text', label: 'API key' }] };
const withExternal = Object.assign({}, catalog, { 'someone.rates': { manifest: external } });
const fresh = () => ({ widgets: JSON.parse(JSON.stringify(defaults.layout.widgets)) });
const names = (widgets, zone) => sectionEntries(widgets, catalog, zone).map(entry => entry.moduleId);
const valid = widgets => parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { widgets })));

test('an export names each section, sizes and frames that were chosen, and no settings unless asked', () => {
  const tuned = applyOperations(fresh().widgets, catalog, [
    { op: 'frame', widget: 'clock-main', margin: 4, background: 'subtle' },
    { op: 'add', module: 'pentad.weather', zone: 'right' },
    { op: 'set', widget: 'weather-main', key: 'city', value: 'Lviv' },
  ]).widgets;
  const file = exportLayout({ widgets: tuned }, catalog, [], { name: '  Desk  ' });
  assert.equal(file.format, 'pentad-layout');
  assert.equal(file.name, 'Desk');
  assert.deepEqual(Object.keys(file.zones), openZoneIds);
  assert.deepEqual(file.zones.right.find(item => item.moduleId === 'pentad.clock'), { moduleId: 'pentad.clock', frame: { margin: 4, background: 'subtle' } });
  assert.equal(file.zones.right.find(item => item.moduleId === 'pentad.weather').settings, undefined, 'the city stays home by default');
  const shared = exportLayout({ widgets: tuned }, catalog, [], { withSettings: true });
  assert.equal(shared.zones.right.find(item => item.moduleId === 'pentad.weather').settings.city, 'Lviv');
  assert.equal(parseLayout(file).ok, true);
});

test('an export keeps credentials home and names where external widgets come from', () => {
  const widgets = applyOperations(fresh().widgets, withExternal, [{ op: 'add', module: 'someone.rates', zone: 'right' }]).widgets
    .map(item => (item.moduleId === 'someone.rates' ? Object.assign({}, item, { settings: Object.assign({}, item.settings, { currency: 'UAH', apiKey: 'abc' }) }) : item));
  const installed = [{ id: 'someone.rates', url: 'https://github.com/someone/widgets', path: 'rates', ref: '' }, { id: 'someone.unused', url: 'https://example.org/x/y' }];
  const file = exportLayout({ widgets }, withExternal, installed, { withSettings: true });
  const rates = file.zones.right.find(item => item.moduleId === 'someone.rates');
  assert.deepEqual(rates.settings, { currency: 'UAH' }, 'a key named like a credential is left out');
  assert.deepEqual(file.sources, { 'someone.rates': { url: 'https://github.com/someone/widgets', path: 'rates' } });
});

test('a shared file is checked, and only the keys Pentad reads are kept', () => {
  const good = { format: 'pentad-layout', version: 1, name: 'Desk', extra: true,
    zones: { right: [{ moduleId: 'pentad.clock', size: 'label', frame: { padding: 4 }, note: 'x' }] },
    sources: { 'pentad.clock': { url: 'https://github.com/a/b' }, 'other.unused': { url: 'https://github.com/a/c' } } };
  const parsed = parseLayout(good);
  assert.ok(parsed.ok, JSON.stringify(parsed.errors));
  assert.deepEqual(parsed.layout.zones.right, [{ moduleId: 'pentad.clock', size: 'label', frame: { padding: 4 } }]);
  assert.deepEqual(parsed.layout.zones.left, []);
  assert.deepEqual(Object.keys(parsed.layout.sources), ['pentad.clock'], 'a source for a widget the layout does not name is dropped');
  for (const broken of [
    null, [], Object.assign({}, good, { format: 'waybar' }), Object.assign({}, good, { version: 2 }), Object.assign({}, good, { name: '' }),
    Object.assign({}, good, { zones: { right: [{ moduleId: '../x' }] } }),
    Object.assign({}, good, { zones: { right: [{ moduleId: 'pentad.clock', frame: { margin: 5 } }] } }),
    Object.assign({}, good, { zones: { right: [{ moduleId: 'pentad.clock', settings: { _zones: ['left'] } }] } }),
    Object.assign({}, good, { zones: { right: [{ moduleId: 'pentad.clock', settings: { nested: { a: 1 } } }] } }),
    Object.assign({}, good, { zones: { right: Array.from({ length: 10 }, () => ({ moduleId: 'pentad.clock' })) } }),
    Object.assign({}, good, { sources: { 'pentad.clock': { url: 'http://github.com/a/b' } } }),
    Object.assign({}, good, { sources: { 'pentad.clock': { url: 'file:///etc/passwd' } } }),
  ]) assert.equal(parseLayout(broken).ok, false, JSON.stringify(broken));
});

test('missing widgets are named with the link to install them from', () => {
  const shared = parseLayout({ format: 'pentad-layout', version: 1, name: 'Rates', zones: { right: [{ moduleId: 'someone.rates' }, { moduleId: 'pentad.clock' }], left: [{ moduleId: 'someone.other' }] },
    sources: { 'someone.rates': { url: 'https://github.com/someone/widgets', path: 'rates' } } }).layout;
  assert.deepEqual(missingWidgets(shared, catalog), [
    { moduleId: 'someone.other', source: null },
    { moduleId: 'someone.rates', source: { url: 'https://github.com/someone/widgets', path: 'rates' } },
  ]);
  assert.deepEqual(missingWidgets(shared, withExternal), [{ moduleId: 'someone.other', source: null }]);
});

test('applying a layout arranges the sections, brings frames and settings, and skips what is missing', () => {
  const shared = parseLayout({ format: 'pentad-layout', version: 1, name: 'Quiet',
    zones: { 'left-menu': [{ moduleId: 'pentad.workspaces' }], center: [{ moduleId: 'pentad.activity' }],
      right: [{ moduleId: 'pentad.weather', size: 'full', frame: { background: 'solid' }, settings: { units: 'fahrenheit', colour: 'red' } }, { moduleId: 'pentad.clock' }, { moduleId: 'someone.missing' }] } }).layout;
  const result = applyLayout(fresh().widgets, catalog, shared);
  assert.ok(result.ok);
  assert.deepEqual(result.skipped, ['someone.missing']);
  assert.deepEqual(names(result.widgets, 'left-menu'), [], 'an older file still opens, and what it put into the left panel is left out');
  assert.ok(names(result.widgets, 'right').includes('pentad.weather') && names(result.widgets, 'right').includes('pentad.clock'));
  const weather = sectionEntries(result.widgets, catalog, 'right').find(entry => entry.moduleId === 'pentad.weather');
  assert.equal(weather.size, 'full');
  const placement = result.widgets.find(item => item.instanceId === weather.instanceId);
  assert.equal(placement.settings._bg, 'solid');
  assert.equal(placement.settings.units, 'fahrenheit');
  assert.equal(placement.settings.colour, undefined, 'a setting the widget does not declare is left out, the rest still applies');
  assert.equal(valid(result.widgets).ok, true);
});

test('an exported layout applied to the default layout gives the same arrangement back', () => {
  const tuned = applyOperations(fresh().widgets, catalog, [{ op: 'add', module: 'pentad.weather', zone: 'right', before: 'clock-main' }]).widgets;
  const file = parseLayout(JSON.parse(JSON.stringify(exportLayout({ widgets: tuned }, catalog, [], {})))).layout;
  const back = applyLayout(fresh().widgets, catalog, file).widgets;
  for (const zone of zoneIds) assert.deepEqual(names(back, zone), names(tuned, zone), zone);
});
