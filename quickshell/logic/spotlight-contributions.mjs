// The registry sees a category while listing; only a chosen action can receive its approved field.
// Result IDs, receipt stamps and labels are UI-local and are never forwarded to an extension.
import { selectionUri } from './spotlight-providers.mjs';
import { normalizeSearchText, searchTerms } from './settings-search.mjs';

const ownerId = /^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$/;
const actionId = /^[a-z][a-z0-9-]{0,47}$/;
const reserved = value => Object.prototype.hasOwnProperty.call(Object.prototype, value);
const digest = /^[a-f0-9]{64}$/;
const control = /[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/u;
const icons = new Map([
  ['info', 'extension-symbolic.svg'], ['system-run', 'developer-board-symbolic.svg'],
  ['edit', 'controls/edit-symbolic.svg'], ['open', 'tools/folder-open-symbolic.svg'],
  ['link', 'tools/link-symbolic.svg'], ['star', 'tools/star-symbolic.svg'],
  ['code', 'tools/code-symbolic.svg'], ['copy', 'tools/pages-symbolic.svg'],
  ['tag', 'tools/tag-symbolic.svg'], ['image', 'tools/image-symbolic.svg'],
]);

function target(result) {
  const first = result?.actions?.[0];
  if (result?.category === 'app' && first?.id === 'launch-app') {
    const id = first.data?.desktopId;
    if (typeof id === 'string' && id.length <= 255 && /^[a-zA-Z0-9_][a-zA-Z0-9._+-]*\.desktop$/.test(id)
        && result.id === 'app-' + id) return { kind: 'app', desktopId: id };
  } else if (result?.category === 'file' && first?.id === 'open-file' && selectionUri(result)) {
    const path = result.preview.path;
    if (result.id === 'file-' + path && first.data?.path === path && !control.test(path)) return { kind: 'file', path };
  }
  return null;
}

function allowedFields(fields, kind) {
  // Qt ListView passes nested QVariantList values back as array-like sequences.
  return fields !== null && typeof fields === 'object' && (fields.length === 0 || (fields.length === 1 && fields[0] === (kind === 'app' ? 'desktopId' : 'path')));
}

function plainLabel(s) {
  return typeof s === 'string' && s === s.trim() && s.length > 0 && s.length <= 64 && !control.test(s) && !/[<>]/.test(s);
}

function valid(action, kind) {
  return action && typeof action.ownerId === 'string' && action.ownerId.length <= 100 && ownerId.test(action.ownerId)
    && !reserved(action.ownerId) && action.ownerId !== 'pentad' && !action.ownerId.startsWith('pentad.')
    && typeof action.actionId === 'string' && actionId.test(action.actionId) && !reserved(action.actionId)
    && typeof action.revision === 'string' && digest.test(action.revision)
    && plainLabel(action.title)
    && allowedFields(action.fields, kind);
}

// These templates contain only reviewed action metadata, not result IDs or context.
function offerTemplates(actions, kind, omitFieldRequests = false) {
  const seen = new Map();
  if (!Array.isArray(actions)) return [];
  for (const a of actions) {
    if (!valid(a, kind) || (omitFieldRequests && a.fields.length)) continue;
    const id = 'extension:' + a.ownerId + '/' + a.actionId;
    // Ambiguity must not give an owner or a duplicate implementation first-wins execution.
    if (seen.has(id)) { seen.set(id, null); continue; }
    seen.set(id, { id, ownerId: a.ownerId, ownerName: plainLabel(a.ownerName) ? a.ownerName : a.ownerId,
      actionId: a.actionId, label: a.title, shortcut: '',
      glyph: icons.get(a.icon) || 'extension-symbolic.svg', fields: Array.from(a.fields), revision: a.revision });
  }
  // Native first, then stable by fully qualified action ID; plugins cannot claim priority or shortcuts.
  return [...seen.keys()].sort().map(key => seen.get(key)).filter(Boolean);
}

function listActions(registry, kind) {
  if (typeof registry?.actionsFor !== 'function' || typeof registry?.invokeAction !== 'function') return [];
  return registry.actionsFor('spotlight.result', kind);
}

// A display-only, category-local snapshot. Never use it to authorize an invocation.
// Overlong file paths must still allow category-only offers, including when a duplicate
// requesting the path would otherwise make the action ambiguous.
export function displayCatalog(registry, kind, omitFieldRequests = false) {
  return offerTemplates(listActions(registry, kind), kind, omitFieldRequests);
}

export function rowsFor(result, { active, profileEnabled, profileRevision, registry, registryEpoch = 0, token, text, catalogFor }) {
  const t = active && target(result);
  if (!t || !Number.isInteger(token?.session) || !Number.isInteger(token?.revision)) return [];
  const stamp = JSON.stringify([token.session, token.revision, result.id]);
  const builtins = t.kind === 'app' && profileEnabled === true ? [{
    id: 'launch-profiles', label: text('Open with…'), shortcut: 'Ctrl+Shift+Enter',
    glyph: 'shield-symbolic.svg', stamp, revision: profileRevision, fields: [],
  }] : [];
  // The target length check remains per result. Selection URI validation has already
  // rejected malformed paths; category-only actions do not receive the path.
  // selectionUri already validated UTF-8 encoding. A UTF-16 code unit needs
  // at most three UTF-8 bytes (a surrogate pair needs four). Only ambiguous
  // lengths need the exact encoded byte count.
  const omitFieldRequests = t.kind === 'file' && t.path.length > 1365
    && (t.path.length > 4096 || encodeURIComponent(t.path).replace(/%[0-9a-f]{2}/gi, '.').length > 4096);
  const catalog = catalogFor ? catalogFor(t.kind, omitFieldRequests) : null;
  const templates = catalog ? catalog
    : offerTemplates(listActions(registry, t.kind), t.kind, omitFieldRequests);
  const currentStamp = JSON.stringify([token.session, token.revision, result.id, registryEpoch]);
  return builtins.concat(templates.map(a => catalog
    ? Object.assign({}, a, { fields: a.fields.slice(), stamp: currentStamp })
    : Object.assign(a, { stamp: currentStamp })));
}

// Search the displayed labels, provenance and host shortcut only. No context or execution.
export const actionFilterLimit = 128;
export function compileActionFilter(rows) {
  return rows.map(row => ({ row, text: normalizeSearchText([row.label, row.ownerId || '', row.shortcut || ''].join(' ')) }));
}
export function filterActionRows(index, query) {
  const terms = searchTerms(String(query || '').slice(0, actionFilterLimit));
  return index.filter(entry => terms.every(term => entry.text.includes(term))).map(entry => entry.row);
}
export function actionFilterSelection(rows, previousId) {
  if (!rows.length) return -1;
  return Math.max(0, rows.findIndex(row => row.id === previousId));
}

export function sameOffer(a, b) {
  return Boolean(a && b && a.id === b.id && a.stamp === b.stamp && a.revision === b.revision
    && a.label === b.label && a.glyph === b.glyph && a.ownerId === b.ownerId && a.ownerName === b.ownerName && a.actionId === b.actionId
    && a.fields?.length === b.fields?.length && a.fields?.[0] === b.fields?.[0]);
}

export function contextFor(row, result) {
  const t = target(result);
  if (!t || !row?.ownerId || !allowedFields(row.fields, t.kind)) return null;
  return row.fields.length ? t : { kind: t.kind };
}

// A controller's confirm button targets the visible picker, never the default app behind it.
export function confirmGamepadChoice(host) {
  if (!host.visible || host.pending) return false;
  if (host.page === 'actions') return host.chooseMenuAction(host.actions[host.actionIndex]);
  if (host.page === 'launch-profiles') {
    if (host.launchProfilesLoading) return false;
    return host.actionIndex === host.launchRows.length ? host.launchProfileSettings()
      : host.chooseLaunchProfile(host.launchRows[host.actionIndex]?.id);
  }
  return host.page === 'results' || host.page === 'details' ? host.activate() : false;
}
