// Operations on the layout's widgets, the one vocabulary every way of editing the layout speaks:
// the live editor, the `pentad layout` command and, later, a shared layout being applied. Each
// operation names its widget by instance id or, when one placement of it is on, by module id.
// Pure: no QML, no config access. Every function returns a new widgets list or the same one.

import { dropPlaces, move, place, remove, resize, sectionEntries, settle, trayEntries } from './layout-edit.mjs';
import { validateSettings } from './plugin-manifest.mjs';
import { backgrounds, frameLimits, sizesForWidget, openZoneIds, zoneOf } from './pentads.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const listOf = value => (Array.isArray(value) ? value : []);
const manifestOf = (catalog, moduleId) => (isObject(catalog) && isObject(catalog[moduleId]) && isObject(catalog[moduleId].manifest) ? catalog[moduleId].manifest : null);
const fail = (reason, detail) => ({ ok: false, reason: reason, detail: detail || '' });

export const operationNames = Object.freeze(['add', 'move', 'remove', 'size', 'set', 'frame']);

// What each section holds, for a listing: { sections: { zone: [{ instanceId, moduleId, name, size, sizes }] },
// available: [{ moduleId, name, zones }] } where available lists every widget that can be placed.
export function describeLayout(widgets, catalog) {
  const result = { sections: {}, available: [] };
  for (const zone of openZoneIds) {
    result.sections[zone] = sectionEntries(widgets, catalog, zone).map(entry => ({
      instanceId: entry.instanceId, moduleId: entry.moduleId, name: entry.name, size: entry.size, sizes: entry.sizes,
    }));
  }
  for (const entry of trayEntries(widgets, catalog)) result.available.push({ moduleId: entry.moduleId, name: entry.name, zones: entry.zones });
  return result;
}

// The sections a placed widget stands in, in section order.
function zonesOfInstance(widgets, catalog, instanceId) {
  return openZoneIds.filter(zone => sectionEntries(widgets, catalog, zone).some(entry => entry.instanceId === instanceId));
}

// Finds the placed widget a reference names: { ok, instanceId, moduleId } or a failure. An instance id
// wins; a module id is accepted while exactly one of its placements is on.
export function resolveWidget(widgets, catalog, ref) {
  if (typeof ref !== 'string' || ref === '') return fail('invalid-widget');
  const list = listOf(widgets);
  const own = list.find(item => item && item.instanceId === ref && item.enabled === true);
  if (own) return { ok: true, instanceId: own.instanceId, moduleId: own.moduleId };
  const matches = list.filter(item => item && item.moduleId === ref && item.enabled === true);
  if (matches.length === 1) return { ok: true, instanceId: matches[0].instanceId, moduleId: matches[0].moduleId };
  if (matches.length > 1) return fail('ambiguous-widget', matches.map(item => item.instanceId).join(' '));
  return fail(manifestOf(catalog, ref) ? 'not-placed' : 'unknown-widget', ref);
}

// The index place() and move() take for "before this widget" (or the end without one).
function indexBefore(widgets, catalog, moduleId, zone, before) {
  const spots = dropPlaces(widgets, catalog, moduleId, zone);
  if (!spots.ok) return { ok: false, reason: spots.reason || 'unsupported' };
  if (!before) return { ok: true, index: spots.places[spots.places.length - 1].index };
  const target = resolveWidget(widgets, catalog, before);
  if (!target.ok) return target;
  const spot = spots.places.find(item => item.before === target.instanceId);
  if (spot) return { ok: true, index: spot.index };
  // A section draws its slots one after another, so a widget only stands among those of its own slot.
  const there = sectionEntries(widgets, catalog, zone).some(entry => entry.instanceId === target.instanceId);
  return fail(there ? 'other-slot' : 'not-in-section', before);
}

// The section of a placed widget an operation means: the one it names, or the only one it is in.
function zoneFor(widgets, catalog, instanceId, zone) {
  const zones = zonesOfInstance(widgets, catalog, instanceId);
  if (zone !== undefined && zone !== '') {
    if (!zoneOf(zone)) return fail('invalid-zone', zone);
    return zones.includes(zone) ? { ok: true, zone: zone } : fail('not-in-section', zone);
  }
  if (zones.length === 1) return { ok: true, zone: zones[0] };
  return zones.length ? fail('ambiguous-zone', zones.join(' ')) : fail('not-placed', instanceId);
}

// A value typed as text, read the way the setting's field needs it. Other values pass as they are.
export function settingValue(field, value) {
  if (typeof value !== 'string' || !isObject(field)) return value;
  if (field.kind === 'integer') return /^-?\d+$/.test(value.trim()) ? Number(value) : value;
  if (field.kind === 'number') return value.trim() !== '' && Number.isFinite(Number(value)) ? Number(value) : value;
  if (field.kind === 'boolean') return value === 'true' ? true : value === 'false' ? false : value;
  if (field.kind === 'select') {
    const option = listOf(field.options).find(item => isObject(item) && String(item.value) === value);
    return option ? option.value : value;
  }
  return value;
}

function setSetting(widgets, catalog, instanceId, key, value) {
  const list = listOf(widgets);
  const placement = list.find(item => item && item.instanceId === instanceId);
  const manifest = placement ? manifestOf(catalog, placement.moduleId) : null;
  if (!manifest) return fail('unknown-widget', instanceId);
  if (typeof key !== 'string' || key === '' || key.charAt(0) === '_') return fail('invalid-setting', String(key));
  const field = listOf(manifest.settingsFields).find(item => isObject(item) && item.key === key);
  if (!field) return fail('invalid-setting', key);
  const patch = {};
  patch[key] = settingValue(field, value);
  const settings = Object.assign({}, isObject(placement.settings) ? placement.settings : {}, patch);
  const checked = validateSettings(manifest, settings);
  if (!checked.ok) return fail('invalid-value', key);
  if (isObject(placement.settings) && placement.settings[key] === patch[key]) return { ok: true, widgets: list };
  return { ok: true, widgets: list.map(item => (item.instanceId === instanceId ? Object.assign({}, item, { settings: settings }) : item)) };
}

const inSteps = (limit, value) => Number.isInteger(value) && value >= limit.min && value <= limit.max && (value - limit.min) % limit.step === 0;

// The frame around a widget, in every section it stands in: margin and padding in px, a background.
function setFrame(widgets, instanceId, operation) {
  const patch = {};
  if (operation.margin !== undefined) {
    const margin = settingValue({ kind: 'integer' }, operation.margin);
    if (!inSteps(frameLimits.margin, margin)) return fail('invalid-frame', 'margin');
    patch._margin = margin;
  }
  if (operation.padding !== undefined) {
    const padding = settingValue({ kind: 'integer' }, operation.padding);
    if (!inSteps(frameLimits.padding, padding)) return fail('invalid-frame', 'padding');
    patch._padding = padding;
  }
  if (operation.background !== undefined) {
    if (!backgrounds.includes(operation.background)) return fail('invalid-frame', 'background');
    patch._bg = operation.background;
  }
  if (!Object.keys(patch).length) return fail('invalid-frame');
  const list = listOf(widgets);
  return { ok: true, widgets: list.map(item => (item.instanceId === instanceId
    ? Object.assign({}, item, { settings: Object.assign({}, isObject(item.settings) ? item.settings : {}, patch) }) : item)) };
}

// Applies one operation: { ok, widgets } or { ok: false, reason, detail }. Operations:
//   { op: 'add', module, zone, before? }        put a widget into a section (at the end, or before one)
//   { op: 'move', widget, to, from?, before? }  carry a placed widget to a section or a new place
//   { op: 'remove', widget, zone? }             take it out of a section (off when none is left)
//   { op: 'size', widget, size, zone? }         choose its size in a section
//   { op: 'set', widget, key, value }           change one of its declared settings
//   { op: 'frame', widget, margin?, padding?, background? }   its frame, in every section
export function applyOperation(widgets, catalog, operation) {
  const list = listOf(widgets);
  if (!isObject(operation) || !operationNames.includes(operation.op)) return fail('invalid-operation');
  const op = operation.op;
  if (op === 'add') {
    const manifest = manifestOf(catalog, operation.module);
    if (!manifest) return fail('unknown-widget', String(operation.module || ''));
    if (manifest.tool) return fail('unsupported', operation.module);
    if (!zoneOf(operation.zone)) return fail('invalid-zone', String(operation.zone || ''));
    if (sectionEntries(list, catalog, operation.zone).some(entry => entry.moduleId === operation.module)) return fail('already-placed', operation.module);
    const spot = indexBefore(list, catalog, operation.module, operation.zone, operation.before);
    if (!spot.ok) return spot;
    const next = place(list, catalog, operation.module, operation.zone, spot.index);
    if (next === list) return fail('unsupported', operation.module);
    return { ok: true, widgets: settle(next, catalog, operation.module, operation.zone) };
  }
  const target = resolveWidget(list, catalog, operation.widget);
  if (!target.ok) return target;
  if (op === 'set') return setSetting(list, catalog, target.instanceId, operation.key, operation.value);
  if (op === 'frame') return setFrame(list, target.instanceId, operation);
  if (op === 'move') {
    if (!zoneOf(operation.to)) return fail('invalid-zone', String(operation.to || ''));
    const from = zoneFor(list, catalog, target.instanceId, operation.from);
    if (!from.ok) return from;
    const spot = indexBefore(list, catalog, target.moduleId, operation.to, operation.before);
    if (!spot.ok) return spot;
    const next = move(list, catalog, target.instanceId, from.zone, operation.to, spot.index);
    return { ok: true, widgets: from.zone === operation.to ? next : settle(next, catalog, target.moduleId, operation.to) };
  }
  const where = zoneFor(list, catalog, target.instanceId, operation.zone);
  if (!where.ok) return where;
  if (op === 'remove') return { ok: true, widgets: remove(list, catalog, target.instanceId, where.zone) };
  // size
  if (!sizesForWidget(manifestOf(catalog, target.moduleId), where.zone).includes(operation.size)) return fail('invalid-size', String(operation.size || ''));
  return { ok: true, widgets: resize(list, catalog, target.instanceId, where.zone, operation.size) };
}

// Applies operations in order, all or none: { ok, widgets } or the first failure with its `index`.
export function applyOperations(widgets, catalog, operations) {
  if (!Array.isArray(operations) || !operations.length) return fail('invalid-operation');
  let list = listOf(widgets);
  for (let i = 0; i < operations.length; i++) {
    const result = applyOperation(list, catalog, operations[i]);
    if (!result.ok) return Object.assign(result, { index: i });
    list = result.widgets;
  }
  return { ok: true, widgets: list };
}
