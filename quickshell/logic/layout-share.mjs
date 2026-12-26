// A layout to share: which widgets stand in which section, their sizes and frames,
// optionally their settings, and where to install the widgets that do not ship with Pentad. It is
// the file `pentad-layout.json`, found in a git repository by Settings → Widgets → From a link, or
// written and read by `pentad layout export` and `pentad layout import`.
// Pure: no QML, no config access.

import { applyOperations } from './layout-ops.mjs';
import { applyPreset } from './layout-presets.mjs';
import { sectionEntries } from './layout-edit.mjs';
import { backgrounds, frameLimits, openZoneIds } from './pentads.mjs';

export const fileName = 'pentad-layout.json';
export const format = 'pentad-layout';
export const version = 1;
const nameLimit = 48;
const perSection = 9;
const idPattern = /^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$/;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const listOf = value => (Array.isArray(value) ? value : []);
const manifestOf = (catalog, moduleId) => (isObject(catalog) && isObject(catalog[moduleId]) && isObject(catalog[moduleId].manifest) ? catalog[moduleId].manifest : null);
const scalar = value => typeof value === 'string' || typeof value === 'boolean' || (typeof value === 'number' && Number.isFinite(value));
const httpsLink = value => typeof value === 'string' && value.length <= 512 && /^https:\/\/[^\s/?#]+\.[^\s/?#]+\/\S+$/.test(value);

// A setting that may hold something private stays home: a credential, a secret reference, or a key
// named like a password or token. A location is the user's to share, so `withSettings` is opt-in.
const privateSetting = (manifest, key, value) => (isObject(manifest.credentials) && Object.prototype.hasOwnProperty.call(manifest.credentials, key))
  || (typeof value === 'string' && /^secret:\/\//.test(value)) || /(?:password|secret|token|credential|api[-_]?key)/i.test(key);

// The file for the current layout. `installed` is the list of widgets installed from a link
// (services.plugins.sources: { id, url, ref, path }), which become the file's sources.
export function exportLayout(layout, catalog, installed, options) {
  const settingsToo = !!(options && options.withSettings);
  const name = options && typeof options.name === 'string' && options.name.trim() ? options.name.trim().slice(0, nameLimit) : 'My layout';
  const widgets = listOf(layout && layout.widgets);
  const result = { format: format, version: version, name: name, zones: {}, sources: {} };
  const used = new Set();
  for (const zone of openZoneIds) {
    result.zones[zone] = [];
    for (const entry of sectionEntries(widgets, catalog, zone)) {
      const manifest = manifestOf(catalog, entry.moduleId);
      // A sidebar tool lives in the tools sheet, not in a section: it travels with the user, not the layout.
      if (!manifest || manifest.tool) continue;
      const placement = widgets.find(item => item.instanceId === entry.instanceId);
      const stored = placement && isObject(placement.settings) ? placement.settings : {};
      const item = { moduleId: entry.moduleId };
      if (entry.sizeStored) item.size = entry.size;
      const frame = {};
      if (stored._margin !== undefined) frame.margin = stored._margin;
      if (stored._padding !== undefined) frame.padding = stored._padding;
      if (stored._bg !== undefined) frame.background = stored._bg;
      if (Object.keys(frame).length) item.frame = frame;
      if (settingsToo) {
        const own = {};
        for (const field of listOf(manifest.settingsFields)) {
          if (!isObject(field) || stored[field.key] === undefined || privateSetting(manifest, field.key, stored[field.key])) continue;
          own[field.key] = stored[field.key];
        }
        if (Object.keys(own).length) item.settings = own;
      }
      result.zones[zone].push(item);
      used.add(entry.moduleId);
    }
  }
  for (const source of listOf(installed)) {
    if (!isObject(source) || !used.has(source.id) || !httpsLink(source.url)) continue;
    const where = { url: source.url };
    if (typeof source.path === 'string' && source.path) where.path = source.path;
    if (typeof source.ref === 'string' && source.ref) where.ref = source.ref;
    result.sources[source.id] = where;
  }
  return result;
}

// Checks a shared layout: { ok, layout } with only the keys Pentad reads, or { ok: false, errors }.
export function parseLayout(value) {
  const errors = [];
  if (!isObject(value)) return { ok: false, errors: ['a layout file is a JSON object'] };
  if (value.format !== format) errors.push(`format must be "${format}"`);
  if (value.version !== version) errors.push(`version must be ${version}`);
  const name = typeof value.name === 'string' ? value.name.trim() : '';
  if (!name || name.length > nameLimit) errors.push(`name must be 1 to ${nameLimit} characters`);
  if (!isObject(value.zones)) errors.push('zones must be an object of sections');
  const zones = {};
  const seen = new Set();
  for (const zone of openZoneIds) {
    const items = isObject(value.zones) && value.zones[zone] !== undefined ? value.zones[zone] : [];
    if (!Array.isArray(items) || items.length > perSection) { errors.push(`zones.${zone} must be a list of up to ${perSection} widgets`); continue; }
    zones[zone] = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const where = `zones.${zone}[${i}]`;
      if (!isObject(item) || typeof item.moduleId !== 'string' || !idPattern.test(item.moduleId)) { errors.push(`${where}.moduleId is not a widget id`); continue; }
      const clean = { moduleId: item.moduleId };
      if (item.size !== undefined) {
        if (typeof item.size !== 'string') errors.push(`${where}.size must be text`);
        else clean.size = item.size;
      }
      if (item.frame !== undefined) {
        const frame = isObject(item.frame) ? item.frame : null;
        const step = (limit, n) => Number.isInteger(n) && n >= limit.min && n <= limit.max && (n - limit.min) % limit.step === 0;
        if (!frame || (frame.margin !== undefined && !step(frameLimits.margin, frame.margin)) || (frame.padding !== undefined && !step(frameLimits.padding, frame.padding))
          || (frame.background !== undefined && !backgrounds.includes(frame.background))) errors.push(`${where}.frame has a value Pentad does not draw`);
        else {
          const kept = {};
          for (const key of ['margin', 'padding', 'background']) if (frame[key] !== undefined) kept[key] = frame[key];
          if (Object.keys(kept).length) clean.frame = kept;
        }
      }
      if (item.settings !== undefined) {
        if (!isObject(item.settings) || Object.keys(item.settings).some(key => key.charAt(0) === '_' || !scalar(item.settings[key]))) errors.push(`${where}.settings must hold plain values`);
        else clean.settings = Object.assign({}, item.settings);
      }
      zones[zone].push(clean);
      seen.add(item.moduleId);
    }
  }
  const sources = {};
  if (value.sources !== undefined && !isObject(value.sources)) errors.push('sources must be an object');
  for (const id of Object.keys(isObject(value.sources) ? value.sources : {})) {
    const source = value.sources[id];
    if (!idPattern.test(id) || !isObject(source) || !httpsLink(source.url)) { errors.push(`sources.${id} needs an https link`); continue; }
    if (!seen.has(id)) continue;
    const where = { url: source.url };
    if (typeof source.path === 'string' && source.path && !source.path.split('/').includes('..') && source.path.charAt(0) !== '/') where.path = source.path;
    if (typeof source.ref === 'string' && source.ref) where.ref = source.ref;
    sources[id] = where;
  }
  if (errors.length) return { ok: false, errors: errors };
  return { ok: true, layout: { format: format, version: version, name: name, zones: zones, sources: sources } };
}

// The widgets the layout names that are not installed: [{ moduleId, source }] with source null when
// the file does not say where it comes from.
export function missingWidgets(shared, catalog) {
  const result = [];
  const seen = new Set();
  for (const zone of openZoneIds) {
    for (const item of listOf(shared && shared.zones ? shared.zones[zone] : [])) {
      if (seen.has(item.moduleId) || manifestOf(catalog, item.moduleId)) continue;
      seen.add(item.moduleId);
      result.push({ moduleId: item.moduleId, source: shared.sources && shared.sources[item.moduleId] ? shared.sources[item.moduleId] : null });
    }
  }
  return result;
}

// The widgets list with the shared layout in place, like applying a preset: widgets it does not
// name leave their sections, the named ones take their places in order, with their sizes, frames
// and shared settings. Widgets that are not installed are skipped: { ok, widgets, skipped }.
export function applyLayout(widgets, catalog, shared) {
  const preset = { id: 'saved-shared', name: shared.name, zones: {} };
  for (const zone of openZoneIds) preset.zones[zone] = listOf(shared.zones[zone]).filter(item => manifestOf(catalog, item.moduleId))
    .map(item => (item.size ? { moduleId: item.moduleId, size: item.size } : { moduleId: item.moduleId }));
  let list = applyPreset(listOf(widgets), catalog, preset.id, [preset]);
  const operations = [];
  for (const zone of openZoneIds) {
    const entries = sectionEntries(list, catalog, zone);
    for (const item of listOf(shared.zones[zone])) {
      const entry = entries.find(found => found.moduleId === item.moduleId);
      if (!entry) continue;
      if (item.frame) operations.push(Object.assign({ op: 'frame', widget: entry.instanceId }, item.frame));
      for (const key of Object.keys(item.settings || {})) operations.push({ op: 'set', widget: entry.instanceId, key: key, value: item.settings[key] });
    }
  }
  // A frame or setting the widget refuses leaves that one value out, not the whole layout.
  for (const operation of operations) {
    const result = applyOperations(list, catalog, [operation]);
    if (result.ok) list = result.widgets;
  }
  return { ok: true, widgets: list, skipped: missingWidgets(shared, catalog).map(item => item.moduleId) };
}
