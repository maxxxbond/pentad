// The layout editor: what each section a person arranges holds (all but the fixed left panel), and
// the moves a drag makes. A widget may sit in any section its manifest names; the section decides its
// size there. Every function returns a new widgets list (or the same one when nothing changes) for
// the layout document.
// Pure: no QML, no config access.

import { occupiedSlots, placementsForSlot } from './placement.mjs';
import { cellSlots, defaultSizeForWidget, frameLimits, openZoneIds, placeableZones, resolvePlacement, sizesForWidget, slotIn, zoneOf, zoneSlots } from './pentads.mjs';
import { setWidget, widgetMeta } from './welcome.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const listOf = value => (Array.isArray(value) ? value : []);
const manifestOf = (catalog, moduleId) => (isObject(catalog) && isObject(catalog[moduleId]) && isObject(catalog[moduleId].manifest) ? catalog[moduleId].manifest : null);

// A section holds at most this many widgets: its Position setting runs 1..9.
export const sectionLimit = frameLimits.position.max;

// The widgets of one section in the order it draws them. Each entry: instanceId, moduleId, name,
// icon, purpose, size (in this section), sizes (the section's choices, empty when the widget draws
// one look there), sizeStored (the size was chosen, not the default), zones (where the widget may go).
export function sectionEntries(widgets, catalog, zone) {
  const entries = [];
  for (const slot of zoneSlots[zone] || []) {
    for (const placement of placementsForSlot(listOf(widgets), catalog, slot)) {
      if (placement.zone !== zone) continue;
      const manifest = manifestOf(catalog, placement.moduleId);
      const meta = widgetMeta(manifest);
      entries.push({
        instanceId: placement.instanceId, moduleId: placement.moduleId, slot,
        name: manifest ? manifest.name : placement.moduleId, icon: meta.icon, purpose: meta.purpose,
        size: placement.size || defaultSizeForWidget(manifest, zone), zones: placeableZones(manifest),
        // On the island panel the widget's cell sizes (more than one to choose from); elsewhere the
        // section's sizes, or none when this widget looks the same in every size here.
        sizes: cellSlots.includes(slot)
          ? (sizesForWidget(manifest, zone).length > 1 ? sizesForWidget(manifest, zone) : [])
          : (meta.sized.includes(zoneOf(zone).kind) ? sizesForWidget(manifest, zone) : []),
        sizeStored: isObject(placement.settings) && placement.settings[`_size_${zone}`] !== undefined,
      });
    }
  }
  return entries;
}

// Every section's entries, keyed by section id.
export function sections(widgets, catalog) {
  const result = {};
  for (const zone of openZoneIds) result[zone] = sectionEntries(widgets, catalog, zone);
  return result;
}

// The tray: every widget that can be placed, tools excluded (they live in the tools sheet).
// Each entry: moduleId, name, icon, purpose, zones (where it may go), placed (where it is now).
export function trayEntries(widgets, catalog) {
  const placements = new Map();
  for (const placement of listOf(widgets)) {
    if (placement?.enabled !== true) continue;
    const id = placement.moduleId;
    const manifest = manifestOf(catalog, id);
    if (!manifest || manifest.tool) continue;
    if (!placements.has(id)) placements.set(id, new Set());
    const zones = placements.get(id);
    for (const slot of occupiedSlots(manifest, placement)) zones.add(slot.zone);
  }
  const result = [];
  for (const id of Object.keys(isObject(catalog) ? catalog : {}).sort()) {
    const manifest = manifestOf(catalog, id);
    // A widget made only for the left panel has no section to go to.
    if (!manifest || manifest.tool || !placeableZones(manifest).length) continue;
    const meta = widgetMeta(manifest);
    const zones = placements.get(id);
    const placed = zones ? openZoneIds.filter(zone => zones.has(zone)) : [];
    result.push({ moduleId: id, name: manifest.name, icon: meta.icon, purpose: meta.purpose, zones: placeableZones(manifest), placed });
  }
  return result;
}

// What may still go into a section: tray entries whose manifest names it, that do not stand there
// yet and that the section has room for (the studio's Add list).
export function addable(widgets, catalog, zone) {
  return trayEntries(widgets, catalog).filter(entry => entry.zones.includes(zone) && !entry.placed.includes(zone)
    && dropVerdict(widgets, catalog, entry.moduleId, zone).ok);
}

// Whether a widget may be dropped into a section, and why not: 'unsupported' (its manifest does
// not name the section) or 'full'. A widget already there may always be moved within it.
export function dropVerdict(widgets, catalog, moduleId, zone) {
  const manifest = manifestOf(catalog, moduleId);
  if (!manifest || !zoneOf(zone) || !placeableZones(manifest).includes(zone)) return { ok: false, reason: 'unsupported' };
  const entries = sectionEntries(widgets, catalog, zone);
  if (!entries.some(entry => entry.moduleId === moduleId) && entries.length >= sectionLimit) return { ok: false, reason: 'full' };
  return { ok: true, reason: '' };
}

// The places a carried widget may land in a section, in the order the section draws them. A widget
// always lands in one slot of the section, so its places stand among that slot's widgets:
// { ok, reason, slot, own, places: [{ at, index, before, own }] }. `index` is what place() and
// move() take, `before` is the widget the place stands in front of ('' for the end), and `own`
// marks the place the widget already holds in this section (and names that widget one level up).
export function dropPlaces(widgets, catalog, moduleId, zone) {
  const verdict = dropVerdict(widgets, catalog, moduleId, zone);
  const none = { ok: false, reason: verdict.reason, slot: '', own: '', places: [] };
  if (!verdict.ok) return none;
  const manifest = manifestOf(catalog, moduleId);
  const slot = (zoneSlots[zone] || []).find(candidate => listOf(manifest.allowedSlots).includes(candidate));
  if (slot === undefined) return Object.assign(none, { reason: 'unsupported' });
  const entries = sectionEntries(widgets, catalog, zone);
  const self = entries.find(entry => entry.moduleId === moduleId);
  const peers = entries.filter(entry => entry.slot === slot && entry !== self);
  const first = peers.length ? entries.indexOf(peers[0]) : entries.length;
  const ahead = entries.filter((entry, i) => entry.slot !== slot && i < first).length;
  const held = self && self.slot === slot ? entries.filter(entry => entry.slot === slot).indexOf(self) : -1;
  const places = [];
  for (let at = 0; at <= peers.length; at++) places.push({ at, index: ahead + at, before: at < peers.length ? peers[at].instanceId : '', own: at === held });
  return { ok: true, reason: '', slot, own: self ? self.instanceId : '', places };
}

const withSettings = (placement, patch) => Object.assign({}, placement, { settings: Object.assign({}, isObject(placement.settings) ? placement.settings : {}, patch) });

// Writes Position 1..n to the section's widgets so that `instanceId` lands at `index` among the
// widgets of its own slot. A section's slots draw one after another, so the order is kept per slot.
function reorder(widgets, catalog, zone, instanceId, index) {
  const entries = sectionEntries(widgets, catalog, zone);
  const moved = entries.find(entry => entry.instanceId === instanceId);
  if (!moved) return widgets;
  const peers = entries.filter(entry => entry.slot === moved.slot && entry.instanceId !== instanceId);
  const before = entries.filter(entry => entry.slot !== moved.slot && entries.indexOf(entry) < entries.indexOf(peers[0] || moved)).length;
  const at = Math.max(0, Math.min(peers.length, (Number.isInteger(index) ? index : peers.length) - before));
  peers.splice(at, 0, moved);
  const position = new Map(peers.map((entry, i) => [entry.instanceId, Math.min(sectionLimit, i + 1)]));
  let changed = false;
  const next = widgets.map(placement => {
    if (!position.has(placement.instanceId)) return placement;
    const key = `_order_${zone}`;
    if (isObject(placement.settings) && placement.settings[key] === position.get(placement.instanceId)) return placement;
    changed = true;
    return withSettings(placement, { [key]: position.get(placement.instanceId) });
  });
  return changed ? next : widgets;
}

// Drops a widget from the tray into a section at `index`. A widget already in the section is moved.
export function place(widgets, catalog, moduleId, zone, index) {
  const list = listOf(widgets);
  if (!dropVerdict(list, catalog, moduleId, zone).ok) return list;
  const next = setWidget(list, catalog, moduleId, zone, true);
  const entry = sectionEntries(next, catalog, zone).find(item => item.moduleId === moduleId);
  return entry ? reorder(next, catalog, zone, entry.instanceId, index) : next;
}

// Drags a placed widget from one section to another (or within one) and lands it at `index`.
export function move(widgets, catalog, instanceId, fromZone, toZone, index) {
  const list = listOf(widgets);
  const placement = list.find(item => item && item.instanceId === instanceId);
  const manifest = placement ? manifestOf(catalog, placement.moduleId) : null;
  if (!placement || !manifest) return list;
  if (fromZone === toZone) return reorder(list, catalog, toZone, instanceId, index);
  if (!dropVerdict(list, catalog, placement.moduleId, toZone).ok) return list;
  // The same widget already sits in the target section: this one just leaves its own.
  if (sectionEntries(list, catalog, toZone).some(entry => entry.moduleId === placement.moduleId)) return remove(list, catalog, instanceId, fromZone);
  const current = resolvePlacement(manifest, placement.settings, placement.slot).zones;
  const zones = openZoneIds.filter(zone => (current.includes(zone) && zone !== fromZone) || zone === toZone);
  const slot = (zoneSlots[zones[0]] || []).find(candidate => listOf(manifest.allowedSlots).includes(candidate));
  const next = list.map(item => (item.instanceId === instanceId ? Object.assign(withSettings(item, { _zones: zones }), slot === undefined ? {} : { slot }) : item));
  return reorder(next, catalog, toZone, instanceId, index);
}

// Takes a widget out of one section. Its other sections stay; with none left it is switched off.
export function remove(widgets, catalog, instanceId, zone) {
  const list = listOf(widgets);
  const placement = list.find(item => item && item.instanceId === instanceId);
  const manifest = placement ? manifestOf(catalog, placement.moduleId) : null;
  if (!placement || !manifest || placement.enabled !== true) return list;
  const current = occupiedSlots(manifest, placement).map(item => item.zone);
  if (!current.includes(zone)) return list;
  const rest = current.filter(id => id !== zone);
  return list.map(item => {
    if (item.instanceId !== instanceId) return item;
    if (!rest.length) return Object.assign({}, item, { enabled: false });
    const slot = (zoneSlots[rest[0]] || []).find(candidate => listOf(manifest.allowedSlots).includes(candidate));
    return Object.assign(withSettings(item, { _zones: rest }), slot === undefined ? {} : { slot });
  });
}

// Switches one placement on or off where it stands. One that stands nowhere (an older layout kept it
// in the left panel) goes to the first section its widget takes.
export function switchWidget(widgets, catalog, instanceId, on) {
  return listOf(widgets).map(item => {
    if (!item || item.instanceId !== instanceId) return item;
    const manifest = manifestOf(catalog, item.moduleId);
    const next = Object.assign({}, item, { enabled: on });
    if (!on || !manifest || occupiedSlots(manifest, item).length) return next;
    const zone = placeableZones(manifest)[0];
    return zone === undefined ? next : Object.assign(withSettings(next, { _zones: [zone] }), { slot: slotIn(manifest, zone) });
  });
}

// The size a widget takes when it is first dropped into a section: on the bar a reading next to
// the icon says more than the icon alone.
export const dropSize = zone => (zoneOf(zone) && zoneOf(zone).kind === 'bar' ? 'label' : 'row');

// After a drop: gives the widget the drop size in `zone` unless a size was already chosen there.
export function settle(widgets, catalog, moduleId, zone) {
  const entry = sectionEntries(widgets, catalog, zone).find(item => item.moduleId === moduleId);
  if (!entry || entry.sizeStored || !entry.sizes.length || cellSlots.includes(entry.slot)) return widgets;
  return listOf(widgets).map(item => (item.instanceId === entry.instanceId ? withSettings(item, { [`_size_${zone}`]: dropSize(zone) }) : item));
}

// Sets the size a widget takes in one section.
export function resize(widgets, catalog, instanceId, zone, size) {
  const list = listOf(widgets);
  if (!zoneOf(zone)) return list;
  const entry = sectionEntries(list, catalog, zone).find(item => item.instanceId === instanceId);
  if (!entry || !sizesForWidget(manifestOf(catalog, entry.moduleId), zone).includes(size) || (entry.size === size && entry.sizeStored)) return list;
  return list.map(item => (item.instanceId === instanceId ? withSettings(item, { [`_size_${zone}`]: size }) : item));
}
