// Layout presets: ready arrangements of the same five sections. A preset only says which widgets
// stand in which section and in what order; each widget keeps its own settings, and tools are left
// alone. Applying one returns a new widgets list for the layout document.
// Pure: no QML, no config access.

import { defaults } from './config.mjs';
import { dropPlaces, place, remove, sectionEntries, settle, trayEntries } from './layout-edit.mjs';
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

const presetOf = id => presets.find(preset => preset.id === id);

// The widgets list after `id` is applied: widgets the preset does not name leave their sections,
// the named ones are placed in order. Unknown ids return the list unchanged.
export function applyPreset(widgets, catalog, id) {
  const preset = presetOf(id);
  if (!preset) return widgets;
  const wanted = preset.zones(catalog);
  const managed = trayEntries(widgets, catalog).map(entry => entry.moduleId);
  let list = widgets;
  for (const zone of zoneIds) {
    for (const entry of sectionEntries(list, catalog, zone))
      if (managed.includes(entry.moduleId) && !(wanted[zone] || []).includes(entry.moduleId)) list = remove(list, catalog, entry.instanceId, zone);
  }
  for (const zone of zoneIds) {
    // Named widgets take the section's first places in order; a tool that lives there stays behind them.
    let index = 0;
    for (const moduleId of wanted[zone] || []) {
      if (!dropPlaces(list, catalog, moduleId, zone).ok) continue;
      list = settle(place(list, catalog, moduleId, zone, index++), catalog, moduleId, zone);
    }
  }
  return list;
}

const arrangement = (widgets, catalog) => zoneIds.map(zone => sectionEntries(widgets, catalog, zone).map(entry => entry.moduleId).join(',')).join('|');

// The preset the layout matches now, or '' when it is the user's own arrangement.
export function currentPreset(widgets, catalog) {
  const now = arrangement(widgets, catalog);
  const match = presets.find(preset => arrangement(applyPreset(widgets, catalog, preset.id), catalog) === now);
  return match ? match.id : '';
}
