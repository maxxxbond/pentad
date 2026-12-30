// Public catalog contract. Qt-free; keep entry validation aligned with pentad_catalog.py.
import { defaults, parseDocument } from './config.mjs';
import { validateManifest } from './plugin-manifest.mjs';
import { isLanguageCode } from './i18n.mjs';

export const maxBytes = 512 * 1024;
export const kinds = Object.freeze(['widget', 'adapter', 'theme', 'translation']);
const entryKeys = Object.freeze(['id', 'kind', 'name', 'summary', 'author', 'url', 'path', 'commit', 'license', 'minPentad', 'spotlight', 'icon']);
export const filters = Object.freeze([
  { id: 'all', label: 'All' }, { id: 'widget', label: 'Widgets' },
  { id: 'adapter', label: 'Games' }, { id: 'spotlight', label: 'Spotlight' },
  { id: 'theme', label: 'Themes' }, { id: 'translation', label: 'Translations' },
]);
const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
function clean(value, limit) {
  if (typeof value !== 'string' || value.trim() !== value || !value.length || value.length > limit
      || /[\x00-\x1f\x7f-\x9f<>\u202a-\u202e\u2066-\u2069]/.test(value)) return false;
  try { encodeURIComponent(value); return true; } catch (_) { return false; }
}
export const validPath = value => value === '' || typeof value === 'string' && value.length <= 240
  && value.split('/').every(part => /^[A-Za-z0-9._-]+$/.test(part) && !['.', '..', '.git'].includes(part));
export const validRepository = value => typeof value === 'string' && value.length <= 500
  && /^https:\/\/[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\/[A-Za-z0-9._-]+(?:\/[A-Za-z0-9._-]+)*$/.test(value)
  && !value.split('/').slice(3).some(part => part === '.' || part === '..');

export function validEntry(entry, { allowPlaceholder = false } = {}) {
  if (!object(entry) || Object.keys(entry).some(key => !entryKeys.includes(key))) return false;
  return clean(entry.id, 100) && (entry.kind === 'translation' ? isLanguageCode(entry.id) : /^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$/.test(entry.id))
    && kinds.includes(entry.kind) && clean(entry.name, 64) && clean(entry.summary, 180)
    && clean(entry.author, 80) && validRepository(entry.url) && validPath(entry.path)
    && typeof entry.commit === 'string' && /^[a-f0-9]{40}$/.test(entry.commit)
    && (allowPlaceholder || entry.commit !== '0'.repeat(40))
    && typeof entry.license === 'string' && /^[A-Za-z0-9][A-Za-z0-9.+-]{0,79}$/.test(entry.license)
    && (entry.minPentad === undefined || typeof entry.minPentad === 'string' && entry.minPentad.length <= 32 && /^\d+\.\d+\.\d+$/.test(entry.minPentad))
    && typeof entry.spotlight === 'boolean' && (!entry.spotlight || entry.kind === 'widget')
    && (entry.icon === undefined || typeof entry.icon === 'string' && /^[a-z0-9-]{1,64}$/.test(entry.icon));
}

// Installed rows carry local state and theme data alongside their original index metadata.
export function entryMetadata(value) {
  const entry = {};
  for (const key of entryKeys) if (Object.prototype.hasOwnProperty.call(value, key)) entry[key] = value[key];
  return entry;
}

export function parseIndex(text, options) {
  if (typeof text !== 'string' || text.length > maxBytes) return { ok: false, entries: [], reason: 'too-large' };
  let value;
  try {
    if (unescape(encodeURIComponent(text)).length > maxBytes) return { ok: false, entries: [], reason: 'too-large' };
    value = JSON.parse(text);
  } catch (_) { return { ok: false, entries: [], reason: 'invalid' }; }
  if (!object(value) || Object.keys(value).some(key => !['schemaVersion', 'entries'].includes(key))
      || value.schemaVersion !== 1 || !Array.isArray(value.entries) || value.entries.length > 1000)
    return { ok: false, entries: [], reason: 'unsupported' };
  const seen = new Set();
  const entries = value.entries.filter(entry => {
    if (!validEntry(entry, options) || seen.has(entry.id)) return false;
    seen.add(entry.id);
    return true;
  });
  if (value.entries.length && !entries.length) return { ok: false, entries: [], reason: 'invalid' };
  return { ok: true, entries, dropped: value.entries.length - entries.length };
}

export function matching(entries, query, filter) {
  const words = String(query || '').trim().toLowerCase().split(/\s+/).filter(Boolean);
  return entries.filter(entry => (filter === 'all' || (filter === 'spotlight' ? entry.spotlight : entry.kind === filter))
    && words.every(word => [entry.name, entry.author, entry.summary].join(' ').toLowerCase().includes(word)));
}
export function entryState(entry, installed) {
  const current = installed.find(item => item.id === entry.id && item.kind === entry.kind);
  return !current ? 'Get' : current.commit === entry.commit ? 'Installed' : 'Update';
}

export const lookKeys = Object.freeze(['appearance', 'accent', 'palette', 'fontFamily', 'motionStyle']);
export function themeLook(value, current = defaults.theme, fonts = []) {
  if (!object(value) || value.schemaVersion !== 1 || !clean(value.id, 100) || !clean(value.name, 64)
      || !/^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$/.test(value.id)
      || Object.keys(value).some(key => !['schemaVersion', 'id', 'name', 'theme'].includes(key))
      || !object(value.theme) || !Object.keys(value.theme).length
      || Object.keys(value.theme).some(key => !lookKeys.includes(key))) return { ok: false };
  const look = Object.assign({}, value.theme);
  if (look.fontFamily !== undefined && (typeof look.fontFamily !== 'string' || !look.fontFamily.trim()
      || look.fontFamily.length > 100 || /[\x00-\x1f\x7f;{}<>"'\\():]/.test(look.fontFamily))) return { ok: false };
  if (look.fontFamily !== undefined && !fonts.includes(look.fontFamily)) delete look.fontFamily;
  const next = Object.assign({}, current, look);
  if (look.accent !== undefined) next.ownAccent = look.accent;
  const checked = parseDocument('theme', JSON.stringify(next));
  return checked.ok ? { ok: true, look, value: checked.value } : { ok: false };
}

// Only the downloaded manifest supplies permissions. Values are rendered as plain text.
export function widgetPermissions(manifest) {
  if (!validateManifest(manifest).ok) return null;
  return [{ source: 'Widgets run as code with your user rights. They are not sandboxed.' }]
    .concat((manifest.capabilities || []).map(name => ({ source: 'Capability: {name}', name })))
    .concat(Object.keys(manifest.credentials || {}).map(name => ({ source: 'Credential: {name}', name })))
    .concat((manifest.requires || []).map(item => ({ source: 'Program: {name}', name: item.command })));
}

const icons = Object.freeze({ extension: 'extension-symbolic.svg', games: 'devices/sports-esports-symbolic.svg',
  palette: 'tools/palette-symbolic.svg', translate: 'translate-symbolic.svg', download: 'activity/download-symbolic.svg' });
export function iconUrl(entry, base) {
  const fallback = { widget: 'extension', adapter: 'games', theme: 'palette', translation: 'translate' }[entry.kind];
  return String(base) + (icons[entry.icon] || icons[fallback] || icons.extension);
}
export function reasonText(reason) {
  return {
    'no-git': 'Installing from a link needs git.',
    offline: 'Could not reach the server.',
    'invalid-commit': 'This entry needs a reviewed commit. Try again after the catalog is updated.',
    'invalid-entry': 'This entry needs a reviewed commit. Try again after the catalog is updated.',
    'wrong-id': 'The downloaded package does not match this entry.',
    'commit-unavailable': 'The reviewed commit could not be downloaded.',
    'consent-changed': 'The package changed. Review its permissions again.',
    'exists-local': 'A file you added or edited uses this name. It has been kept.',
    'invalid-manifest': 'The widget\'s manifest is not valid.',
    'invalid-theme': 'Could not apply this theme. Its settings are not supported.',
    'invalid-translation': 'Could not install this translation. Its messages are not valid.',
    symlink: 'The package contains links to other files.',
    'too-large': 'The package is too large.',
    'needs-newer': 'This package needs a newer Pentad version.',
    unavailable: 'Unavailable in safe mode',
    'catalog-update': 'Update this package from Catalog.',
    canceled: 'Canceled',
    conflict: 'Settings changed. Try again.',
  }[reason] || 'Could not install. Try again.';
}
