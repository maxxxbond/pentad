import test from 'node:test';
import assert from 'node:assert/strict';
import { applyChoice, clampStep, sectionChips, sectionChoices, isSection, sectionIcons, sections, setWidget, shortcuts, shouldWelcome, stackShortcutRow, stepItems, steps, widgetGridColumns } from '../../quickshell/logic/welcome.mjs';
import { readFileSync, readdirSync } from 'node:fs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { openZoneIds, zoneIds } from '../../quickshell/logic/pentads.mjs';

const ready = { kind: 'ready' };
const fresh = () => ({
  documentStates: { interface: ready, theme: ready, layout: ready },
  revisions: { interface: null, theme: null, layout: null },
  documents: { interface: {} },
});

test('the tour opens only on a fresh start', () => {
  assert.equal(shouldWelcome(fresh()), true);
  const loading = fresh();
  loading.documentStates.theme = { kind: 'loading' };
  assert.equal(shouldWelcome(loading), false, 'waits until every file is read');
  const existing = fresh();
  existing.revisions.layout = 'abc';
  assert.equal(shouldWelcome(existing), false, 'an existing setup never sees it');
  const done = fresh();
  done.documents.interface = { welcomed: true };
  assert.equal(shouldWelcome(done), false);
  assert.equal(shouldWelcome(null), false);
});

test('every setting a step shows exists in the settings catalog', () => {
  for (const step of steps) assert.equal(stepItems(step, pages).length, step.items.length, step.id);
  assert.deepEqual(stepItems(steps[1], pages).map(item => item.key), ['appearance', 'lightFrom', 'darkFrom', 'accent']);
  assert.equal(clampStep(99), steps.length - 1);
  assert.equal(clampStep(-1), 0);
  assert.ok(shortcuts.every(item => item.keys.length > 0 && item.label));
});

test('the interface document accepts the welcome flag', () => {
  assert.equal(parseDocument('interface', JSON.stringify({ welcomed: true })).ok, true);
  assert.equal(parseDocument('interface', JSON.stringify({ welcomed: 'yes' })).ok, false);
});

// The installed catalog, as the plugin service builds it from the manifests.
const widgetsDir = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = {};
for (const name of readdirSync(widgetsDir)) {
  const manifest = JSON.parse(readFileSync(new URL(`${name}/manifest.json`, widgetsDir), 'utf8'));
  catalog[manifest.id] = { manifest };
}
const layout = () => JSON.parse(JSON.stringify(defaults.layout));
const ids = (zone, doc) => sectionChoices(zone, catalog, doc).map(choice => choice.id + (choice.on ? '*' : ''));

test('the widgets card covers the sections a person arranges, never the fixed left panel', () => {
  assert.deepEqual(sections.map(section => section.id), openZoneIds);
  assert.deepEqual([isSection('left-menu'), isSection('right-menu')], [false, true]);
  assert.ok(steps.some(step => step.id === 'widgets'));
});

test('each section offers the widgets its manifests name, tools excluded', () => {
  assert.deepEqual(ids('right-menu', layout()), ['pentad.workspaces', 'pentad.weather', 'pentad.player', 'pentad.clock', 'pentad.telemetry', 'pentad.audio-mixer']);
  assert.deepEqual(ids('left', layout()), ['showWorkspaces*', 'showActiveTitle*', 'pentad.weather', 'pentad.clock', 'pentad.focus', 'pentad.work', 'pentad.tools', 'pentad.shelf', 'pentad.telemetry*', 'pentad.audio-mixer', 'pentad.pinned-tiles', 'pentad.tray', 'pentad.status']);
  assert.deepEqual(ids('center', layout()), ['pentad.activity*', 'pentad.player*']);
  assert.deepEqual(ids('right', layout()), ['pentad.weather', 'pentad.clock*', 'pentad.focus*', 'pentad.work*', 'pentad.tools*', 'pentad.shelf', 'pentad.telemetry', 'pentad.audio-mixer', 'pentad.pinned-tiles*', 'pentad.tray*', 'pentad.status*']);
  assert.ok(!zoneIds.some(zone => ids(zone, layout()).some(id => id.startsWith('pentad.pdf') || id.startsWith('pentad.chat'))), 'tools stay in the tools sheet');
});

test('a widget someone else wrote shows up in its section', () => {
  const extra = Object.assign({}, catalog, { 'someone.notes': { manifest: {
    id: 'someone.notes', name: 'Notes', description: 'Quick notes', allowedSlots: ['sidebar-left', 'sidebar-right'], pentads: ['left-menu', 'right-menu'] } } });
  const notes = sectionChoices('right-menu', extra, layout()).find(choice => choice.id === 'someone.notes');
  assert.equal(notes.purpose, 'Quick notes');
  assert.equal(notes.on, false);
  const next = applyChoice(layout(), extra, 'right-menu', notes, true);
  const added = next.widgets.find(widget => widget.moduleId === 'someone.notes');
  assert.deepEqual([added.instanceId, added.slot, added.enabled], ['notes-1', 'sidebar-right', true]);
  const kept = layout();
  assert.equal(applyChoice(kept, extra, 'left-menu', notes, true), kept, 'the left panel takes nothing');
});

test('switching a widget reuses its placement and leaves other sections alone', () => {
  const start = layout();
  const on = setWidget(start.widgets, catalog, 'pentad.shelf', 'right', true);
  assert.equal(on.length, start.widgets.length, 'the switched-off Stash placement is reused');
  assert.equal(on.find(widget => widget.instanceId === 'shelf-main').enabled, true);
  assert.equal(setWidget(on, catalog, 'pentad.shelf', 'right', true), on, 'no change returns the same list');
  const off = setWidget(on, catalog, 'pentad.shelf', 'right', false);
  assert.equal(off.find(widget => widget.instanceId === 'shelf-main').enabled, false);
  const twoZones = [{ instanceId: 't', moduleId: 'pentad.telemetry', slot: 'telemetry', enabled: true, settings: { _zones: ['left', 'right'] } }];
  const leftOnly = setWidget(twoZones, catalog, 'pentad.telemetry', 'right', false);
  assert.deepEqual(leftOnly[0].settings._zones, ['left']);
  assert.equal(leftOnly[0].enabled, true);
});

test('switching weather on keeps the city it had while it stood nowhere', () => {
  const start = layout().widgets.map(item => (item.instanceId === 'weather-main' ? Object.assign({}, item, { settings: Object.assign({}, item.settings, { city: 'Oslo' }) }) : item));
  const on = setWidget(start, catalog, 'pentad.weather', 'right', true);
  assert.equal(on.length, start.length);
  const weather = on.find(item => item.instanceId === 'weather-main');
  assert.deepEqual([weather.settings.city, weather.settings._zones, weather.enabled], ['Oslo', ['right'], true]);
  const both = [Object.assign({}, weather, { settings: Object.assign({}, weather.settings, { _zones: ['left-menu', 'right'] }) })];
  assert.equal(setWidget(both, catalog, 'pentad.weather', 'right', false)[0].enabled, false, 'the left panel does not count as a section it still stands in');
});

test('every change of the card is a valid layout document', () => {
  let doc = layout();
  doc = applyChoice(doc, catalog, 'left', { kind: 'switch', id: 'showActiveTitle' }, false);
  doc = applyChoice(doc, catalog, 'right-menu', { kind: 'widget', id: 'pentad.audio-mixer' }, true);
  doc = applyChoice(doc, catalog, 'right', { kind: 'widget', id: 'pentad.telemetry' }, true);
  doc = applyChoice(doc, catalog, 'right', { kind: 'chip', id: 'ruler' }, true);
  doc = applyChoice(doc, catalog, 'right-menu', { kind: 'chip', id: 'vpn' }, false);
  assert.equal(doc.showActiveTitle, false);
  assert.equal(doc.barTools.show.ruler, true);
  assert.equal(doc.controlCenter.items.find(item => item.instanceId === 'vpn').visible, false);
  assert.ok(sectionChoices('right-menu', catalog, doc).find(choice => choice.id === 'pentad.audio-mixer').on);
  assert.ok(sectionChips('right', doc).chips.find(chip => chip.id === 'ruler').on);
  assert.ok(sectionIcons('right-menu', catalog, doc).length >= 2, 'the control center and the mixer');
  const parsed = parseDocument('layout', JSON.stringify(doc));
  assert.equal(parsed.ok, true, parsed.message || parsed.reason);
});

test('widget chooser gives each column a complete text area independent of gaps', () => {
  for (const [width, count] of [[0, 1], [300, 1], [390, 1], [423, 1], [424, 2], [639, 2], [640, 3], [1100, 3]])
    assert.equal(widgetGridColumns(width, 8), count);
  assert.equal(widgetGridColumns(635, 0), 3);
  assert.equal(widgetGridColumns(640, 24), 2);
  assert.equal(widgetGridColumns(NaN), 1);
});

test('shortcut details retain a distinct line on narrow views or with unusually wide chords', () => {
  assert.equal(stackShortcutRow(320, 80, 16), true);
  assert.equal(stackShortcutRow(400, 80, 16), false);
  assert.equal(stackShortcutRow(680, 115, 16), false);
  assert.equal(stackShortcutRow(680, 300, 16), true);
});
