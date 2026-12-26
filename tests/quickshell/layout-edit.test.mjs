import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { addable, dropPlaces, dropVerdict, move, place, remove, resize, sectionEntries, sectionLimit, sections, settle, switchWidget, trayEntries } from '../../quickshell/logic/layout-edit.mjs';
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

test('the default layout reads as the sections a person arranges, and none is the fixed left panel', () => {
  const all = sections(fresh(), catalog);
  assert.deepEqual(Object.keys(all), openZoneIds);
  assert.ok(!openZoneIds.includes('left-menu'));
  assert.deepEqual(names(fresh(), 'left-menu'), []);
  assert.deepEqual(names(fresh(), 'left'), ['telemetry']);
  assert.deepEqual(names(fresh(), 'center'), ['activity', 'player'], 'the island, then the player on its panel');
  assert.deepEqual(names(fresh(), 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work', 'clock']);
  assert.deepEqual(names(fresh(), 'right-menu'), []);
  assert.deepEqual(all.left[0].sizes, [], 'telemetry draws one look on the bar');
  assert.deepEqual(all.right.map(entry => entry.sizes.length), [0, 0, 0, 0, 0, 0, 0]);
});

test('the tray lists widgets, not tools, with where each may go', () => {
  const tray = trayEntries(fresh(), catalog);
  const ids = tray.map(entry => entry.moduleId);
  assert.ok(ids.includes('pentad.weather') && ids.includes('pentad.clock'));
  assert.ok(!ids.includes('pentad.json'), 'tools stay in the tools sheet');
  const weather = tray.find(entry => entry.moduleId === 'pentad.weather');
  assert.deepEqual(weather.zones, ['left', 'right', 'right-menu']);
  assert.deepEqual(weather.placed, []);
  const clock = tray.find(entry => entry.moduleId === 'pentad.clock');
  assert.deepEqual(clock.zones, ['left', 'right', 'right-menu']);
  assert.ok(tray.every(entry => entry.icon && entry.name));
});

test('a section offers to add only widgets that may go there and are not there yet', () => {
  const left = addable(fresh(), catalog, 'left').map(entry => entry.moduleId);
  assert.ok(left.includes('pentad.weather'), 'weather stands nowhere yet');
  assert.ok(!left.includes('pentad.json'), 'tools stay in the tools sheet');
  assert.ok(!addable(fresh(), catalog, 'right').some(entry => entry.moduleId === 'pentad.clock'), 'the clock already stands there');
  assert.deepEqual(addable(fresh(), catalog, 'left-menu'), [], 'the left panel is fixed');
  for (const entry of addable(fresh(), catalog, 'center'))
    assert.ok(entry.zones.includes('center'));
});

test('the widget tray visits active placements once and lists all of a widget’s zones', () => {
  let reads = 0;
  const widgets = [
    { get moduleId() { reads++; return 'pentad.weather'; }, instanceId: 'w1', enabled: true,
      slot: 'left-menu', settings: { _zones: ['right', 'left-menu'] } },
    { moduleId: 'pentad.weather', instanceId: 'w2', enabled: true,
      slot: 'right-menu', settings: { _zones: ['right-menu'] } },
    { moduleId: 'pentad.weather', instanceId: 'w3', enabled: false,
      slot: 'left', settings: { _zones: ['left'] } },
    { moduleId: 'example.missing', instanceId: 'unknown', enabled: true, slot: 'left' },
  ];
  const weather = trayEntries(widgets, catalog).find(entry => entry.moduleId === 'pentad.weather');
  assert.deepEqual(weather.placed, ['right', 'right-menu']);
  assert.equal(reads, 1);
});

test('a widget moves to another section and keeps a valid document', () => {
  const moved = move(fresh(), catalog, 'telemetry-main', 'left', 'right', 0);
  assert.deepEqual(names(moved, 'left'), []);
  assert.ok(names(moved, 'right').includes('telemetry'));
  assert.equal(valid(moved).ok, true, JSON.stringify(valid(moved)));
  const back = move(moved, catalog, 'telemetry-main', 'right', 'left', 0);
  assert.deepEqual(names(back, 'left'), ['telemetry']);
  assert.equal(valid(back).ok, true);
});

test('the clock can live in a menu', () => {
  const moved = move(fresh(), catalog, 'clock-main', 'right', 'right-menu', 0);
  assert.deepEqual(names(moved, 'right-menu'), ['clock']);
  assert.deepEqual(names(moved, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work']);
  assert.equal(valid(moved).ok, true);
});

test('a section refuses a widget its manifest does not name', () => {
  assert.deepEqual(dropVerdict(fresh(), catalog, 'pentad.activity', 'left'), { ok: false, reason: 'unsupported' });
  const same = fresh();
  assert.equal(move(same, catalog, 'activity-main', 'center', 'left', 0), same);
  assert.equal(place(same, catalog, 'pentad.activity', 'right-menu', 0), same);
  assert.equal(dropVerdict(fresh(), catalog, 'pentad.weather', 'right').ok, true);
  assert.equal(dropVerdict(fresh(), catalog, 'example.missing', 'right').reason, 'unsupported');
});

test('reordering inside a section writes positions', () => {
  const start = ['weather', 'telemetry', 'clock'].reduce((list, id) => place(list, catalog, 'pentad.' + id, 'right-menu', 99), fresh());
  assert.deepEqual(names(start, 'right-menu'), ['weather', 'telemetry', 'clock']);
  const id = start.find(item => item.moduleId === 'pentad.clock' && item.instanceId !== 'clock-main').instanceId;
  const moved = move(start, catalog, id, 'right-menu', 'right-menu', 0);
  assert.deepEqual(names(moved, 'right-menu'), ['clock', 'weather', 'telemetry']);
  const last = move(moved, catalog, id, 'right-menu', 'right-menu', 99);
  assert.deepEqual(names(last, 'right-menu'), ['weather', 'telemetry', 'clock']);
  const same = move(last, catalog, id, 'right-menu', 'right-menu', 2);
  assert.equal(same, last, 'no change returns the same list');
});

test('placing from the tray adds, reuses and never doubles a widget', () => {
  const placed = place(fresh(), catalog, 'pentad.telemetry', 'right-menu', 0);
  assert.deepEqual(names(placed, 'right-menu'), ['telemetry']);
  assert.equal(placed.length, fresh().length + 1);
  assert.equal(valid(placed).ok, true, JSON.stringify(valid(placed)));
  const again = place(placed, catalog, 'pentad.telemetry', 'right-menu', 0);
  assert.equal(again, placed);
  const reused = place(fresh(), catalog, 'pentad.shelf', 'right', 0);
  assert.equal(reused.length, fresh().length, 'the switched-off Stash placement is reused');
  assert.ok(names(reused, 'right').includes('shelf'));
});

test('removing leaves other sections alone and switches off the last one', () => {
  const off = remove(fresh(), catalog, 'clock-main', 'right');
  assert.equal(off.find(item => item.instanceId === 'clock-main').enabled, false);
  assert.deepEqual(names(off, 'right'), ['tools', 'pinned-tiles', 'tray', 'status', 'focus', 'work']);
  const two = fresh().map(item => (item.instanceId === 'telemetry-main' ? Object.assign({}, item, { settings: { _zones: ['left', 'right'] } }) : item));
  assert.ok(names(two, 'right').includes('telemetry'));
  const one = remove(two, catalog, 'telemetry-main', 'left');
  assert.deepEqual(names(one, 'left'), []);
  assert.ok(names(one, 'right').includes('telemetry'));
  assert.equal(one.find(item => item.instanceId === 'telemetry-main').enabled, true);
  assert.equal(valid(one).ok, true);
});

test('a dropped widget takes the drop size where it draws sizes', () => {
  const moved = settle(place(fresh(), catalog, 'pentad.weather', 'right', 0), catalog, 'pentad.weather', 'right');
  const weather = sectionEntries(moved, catalog, 'right').find(entry => entry.moduleId === 'pentad.weather');
  assert.deepEqual([weather.size, weather.sizes, weather.sizeStored], ['label', ['icon', 'label', 'full'], true]);
  assert.equal(settle(moved, catalog, 'pentad.weather', 'right'), moved, 'a chosen size stays');
  const clock = settle(move(fresh(), catalog, 'clock-main', 'right', 'right-menu', 0), catalog, 'pentad.clock', 'right-menu');
  assert.equal(sectionEntries(clock, catalog, 'right-menu')[0].size, 'row');
  assert.deepEqual(sectionEntries(clock, catalog, 'right-menu')[0].sizes, ['icon', 'row', 'tile']);
  assert.equal(valid(moved).ok && valid(clock).ok, true);
});

test('a section sets the size', () => {
  const sized = resize(fresh(), catalog, 'telemetry-main', 'left', 'full');
  assert.equal(sectionEntries(sized, catalog, 'left')[0].size, 'full');
  assert.equal(resize(sized, catalog, 'telemetry-main', 'left', 'full'), sized);
  const same = fresh();
  assert.equal(resize(same, catalog, 'telemetry-main', 'left', 'tile'), same, 'a menu size is refused on the bar');
  assert.equal(valid(sized).ok, true);
});

test('a full section refuses one more', () => {
  let widgets = fresh();
  for (let i = 0; i < sectionLimit; i++) widgets = widgets.concat([{ instanceId: `w-${i}`, moduleId: 'pentad.weather', slot: 'sidebar-right', enabled: true, settings: {} }]);
  assert.equal(sectionEntries(widgets, catalog, 'right-menu').length, sectionLimit);
  assert.deepEqual(dropVerdict(widgets, catalog, 'pentad.clock', 'right-menu'), { ok: false, reason: 'full' });
});

test('a carried widget gets one place between each pair of its slot and one at the end', () => {
  const clock = dropPlaces(fresh(), catalog, 'pentad.clock', 'right');
  assert.equal(clock.ok, true);
  assert.equal(clock.slot, 'system');
  assert.equal(clock.own, 'clock-main');
  assert.deepEqual(clock.places.map(place => place.own), [false, false, false, false, false, true], 'after the status row, focus and work: the place it holds');

  const weather = dropPlaces(fresh(), catalog, 'pentad.weather', 'right');
  assert.equal(weather.own, '');
  assert.equal(weather.slot, clock.slot);
  assert.deepEqual(weather.places.map(place => place.before), ['pinned-tiles-main', 'tray-main', 'status-main', 'focus-main', 'work-main', 'clock-main', '']);
  for (const spot of weather.places) {
    const next = place(fresh(), catalog, 'pentad.weather', 'right', spot.index);
    const system = sectionEntries(next, catalog, 'right').filter(entry => entry.slot === weather.slot).map(entry => entry.moduleId);
    assert.equal(system.indexOf('pentad.weather'), spot.at, 'dropping on a place lands there');
  }

  const two = place(place(fresh(), catalog, 'pentad.telemetry', 'right-menu', 0), catalog, 'pentad.weather', 'right-menu', 99);
  const menu = dropPlaces(two, catalog, 'pentad.weather', 'right-menu');
  assert.deepEqual(menu.places.map(spot => [spot.before, spot.own]), [['telemetry-1', false], ['', true]]);
});

test('a section that refuses a widget has no places', () => {
  const refused = dropPlaces(fresh(), catalog, 'pentad.activity', 'right-menu');
  assert.deepEqual([refused.ok, refused.reason, refused.places.length], [false, 'unsupported', 0]);
});

test('nothing can be put into the left panel, by any move', () => {
  const list = fresh();
  for (const id of Object.keys(catalog)) {
    assert.deepEqual(dropVerdict(list, catalog, id, 'left-menu'), { ok: false, reason: 'unsupported' }, id);
    assert.equal(place(list, catalog, id, 'left-menu', 0), list, id);
  }
  assert.equal(move(list, catalog, 'clock-main', 'right', 'left-menu', 0), list);
  assert.ok(trayEntries(list, catalog).every(entry => entry.zones.length && !entry.zones.includes('left-menu')));
});

test('a widget an older layout kept in the left panel comes back with its settings', () => {
  const old = [
    { instanceId: 'weather-main', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true, settings: { city: 'Oslo', '_order_left-menu': 2 } },
    { instanceId: 'telemetry-2', moduleId: 'pentad.telemetry', slot: 'sidebar-left', enabled: true, settings: { _zones: ['left-menu', 'right'], _bg: 'solid' } },
  ];
  assert.equal(valid(old).ok, true);
  assert.deepEqual([names(old, 'left-menu'), names(old, 'right')], [[], ['telemetry']], 'its other sections stay');
  const placed = place(old, catalog, 'pentad.weather', 'right-menu', 0);
  assert.equal(placed.length, 2, 'the same placement is used');
  assert.deepEqual([placed[0].slot, placed[0].settings.city, placed[0].settings._zones], ['sidebar-right', 'Oslo', ['right-menu']]);
  assert.equal(valid(placed).ok, true);

  const on = switchWidget(old, catalog, 'weather-main', true);
  assert.deepEqual([names(on, 'left'), on[0].settings.city], [['weather'], 'Oslo'], 'switched on in Settings it takes its first section');
  assert.equal(switchWidget(on, catalog, 'weather-main', false)[0].enabled, false);
  assert.deepEqual(switchWidget(on, catalog, 'weather-main', true)[0].settings, on[0].settings, 'one that stands somewhere stays there');
});
