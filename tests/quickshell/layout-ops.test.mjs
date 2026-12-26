import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { applyOperation, applyOperations, describeLayout, resolveWidget, settingValue } from '../../quickshell/logic/layout-ops.mjs';
import { sectionEntries } from '../../quickshell/logic/layout-edit.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { openZoneIds } from '../../quickshell/logic/pentads.mjs';

const widgetsDir = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = {};
for (const name of readdirSync(widgetsDir)) {
  const manifest = JSON.parse(readFileSync(new URL(`${name}/manifest.json`, widgetsDir), 'utf8'));
  catalog[manifest.id] = { manifest };
}
const fresh = () => JSON.parse(JSON.stringify(defaults.layout.widgets));
const names = (widgets, zone) => sectionEntries(widgets, catalog, zone).map(entry => entry.moduleId.replace('pentad.', ''));
const valid = widgets => parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { widgets })));

test('a listing names every section and what can still be placed', () => {
  const listing = describeLayout(fresh(), catalog);
  assert.deepEqual(Object.keys(listing.sections), openZoneIds);
  assert.deepEqual(listing.sections.right.map(entry => entry.instanceId), ['tools-main', 'pinned-tiles-main', 'tray-main', 'status-main', 'focus-main', 'work-main', 'clock-main']);
  assert.ok(listing.available.some(entry => entry.moduleId === 'pentad.weather' && entry.zones.includes('right')));
  assert.ok(!listing.available.some(entry => entry.moduleId === 'pentad.json'), 'tools are not offered');
});

test('a widget is named by instance id, or by module id while one placement is on', () => {
  assert.deepEqual(resolveWidget(fresh(), catalog, 'clock-main'), { ok: true, instanceId: 'clock-main', moduleId: 'pentad.clock' });
  assert.equal(resolveWidget(fresh(), catalog, 'pentad.clock').instanceId, 'clock-main');
  assert.equal(resolveWidget(fresh(), catalog, 'pentad.audio-mixer').reason, 'not-placed', 'both mixer placements are off');
  assert.equal(resolveWidget(fresh(), catalog, 'someone.missing').reason, 'unknown-widget');
  const twice = fresh().map(item => (item.moduleId === 'pentad.audio-mixer' ? Object.assign({}, item, { enabled: true }) : item));
  const ambiguous = resolveWidget(twice, catalog, 'pentad.audio-mixer');
  assert.equal(ambiguous.reason, 'ambiguous-widget');
  assert.equal(ambiguous.detail, 'mixer-main mixer-bar');
});

test('add puts a widget at the end of a section, or before a named one, and keeps the document valid', () => {
  const end = applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'right' });
  assert.ok(end.ok);
  assert.deepEqual(names(end.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'clock', 'weather']);
  assert.equal(end.widgets.length, fresh().length, 'the weather that stood nowhere is used, with its settings');
  assert.equal(valid(end.widgets).ok, true);
  const before = applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'right', before: 'pentad.clock' });
  assert.deepEqual(names(before.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'weather', 'clock']);
  assert.equal(valid(before.widgets).ok, true);
});

test('add refuses what a section cannot take, and names the reason', () => {
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'center' }).reason, 'unsupported');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'top' }).reason, 'invalid-zone');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'left-menu' }).reason, 'unsupported', 'the left panel is fixed');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'someone.missing', zone: 'right' }).reason, 'unknown-widget');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.json', zone: 'right' }).reason, 'unsupported');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.clock', zone: 'right' }).reason, 'already-placed');
  assert.equal(applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'right', before: 'telemetry-main' }).reason, 'not-in-section');
});

test('move carries a widget out of its only section, or the one named', () => {
  const moved = applyOperation(fresh(), catalog, { op: 'move', widget: 'telemetry-main', to: 'right', before: 'clock-main' });
  assert.ok(moved.ok);
  assert.deepEqual(names(moved.widgets, 'left'), []);
  assert.deepEqual(names(moved.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'telemetry', 'clock']);
  assert.equal(valid(moved.widgets).ok, true);
  const within = applyOperation(fresh(), catalog, { op: 'move', widget: 'clock-main', to: 'right', before: 'focus-main' });
  assert.deepEqual(names(within.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'clock', 'focus', 'work']);
  assert.equal(applyOperation(fresh(), catalog, { op: 'move', widget: 'clock-main', to: 'right', before: 'tools-main' }).reason, 'other-slot',
    'the tools pill draws ahead of the system slot, so nothing of that slot stands before it');
  const both = fresh().map(item => (item.instanceId === 'weather-main' ? Object.assign({}, item, { settings: Object.assign({}, item.settings, { _zones: ['right', 'right-menu'] }) }) : item));
  assert.deepEqual(names(both, 'right'), ['tools', 'weather', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'clock'], 'without a stored order it stands first in its slot');
  assert.equal(applyOperation(both, catalog, { op: 'move', widget: 'weather-main', to: 'left' }).reason, 'ambiguous-zone');
  const fromRight = applyOperation(both, catalog, { op: 'move', widget: 'weather-main', from: 'right', to: 'left' });
  assert.deepEqual([names(fromRight.widgets, 'left'), names(fromRight.widgets, 'right-menu')], [['telemetry', 'weather'], ['weather']]);
  assert.equal(applyOperation(fresh(), catalog, { op: 'move', widget: 'clock-main', from: 'left', to: 'right-menu' }).reason, 'not-in-section');
  assert.equal(applyOperation(fresh(), catalog, { op: 'move', widget: 'weather-main', to: 'left' }).reason, 'not-placed', 'it stands nowhere until it is added');
});

test('add places a new instance with its own settings, so a module id can then name two', () => {
  const two = applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.telemetry', zone: 'right' }).widgets;
  assert.equal(resolveWidget(two, catalog, 'pentad.telemetry').reason, 'ambiguous-widget');
  const fromRight = applyOperation(two, catalog, { op: 'remove', widget: 'telemetry-1' });
  assert.deepEqual(names(fromRight.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'clock']);
  assert.deepEqual(names(fromRight.widgets, 'left'), ['telemetry']);
  const gone = applyOperation(fresh(), catalog, { op: 'remove', widget: 'clock-main' });
  assert.equal(gone.widgets.find(item => item.instanceId === 'clock-main').enabled, false);
  assert.equal(valid(gone.widgets).ok, true);
});

test('size accepts only the sizes the widget has in that section', () => {
  const two = applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'right' }).widgets;
  const full = applyOperation(two, catalog, { op: 'size', widget: 'weather-main', size: 'full' });
  assert.ok(full.ok);
  assert.equal(sectionEntries(full.widgets, catalog, 'right').find(entry => entry.instanceId === 'weather-main').size, 'full');
  assert.equal(applyOperation(two, catalog, { op: 'size', widget: 'weather-main', size: 'tile' }).reason, 'invalid-size');
  const inMenu = applyOperation(fresh(), catalog, { op: 'add', module: 'pentad.weather', zone: 'right-menu' }).widgets;
  assert.equal(applyOperation(inMenu, catalog, { op: 'size', widget: 'weather-main', size: 'tile' }).ok, true, 'a menu takes tile');
});

test('set changes a declared setting, typed from text, and refuses the rest', () => {
  const units = applyOperation(fresh(), catalog, { op: 'set', widget: 'pentad.weather', key: 'units', value: 'fahrenheit' });
  assert.ok(units.ok);
  assert.equal(units.widgets.find(item => item.instanceId === 'weather-main').settings.units, 'fahrenheit');
  const latitude = applyOperation(fresh(), catalog, { op: 'set', widget: 'weather-main', key: 'latitude', value: '48.5' });
  assert.equal(latitude.widgets.find(item => item.instanceId === 'weather-main').settings.latitude, 48.5);
  assert.equal(applyOperation(fresh(), catalog, { op: 'set', widget: 'weather-main', key: 'latitude', value: '120' }).reason, 'invalid-value');
  assert.equal(applyOperation(fresh(), catalog, { op: 'set', widget: 'weather-main', key: 'units', value: 'kelvin' }).reason, 'invalid-value');
  assert.equal(applyOperation(fresh(), catalog, { op: 'set', widget: 'weather-main', key: 'colour', value: 'red' }).reason, 'invalid-setting');
  assert.equal(applyOperation(fresh(), catalog, { op: 'set', widget: 'weather-main', key: '_zones', value: 'right' }).reason, 'invalid-setting', 'framework keys stay with the editor');
  assert.equal(valid(units.widgets).ok, true);
});

test('frame sets margin, padding and background within their steps', () => {
  const framed = applyOperation(fresh(), catalog, { op: 'frame', widget: 'clock-main', margin: '8', padding: 4, background: 'subtle' });
  assert.ok(framed.ok);
  const settings = framed.widgets.find(item => item.instanceId === 'clock-main').settings;
  assert.deepEqual([settings._margin, settings._padding, settings._bg], [8, 4, 'subtle']);
  assert.equal(valid(framed.widgets).ok, true);
  assert.equal(applyOperation(fresh(), catalog, { op: 'frame', widget: 'clock-main', margin: 6 }).detail, 'margin', 'margins go in steps of 4');
  assert.equal(applyOperation(fresh(), catalog, { op: 'frame', widget: 'clock-main', padding: 16 }).detail, 'padding');
  assert.equal(applyOperation(fresh(), catalog, { op: 'frame', widget: 'clock-main', background: 'glass' }).detail, 'background');
  assert.equal(applyOperation(fresh(), catalog, { op: 'frame', widget: 'clock-main' }).reason, 'invalid-frame');
});

test('text is read the way each kind of field needs it', () => {
  assert.equal(settingValue({ kind: 'integer' }, '12'), 12);
  assert.equal(settingValue({ kind: 'integer' }, '1.5'), '1.5');
  assert.equal(settingValue({ kind: 'boolean' }, 'false'), false);
  assert.equal(settingValue({ kind: 'select', options: [{ value: 2, label: 'Two' }] }, '2'), 2);
  assert.equal(settingValue({ kind: 'text' }, '42'), '42');
  assert.equal(settingValue({ kind: 'number' }, 7), 7, 'a typed value passes as it is');
});

test('a batch of operations applies all or none and names the one that failed', () => {
  const batch = applyOperations(fresh(), catalog, [
    { op: 'add', module: 'pentad.weather', zone: 'right' },
    { op: 'move', widget: 'clock-main', to: 'right', before: 'focus-main' },
  ]);
  assert.ok(batch.ok);
  assert.deepEqual(names(batch.widgets, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'clock', 'focus', 'work', 'weather']);
  const start = fresh();
  const broken = applyOperations(start, catalog, [{ op: 'add', module: 'pentad.weather', zone: 'right' }, { op: 'size', widget: 'clock-main', size: 'huge' }]);
  assert.deepEqual([broken.ok, broken.reason, broken.index], [false, 'invalid-size', 1]);
  assert.equal(applyOperations(start, catalog, []).reason, 'invalid-operation');
  assert.equal(applyOperation(start, catalog, { op: 'paint' }).reason, 'invalid-operation');
});
