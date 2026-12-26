// Pentads: Pentad splits the layout into five sections. Every widget declares at least one
// section it can live in (manifest.pentads) and the framework adds Placement and Frame settings.
// This module is pure: no QML, no config access.

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
// A list read back through QML (a Repeater's modelData, a QVariantMap) is a Qt sequence: it has a
// length and indexes but Array.isArray is false. Placement lists are read as plain arrays either way.
export const listLike = value => (Array.isArray(value) ? value
  : value !== null && typeof value === 'object' && Number.isInteger(value.length) && value.length >= 0 ? Array.prototype.slice.call(value) : value);

// kind 'menu' = side panel (sizes Icon/Row/Tile), kind 'bar' = bar section (sizes Icon/Label/Full).
export const zones = Object.freeze([
  Object.freeze({ id: 'left-menu', kind: 'menu', label: 'Left menu' }),
  Object.freeze({ id: 'left', kind: 'bar', label: 'Left' }),
  Object.freeze({ id: 'center', kind: 'bar', label: 'Center' }),
  Object.freeze({ id: 'right', kind: 'bar', label: 'Right' }),
  Object.freeze({ id: 'right-menu', kind: 'menu', label: 'Right menu' }),
]);
export const zoneIds = Object.freeze(zones.map(zone => zone.id));

// The left menu is a fixed panel: the AI chat, the tools and the Stash, and nothing else. It stays a
// known section because a tool's manifest names it (that is how a tool joins the catalog) and older
// layouts store it, but no widget stands there and nothing can be placed into it.
export const fixedZoneIds = Object.freeze(['left-menu']);
// The sections a person arranges. Editors, presets and shared layouts work with these only.
export const openZones = Object.freeze(zones.filter(zone => !fixedZoneIds.includes(zone.id)));
export const openZoneIds = Object.freeze(openZones.map(zone => zone.id));

// The ONLY place that maps the five sections to the existing widgetSlots: menus = sidebars,
// center = the bar's center and the island panel under it, and the bar slots split as
// left = navigation + telemetry, right = tools + system.
// Changing a line here is enough: manifests, the consistency check, the page builder and config
// validation all read this table.
export const zoneSlots = Object.freeze({
  'left-menu': Object.freeze(['sidebar-left']),
  'left': Object.freeze(['navigation', 'telemetry']),
  'center': Object.freeze(['center', 'island-panel']),
  'right': Object.freeze(['tools', 'system']),
  'right-menu': Object.freeze(['sidebar-right']),
});

export const frameLimits = Object.freeze({
  margin: Object.freeze({ min: 0, max: 16, step: 4, default: 0 }),
  padding: Object.freeze({ min: 0, max: 12, step: 4, default: 0 }),
  position: Object.freeze({ min: 1, max: 9, step: 1, default: 1 }),
});
export const backgrounds = Object.freeze(['none', 'subtle', 'solid']);
export const sizesByKind = Object.freeze({ menu: Object.freeze(['icon', 'row', 'tile']), bar: Object.freeze(['icon', 'label', 'full']) });
export const defaultSizeByKind = Object.freeze({ menu: 'row', bar: 'icon' });
export const defaultBackground = 'none';
// The island panel lays its widgets on square cells (logic/center-panel.mjs): S 1x1, M 2x1, L 2x2,
// XL 2x3, XXL 3x3. A widget lists the ones it can draw in manifest.cardSizes, its default first.
export const cardSizes = Object.freeze(['S', 'M', 'L', 'XL', 'XXL']);
export const cellSlots = Object.freeze(['island-panel']);

export const isZone = id => zoneIds.includes(id);
export const zoneOf = id => zones.find(zone => zone.id === id) ?? null;
export const sizesFor = id => sizesByKind[zoneOf(id)?.kind ?? 'bar'];
export const defaultSize = id => defaultSizeByKind[zoneOf(id)?.kind ?? 'bar'];
// The cell sizes a manifest declares, in its order; a widget that declares none draws at M.
export const manifestCardSizes = manifest => Array.isArray(manifest?.cardSizes) && manifest.cardSizes.length
  && manifest.cardSizes.every(size => cardSizes.includes(size)) ? manifest.cardSizes.slice() : ['M'];
// The slot a widget takes in a section: the first of the section's slots its manifest allows.
export const slotIn = (manifest, id) => (zoneSlots[id] || []).find(slot => Array.isArray(manifest?.allowedSlots) && manifest.allowedSlots.includes(slot));
// The sizes one widget can take in a section: its card sizes on the island panel, else the section's.
export const sizesForWidget = (manifest, id) => cellSlots.includes(slotIn(manifest, id)) ? manifestCardSizes(manifest) : sizesFor(id);
export const defaultSizeForWidget = (manifest, id) => sizesForWidget(manifest, id) === sizesFor(id) ? defaultSize(id) : sizesForWidget(manifest, id)[0];

// Union of slots owned by the given sections, in table order.
export function slotsFor(selected) {
  const result = [];
  for (const id of zoneIds) if (Array.isArray(selected) && selected.includes(id)) for (const slot of zoneSlots[id]) if (!result.includes(slot)) result.push(slot);
  return result;
}

// Sections (canonical order) that own at least one of the given slots.
export function zonesForSlots(slotList) {
  return zoneIds.filter(id => Array.isArray(slotList) && zoneSlots[id].some(slot => slotList.includes(slot)));
}

// The sections a widget may be placed into: the ones its manifest names (or that own one of its
// slots) without the fixed panel. A tool names only that panel, so it has none.
export function placeableZones(manifest) {
  const named = Array.isArray(manifest?.pentads) && manifest.pentads.length ? manifest.pentads : zonesForSlots(manifest?.allowedSlots);
  return openZoneIds.filter(id => named.includes(id));
}

// Keeps known, allowed, unique ids in canonical order. Falls back to one section, never empty when any is allowed.
export function normalizeZones(value, allowed = zoneIds, fallback) {
  const plain = listLike(value);
  const list = Array.isArray(plain) ? plain : [];
  const permitted = zoneIds.filter(id => allowed.includes(id));
  const kept = permitted.filter(id => list.includes(id));
  if (kept.length) return kept;
  return fallback !== undefined && permitted.includes(fallback) ? [fallback] : permitted.slice(0, 1);
}

// A section can be switched off only while at least one other stays on.
export function canClear(selected, id) {
  const list = listLike(selected);
  return !(Array.isArray(list) && list.includes(id) && list.length <= 1);
}

// The sections a picker shows as chosen for a stored list: none while the widget stands nowhere.
export function pickedZones(value, allowed = openZoneIds) {
  const plain = listLike(value);
  const open = (Array.isArray(plain) ? plain : []).filter(id => !fixedZoneIds.includes(id));
  return open.length ? normalizeZones(open, allowed) : [];
}

// Toggles one section. Refuses unknown/unsupported sections and clearing the last one. The first
// section of a widget that stands nowhere is the one that is switched on.
export function toggleZone(selected, id, allowed = zoneIds) {
  const plain = listLike(selected);
  const current = Array.isArray(plain) && !plain.length ? [] : normalizeZones(selected, allowed);
  if (!isZone(id) || !allowed.includes(id)) return { ok: false, zones: current, error: 'unsupported' };
  if (current.includes(id)) {
    if (!canClear(current, id)) return { ok: false, zones: current, error: 'last' };
    return { ok: true, zones: current.filter(zone => zone !== id) };
  }
  return { ok: true, zones: normalizeZones([...current, id], allowed) };
}

export function pentadErrors(pentads) {
  if (!Array.isArray(pentads) || !pentads.length || new Set(pentads).size !== pentads.length || pentads.some(id => !isZone(id)))
    return [`manifest.pentads must be a unique non-empty array of: ${zoneIds.join(', ')}`];
  return [];
}

// Manifest pentads must agree with allowedSlots through the mapping table.
export function pentadSlotErrors(pentads, allowedSlots) {
  const errors = [];
  if (!Array.isArray(pentads) || !Array.isArray(allowedSlots)) return errors;
  for (const id of pentads) if (isZone(id) && !zoneSlots[id].some(slot => allowedSlots.includes(slot))) errors.push(`manifest.pentads ${id} has no matching slot in allowedSlots`);
  const covered = slotsFor(pentads);
  for (const slot of allowedSlots) if (!covered.includes(slot)) errors.push(`manifest.allowedSlots ${slot} is not covered by manifest.pentads`);
  return errors;
}

export const isReservedKey = key => typeof key === 'string' && key.startsWith('_');
export const reservedKeys = Object.freeze(['_zones', '_margin', '_padding', '_bg', ...zoneIds.map(id => `_order_${id}`), ...zoneIds.map(id => `_size_${id}`)]);

// Placement and frame values of a widget instance are stored in placement.settings of the layout
// document, under reserved keys that start with an underscore. This validates only those keys.
// allowed limits _zones (default: every section).
export function validatePlacementSettings(settings, { allowed = zoneIds } = {}) {
  const errors = [];
  if (!object(settings)) return { ok: false, errors: ['settings must be an object'] };
  const value = {};
  for (const key of Object.keys(settings)) {
    if (!isReservedKey(key)) continue;
    if (!reservedKeys.includes(key)) { errors.push(`settings.${key} is not a reserved placement key`); continue; }
    const v = key === '_zones' ? listLike(settings[key]) : settings[key];
    if (key === '_zones') {
      if (!Array.isArray(v) || !v.length || new Set(v).size !== v.length || v.some(id => !isZone(id))) errors.push('settings._zones must be a unique non-empty array of sections');
      else if (v.some(id => !allowed.includes(id))) errors.push('settings._zones contains a section the widget does not support');
      else value[key] = zoneIds.filter(id => v.includes(id));
    } else if (key === '_margin' || key === '_padding') {
      const lim = frameLimits[key === '_margin' ? 'margin' : 'padding'];
      if (!Number.isInteger(v) || v < lim.min || v > lim.max || (v - lim.min) % lim.step !== 0) errors.push(`settings.${key} must be ${lim.min}..${lim.max} in steps of ${lim.step}`);
      else value[key] = v;
    } else if (key === '_bg') {
      if (!backgrounds.includes(v)) errors.push(`settings._bg must be one of: ${backgrounds.join(', ')}`);
      else value[key] = v;
    } else if (key.startsWith('_order_')) {
      const lim = frameLimits.position;
      if (!Number.isInteger(v) || v < lim.min || v > lim.max) errors.push(`settings.${key} must be ${lim.min}..${lim.max}`);
      else value[key] = v;
    } else {
      const id = key.slice('_size_'.length);
      // A section with cell slots also stores the cell size of a widget placed there.
      const choices = (zoneSlots[id] || []).some(slot => cellSlots.includes(slot)) ? sizesFor(id).concat(cardSizes) : sizesFor(id);
      if (!choices.includes(v)) errors.push(`settings.${key} must be one of: ${choices.join(', ')}`);
      else value[key] = v;
    }
  }
  return errors.length ? { ok: false, errors } : { ok: true, value };
}

// Drops the reserved placement keys that do not validate (an empty or duplicated _zones, a
// position out of range...), keeping every other setting. A widget with a broken _zones falls back
// to its legacy slot instead of failing the whole layout document. Returns { settings, dropped }.
export function repairPlacementSettings(settings, { allowed = zoneIds } = {}) {
  if (!object(settings)) return { settings: {}, dropped: [] };
  const result = {};
  const dropped = [];
  for (const key of Object.keys(settings)) {
    if (!isReservedKey(key)) { result[key] = settings[key]; continue; }
    const checked = validatePlacementSettings({ [key]: settings[key] }, { allowed });
    if (checked.ok) result[key] = checked.value[key];
    else dropped.push(key);
  }
  return { settings: result, dropped };
}

// Full resolved placement of a widget instance (defaults filled in) for UI and consumers.
// fallbackSlot: the legacy placement.slot, used when _zones was never stored.
// `allowed` and `zones` leave out the fixed left panel. A widget an older layout kept only there
// stands nowhere (`zones` is empty) with its settings intact until it is given a section.
export function resolvePlacement(manifest, settings = {}, fallbackSlot) {
  const allowed = placeableZones(manifest);
  const known = allowed.concat(fixedZoneIds);
  const stored = object(settings) ? settings : {};
  const legacy = fallbackSlot !== undefined ? zonesForSlots([fallbackSlot]).find(id => known.includes(id)) : undefined;
  const fallback = legacy !== undefined ? legacy : allowed[0];
  const valid = (key, v) => validatePlacementSettings({ [key]: v }, { allowed: known }).ok;
  const pick = (key, fallback) => (own(stored, key) && valid(key, stored[key]) ? stored[key] : fallback);
  const result = {
    allowed,
    zones: normalizeZones(valid('_zones', stored._zones) ? stored._zones : undefined, known, fallback).filter(id => allowed.includes(id)),
    margin: pick('_margin', frameLimits.margin.default),
    padding: pick('_padding', frameLimits.padding.default),
    bg: pick('_bg', defaultBackground),
    order: {}, size: {},
  };
  for (const id of allowed) {
    result.order[id] = pick(`_order_${id}`, frameLimits.position.default);
    const sizes = sizesForWidget(manifest, id);
    const size = pick(`_size_${id}`, undefined);
    result.size[id] = sizes.includes(size) ? size : defaultSizeForWidget(manifest, id);
  }
  return result;
}

// Concentric radius law: inner radius = outer radius - padding, never negative.
export const innerRadius = (padding, outer) => Math.max(0, outer - padding);
