import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { applyPreset, currentPreset, presets } from '../../quickshell/logic/layout-presets.mjs';
import { move, sectionEntries } from '../../quickshell/logic/layout-edit.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { zoneIds } from '../../quickshell/logic/pentads.mjs';

const widgetsDir = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = {};
for (const name of readdirSync(widgetsDir)) {
  const manifest = JSON.parse(readFileSync(new URL(`${name}/manifest.json`, widgetsDir), 'utf8'));
  catalog[manifest.id] = { manifest };
}
const fresh = () => JSON.parse(JSON.stringify(defaults.layout.widgets));
// Tools (the chat among them) are not part of a preset, so the comparisons leave them out.
const names = (widgets, zone) => sectionEntries(widgets, catalog, zone).filter(entry => !catalog[entry.moduleId].manifest.tool).map(entry => entry.moduleId.replace('pentad.', ''));
const shape = widgets => Object.fromEntries(zoneIds.map(zone => [zone, names(widgets, zone)]));

test('the default layout is the Classic preset', () => {
  assert.equal(currentPreset(fresh(), catalog), 'classic');
  assert.deepEqual(shape(applyPreset(fresh(), catalog, 'classic')), shape(fresh()));
});

test('every preset places each widget it names and saves a valid document', () => {
  for (const preset of presets) {
    const next = applyPreset(fresh(), catalog, preset.id);
    const wanted = preset.zones(catalog);
    for (const zone of zoneIds)
      assert.deepEqual([...names(next, zone)].sort(), wanted[zone].map(id => id.replace('pentad.', '')).sort(), `${preset.id} ${zone}`);
    assert.doesNotThrow(() => parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { widgets: next }))), preset.id);
    assert.equal(currentPreset(next, catalog), preset.id);
  }
});

test('Quiet leaves only desks, the island and the time', () => {
  assert.deepEqual(shape(applyPreset(fresh(), catalog, 'quiet')), { 'left-menu': ['workspaces'], 'left': [], 'center': ['activity'], 'right': ['clock'], 'right-menu': [] });
});

test('a preset keeps widget settings and leaves tools alone, and Classic brings the layout back', () => {
  const start = fresh().map(item => (item.moduleId === 'pentad.weather' ? Object.assign({}, item, { settings: Object.assign({}, item.settings, { city: 'Kyiv' }) }) : item));
  const quiet = applyPreset(start, catalog, 'quiet');
  assert.equal(quiet.find(item => item.moduleId === 'pentad.weather').settings.city, 'Kyiv');
  const tools = list => list.filter(item => catalog[item.moduleId] && catalog[item.moduleId].manifest.tool).map(item => [item.instanceId, item.enabled]);
  assert.deepEqual(tools(quiet), tools(start));
  assert.deepEqual(shape(applyPreset(quiet, catalog, 'classic')), shape(start));
});

test('an arrangement of your own matches no preset, and an unknown preset changes nothing', () => {
  const own = move(fresh(), catalog, 'clock-main', 'right', 'left-menu', 0);
  assert.equal(currentPreset(own, catalog), '');
  const list = fresh();
  assert.equal(applyPreset(list, catalog, 'nope'), list);
});
