import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { allPresets, applyPreset, canSave, currentPreset, presetShape, presets, removePreset, savePreset } from '../../quickshell/logic/layout-presets.mjs';
import { move, place, resize, sectionEntries } from '../../quickshell/logic/layout-edit.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { openZoneIds, zoneIds } from '../../quickshell/logic/pentads.mjs';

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
    assert.deepEqual(names(next, 'left-menu'), []);
    for (const zone of openZoneIds)
      assert.deepEqual([...names(next, zone)].sort(), wanted[zone].map(id => id.replace('pentad.', '')).sort(), `${preset.id} ${zone}`);
    assert.doesNotThrow(() => parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { widgets: next }))), preset.id);
    assert.equal(currentPreset(next, catalog), preset.id);
  }
});

test('Quiet leaves only desks, the island and the time', () => {
  assert.deepEqual(shape(applyPreset(fresh(), catalog, 'quiet')), { 'left-menu': [], 'left': [], 'center': ['activity'], 'right': ['clock'], 'right-menu': [] });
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
  const own = move(fresh(), catalog, 'clock-main', 'right', 'right-menu', 0);
  assert.equal(currentPreset(own, catalog), '');
  const list = fresh();
  assert.equal(applyPreset(list, catalog, 'nope'), list);
});

test('an arrangement of your own is saved in the layout document and comes back with its sizes', () => {
  let widgets = place(fresh(), catalog, 'pentad.weather', 'right', 0);
  widgets = resize(widgets, catalog, 'weather-main', 'right', 'icon');
  const layout = Object.assign({}, defaults.layout, { widgets });
  assert.equal(currentPreset(widgets, catalog, []), '');
  const saved = savePreset(layout, catalog, '  Mine ');
  assert.deepEqual(saved.presets.map(preset => [preset.id, preset.name]), [['saved-1', 'Mine']]);
  const parsed = parseDocument('layout', JSON.stringify(saved));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value.presets, saved.presets);
  assert.equal(currentPreset(widgets, catalog, saved.presets), 'saved-1');
  assert.deepEqual(allPresets(saved.presets).map(preset => preset.label), ['Classic', 'Quiet', 'Monitor', 'Studio', 'Mine']);

  const quiet = applyPreset(widgets, catalog, 'quiet', saved.presets);
  const back = applyPreset(quiet, catalog, 'saved-1', saved.presets);
  assert.deepEqual(shape(back), shape(widgets));
  assert.equal(sectionEntries(back, catalog, 'right').find(entry => entry.moduleId === 'pentad.weather').size, 'icon');

  assert.deepEqual(removePreset(saved, 'saved-1').presets, []);
  assert.equal(removePreset(saved, 'classic'), saved);
});

test('saving needs a name and stops at the limit; a broken preset list is refused', () => {
  let layout = Object.assign({}, defaults.layout, { widgets: fresh() });
  assert.equal(canSave(layout, '   '), false);
  assert.equal(savePreset(layout, catalog, ''), layout);
  for (const name of ['A', 'B', 'C', 'D']) layout = savePreset(layout, catalog, name);
  assert.equal(layout.presets.length, 3, 'the fourth is not kept');
  assert.equal(canSave(layout, 'E'), false);
  assert.equal(parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout))).value.presets.length, 0);
  const { presets: dropped, ...old } = defaults.layout;
  assert.deepEqual(parseDocument('layout', JSON.stringify(old)).value.presets, [], 'a document from before presets has none');
  for (const broken of [{}, [{ id: 'classic', name: 'x', zones: {} }], [{ id: 'saved-1', name: '', zones: {} }], [{ id: 'saved-1', name: 'x', zones: { left: ['a'] } }]])
    assert.equal(parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { presets: broken }))).ok, false);
});

test('a preset tells how many widgets each section gets, for its picture', () => {
  assert.deepEqual(presetShape(fresh(), catalog, 'quiet'), { 'left': 0, 'center': 1, 'right': 1, 'right-menu': 0 });
  assert.deepEqual(presetShape(fresh(), catalog, 'studio'), { 'left': 1, 'center': 1, 'right': 3, 'right-menu': 2 });
});
