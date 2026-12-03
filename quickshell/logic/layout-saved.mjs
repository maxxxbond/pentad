// Presets the user saved, as the layout document stores them under `presets`:
// [{ id, name, zones: { section: [{ moduleId, size? }] } }]. Kept apart from layout-presets.mjs so
// the config parser can check the document without importing the editor.
// Pure: no QML, no config access.

import { zoneIds } from './pentads.mjs';

// The editor shows every preset in one row, so only a few can be kept.
export const savedLimit = 3;
export const savedNameLimit = 24;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// Returns the checked list, or throws with the reason. A document without presets has none.
export function parseSaved(value) {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > savedLimit) throw new Error('Invalid layout presets');
  const ids = new Set();
  return value.map((preset) => {
    if (!isObject(preset) || typeof preset.id !== 'string' || !/^saved-[a-z0-9]{1,12}$/.test(preset.id) || ids.has(preset.id))
      throw new Error('Invalid or duplicate layout preset');
    ids.add(preset.id);
    if (typeof preset.name !== 'string' || !preset.name.trim() || preset.name.length > savedNameLimit) throw new Error('Invalid layout preset name');
    if (!isObject(preset.zones)) throw new Error('Invalid layout preset sections');
    const zones = {};
    for (const zone of zoneIds) {
      const list = preset.zones[zone] === undefined ? [] : preset.zones[zone];
      if (!Array.isArray(list) || list.length > 9) throw new Error('Invalid layout preset section');
      zones[zone] = list.map((item) => {
        if (!isObject(item) || typeof item.moduleId !== 'string' || !item.moduleId || (item.size !== undefined && typeof item.size !== 'string'))
          throw new Error('Invalid layout preset widget');
        return item.size === undefined ? { moduleId: item.moduleId } : { moduleId: item.moduleId, size: item.size };
      });
    }
    return { id: preset.id, name: preset.name.trim(), zones };
  });
}
