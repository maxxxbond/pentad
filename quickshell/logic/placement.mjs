// Applies widget placement: which enabled widgets a slot shows, in what order, with what frame.
// Pure (no QML, no config access). A widget with no stored `_zones` keeps its legacy single
// `slot` and renders exactly as before; frame defaults are neutral (0 / 0 / none).
import { fixedZoneIds, listLike, resolvePlacement, zoneOf, zoneSlots, zonesForSlots } from './pentads.mjs';

const manifestOf = (catalog, moduleId) => {
  const entry = catalog && catalog[moduleId];
  return entry && entry.manifest ? entry.manifest : null;
};

// Slots a placement occupies, one per active section. A section maps to the first of its slots
// that the widget's manifest allows; sections without such a slot are skipped. The fixed left panel
// holds no widgets, so a placement an older layout kept there occupies nothing.
export function occupiedSlots(manifest, placement) {
  const stored = placement.settings && Array.isArray(listLike(placement.settings._zones));
  if (!manifest || !stored) {
    const zone = zonesForSlots([placement.slot])[0];
    return fixedZoneIds.includes(zone) ? [] : [{ zone, slot: placement.slot }];
  }
  const allowedSlots = Array.isArray(manifest.allowedSlots) ? manifest.allowedSlots : [];
  const resolved = resolvePlacement(manifest, placement.settings, placement.slot);
  const result = [];
  for (const zone of resolved.zones) {
    const slot = zoneSlots[zone].find(candidate => allowedSlots.includes(candidate));
    if (slot !== undefined) result.push({ zone, slot });
  }
  return result;
}

// Enabled placements shown in `slot`, ordered by their Position in that section (stable for ties).
// Each entry is the original placement plus `slot` (the occupied slot), `zone`, `order`, `size`
// and `frame` { margin, padding, background }.
export function placementsForSlot(widgets, catalog, slot) {
  if (!Array.isArray(widgets)) return [];
  const entries = [];
  widgets.forEach((placement, index) => {
    if (!placement || placement.enabled !== true) return;
    const manifest = manifestOf(catalog, placement.moduleId);
    const found = occupiedSlots(manifest, placement).find(item => item.slot === slot);
    if (!found) return;
    const resolved = manifest ? resolvePlacement(manifest, placement.settings, placement.slot) : null;
    entries.push({
      index,
      value: Object.assign({}, placement, {
        slot,
        zone: found.zone,
        order: resolved && found.zone ? resolved.order[found.zone] : 1,
        size: resolved && found.zone ? resolved.size[found.zone] : undefined,
        frame: resolved
          ? { margin: resolved.margin, padding: resolved.padding, background: resolved.bg }
          : { margin: 0, padding: 0, background: 'none' },
      }),
    });
  });
  entries.sort((a, b) => a.value.order - b.value.order || a.index - b.index);
  return entries.map(entry => entry.value);
}

// What a stand shows for one placement: an entry per section the widget is in, with the slot the
// shell gives it there, the kind of surface ("bar" or "menu"), its size and its frame, the same
// values placementsForSlot hands the bar and the menus. The enabled flag does not matter here: a
// stand shows a widget the user is setting up, on or off.
export function standPlaces(manifest, placement) {
  if (!placement) return [];
  const resolved = manifest ? resolvePlacement(manifest, placement.settings, placement.slot) : null;
  const frame = resolved
    ? { margin: resolved.margin, padding: resolved.padding, background: resolved.bg }
    : { margin: 0, padding: 0, background: 'none' };
  return occupiedSlots(manifest, placement).filter(item => item.zone !== undefined).map(item => ({
    zone: item.zone,
    slot: item.slot,
    kind: zoneOf(item.zone)?.kind ?? 'bar',
    size: resolved ? resolved.size[item.zone] : undefined,
    frame,
  }));
}
