// Layout presets: ready arrangements of the same five sections. A preset only says which widgets
// stand in which section and in what order; each widget keeps its own settings, and tools are left
// alone. Applying one returns a new widgets list for the layout document.
// Pure: no QML, no config access.

import { defaults } from './config.mjs';
import { dropPlaces, place, remove, resize, sectionEntries, settle, trayEntries } from './layout-edit.mjs';
import { savedLimit, savedNameLimit } from './layout-saved.mjs';

export { savedLimit };
import { zoneIds } from './pentads.mjs';

const classic = catalog => {
  const managed = trayEntries(defaults.layout.widgets, catalog).map(entry => entry.moduleId);
  const zones = {};
  for (const zone of zoneIds) zones[zone] = sectionEntries(defaults.layout.widgets, catalog, zone).map(entry => entry.moduleId).filter(id => managed.includes(id));
  return zones;
};

// id, label and summary are shown in the editor; zones lists widget ids per section, in order.
// A widget that is not installed, or that a section does not take, is skipped.
export const presets = Object.freeze([
  { id: 'classic', label: 'Classic', summary: 'Statuses on the left, tools on the right', zones: classic },
  { id: 'quiet', label: 'Quiet', summary: 'Only desks, the island and the time',
    zones: () => ({ 'left-menu': ['pentad.workspaces'], 'left': [], 'center': ['pentad.activity'], 'right': ['pentad.clock'], 'right-menu': [] }) },
  { id: 'monitor', label: 'Monitor', summary: 'Telemetry on the bar and in the left menu',
    zones: () => ({ 'left-menu': ['pentad.telemetry', 'pentad.workspaces', 'pentad.weather'], 'left': ['pentad.telemetry'], 'center': ['pentad.activity'],
      'right': ['pentad.tools', 'pentad.weather', 'pentad.clock'], 'right-menu': [] }) },
  { id: 'studio', label: 'Studio', summary: 'Sound on the left, capture and files on the right',
    zones: () => ({ 'left-menu': ['pentad.workspaces'], 'left': ['pentad.audio-mixer'], 'center': ['pentad.activity'],
      'right': ['pentad.tools', 'pentad.shelf', 'pentad.clock'], 'right-menu': ['pentad.audio-mixer', 'pentad.weather'] }) },
]);

const listOf = value => (Array.isArray(value) ? value : []);
const idOf = item => (typeof item === 'string' ? item : item.moduleId);

// The built-in presets, then the saved ones: [{ id, label, summary, saved }].
export function allPresets(saved) {
  return presets.map(preset => ({ id: preset.id, label: preset.label, summary: preset.summary, saved: false }))
    .concat(listOf(saved).map(preset => ({ id: preset.id, label: preset.name, summary: '', saved: true })));
}

const zonesOf = (id, catalog, saved) => {
  const builtin = presets.find(preset => preset.id === id);
  if (builtin) return builtin.zones(catalog);
  const own = listOf(saved).find(preset => preset.id === id);
  return own ? own.zones : null;
};

// The widgets list after `id` is applied: widgets the preset does not name leave their sections,
// the named ones are placed in order (a saved preset also brings their sizes back). `saved` is the
// layout document's presets. Unknown ids return the list unchanged.
export function applyPreset(widgets, catalog, id, saved) {
  const wanted = zonesOf(id, catalog, saved);
  if (!wanted) return widgets;
  const managed = trayEntries(widgets, catalog).map(entry => entry.moduleId);
  let list = widgets;
  for (const zone of zoneIds) {
    for (const entry of sectionEntries(list, catalog, zone))
      if (managed.includes(entry.moduleId) && !(wanted[zone] || []).some(item => idOf(item) === entry.moduleId)) list = remove(list, catalog, entry.instanceId, zone);
  }
  for (const zone of zoneIds) {
    // Named widgets take the section's first places in order; a tool that lives there stays behind them.
    let index = 0;
    for (const item of wanted[zone] || []) {
      const moduleId = idOf(item);
      if (!dropPlaces(list, catalog, moduleId, zone).ok) continue;
      list = settle(place(list, catalog, moduleId, zone, index++), catalog, moduleId, zone);
      if (typeof item === 'string' || !item.size) continue;
      const entry = sectionEntries(list, catalog, zone).find(found => found.moduleId === moduleId);
      if (entry && entry.sizes.includes(item.size)) list = resize(list, catalog, entry.instanceId, zone, item.size);
    }
  }
  return list;
}

const arrangement = (widgets, catalog) => zoneIds.map(zone => sectionEntries(widgets, catalog, zone)
  .map(entry => entry.moduleId + (entry.sizes.length ? ':' + entry.size : '')).join(',')).join('|');

// The preset the layout matches now, or '' when it is an arrangement of the user's own. A saved
// preset wins over a built-in one it happens to equal.
export function currentPreset(widgets, catalog, saved) {
  const now = arrangement(widgets, catalog);
  const ids = listOf(saved).map(preset => preset.id).concat(presets.map(preset => preset.id));
  return ids.find(id => arrangement(applyPreset(widgets, catalog, id, saved), catalog) === now) || '';
}

// Whether one more preset can be saved under `name`.
export function canSave(layout, name) {
  const text = typeof name === 'string' ? name.trim() : '';
  return text.length > 0 && text.length <= savedNameLimit && listOf(layout && layout.presets).length < savedLimit;
}

// The layout document with the current arrangement saved as a preset called `name`.
export function savePreset(layout, catalog, name) {
  if (!canSave(layout, name)) return layout;
  const saved = listOf(layout.presets);
  const managed = trayEntries(layout.widgets, catalog).map(entry => entry.moduleId);
  const zones = {};
  for (const zone of zoneIds) {
    zones[zone] = sectionEntries(layout.widgets, catalog, zone).filter(entry => managed.includes(entry.moduleId))
      .map(entry => (entry.sizes.length ? { moduleId: entry.moduleId, size: entry.size } : { moduleId: entry.moduleId }));
  }
  let number = 1;
  while (saved.some(preset => preset.id === 'saved-' + number)) number++;
  return Object.assign({}, layout, { presets: saved.concat([{ id: 'saved-' + number, name: name.trim(), zones }]) });
}

// The layout document without the saved preset `id`; the widgets stay where they are.
export function removePreset(layout, id) {
  const saved = listOf(layout && layout.presets);
  if (!saved.some(preset => preset.id === id)) return layout;
  return Object.assign({}, layout, { presets: saved.filter(preset => preset.id !== id) });
}

// How many widgets a preset puts in each section, for its small picture: { section: count }.
export function presetShape(widgets, catalog, id, saved) {
  const next = applyPreset(widgets, catalog, id, saved);
  const shape = {};
  for (const zone of zoneIds) shape[zone] = sectionEntries(next, catalog, zone).length;
  return shape;
}
