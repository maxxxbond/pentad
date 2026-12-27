// The `changes` state document: a bounded journal of every saved settings change, whoever made it
// (the Settings window, a widget, the assistant, an undo). Each entry keeps the old and new value of
// every top-level key of one document that changed, so any entry can be rolled back later, alone or
// together with the rest of a conversation. Pure rules; services/ChangeJournal.qml stores them.

// The documents whose changes are recorded. `models` (provider references), `session`, the plugin
// state and the state documents are left out: they are not settings a person turns back.
export const journaledDocuments = Object.freeze(['theme', 'layout', 'interface', 'spotlight', 'screenshots',
  'wallpaper', 'displays', 'input', 'calendars', 'hotkeys']);
export const sources = Object.freeze(['settings', 'assistant', 'undo', 'other']);
export const changesDefaults = Object.freeze({ schemaVersion: 1, entries: Object.freeze([]) });

export const MAX_ENTRIES = 300;
// The whole document stays well under the file helper's 1 MiB limit.
export const MAX_BYTES = 512 * 1024;
// One value larger than this is not kept; its entry stays listed but cannot be rolled back.
export const MAX_VALUE_BYTES = 64 * 1024;
// Saves of the same keys by the same source this close together are one change (a slider drag).
export const COALESCE_MS = 3000;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const own = (value, key) => isObject(value) && Object.prototype.hasOwnProperty.call(value, key);
const idPattern = /^[a-z0-9-]{1,40}$/;
const keyPattern = /^[A-Za-z0-9_-]{1,64}$/;
const json = value => JSON.stringify(value);
const sizeOf = value => value === undefined ? 0 : json(value).length;

export function sameValue(a, b) {
  return json(a) === json(b);
}

// Top-level keys of one document whose value differs. A key missing on one side has `had: false`.
export function diffDocuments(before, after) {
  const a = isObject(before) ? before : {};
  const b = isObject(after) ? after : {};
  const keys = Array.from(new Set(Object.keys(a).concat(Object.keys(b)))).sort();
  const changes = [];
  for (const key of keys) {
    if (!keyPattern.test(key) || key === 'schemaVersion') continue;
    const hadBefore = own(a, key);
    const hasAfter = own(b, key);
    if (hadBefore && hasAfter && sameValue(a[key], b[key])) continue;
    const change = { key };
    if (hadBefore) change.before = a[key]; else change.had = false;
    if (hasAfter) change.after = b[key]; else change.removed = true;
    if (sizeOf(change.before) > MAX_VALUE_BYTES || sizeOf(change.after) > MAX_VALUE_BYTES) {
      delete change.before;
      delete change.after;
      change.tooLarge = true;
    }
    changes.push(change);
  }
  return changes;
}

function trimmedLabel(value) {
  return typeof value === 'string' ? value.replace(/[\x00-\x1f\x7f]/g, ' ').trim().slice(0, 160) : '';
}

// Adds a save to the journal. meta: { source, conversation, label }. Returns { journal, entry }
// (entry null when nothing changed).
export function recordSave(journal, document, before, after, meta, now) {
  const current = parseChanges(journal);
  if (!journaledDocuments.includes(document)) return { journal: current, entry: null };
  const changes = diffDocuments(before, after);
  if (!changes.length) return { journal: current, entry: null };
  const info = isObject(meta) ? meta : {};
  const source = sources.includes(info.source) ? info.source : 'settings';
  const conversation = typeof info.conversation === 'string' && idPattern.test(info.conversation) ? info.conversation : '';
  // Explicit Settings visits only: never infer a session from timing or document.
  const session = source === 'settings' && info.source === 'settings' && !conversation
    && typeof info.session === 'string' && idPattern.test(info.session)
    && Number.isSafeInteger(info.sessionOrdinal) && info.sessionOrdinal > 0 ? info.session : '';
  const sessionLabel = session ? trimmedLabel(info.sessionLabel) : '';
  const at = Number.isFinite(now) ? Math.round(now) : 0;
  const entries = current.entries.slice();
  const last = entries[entries.length - 1];
  const keys = changes.map(change => change.key).join(',');
  if (!session && source !== 'assistant' && source !== 'undo' && last && !last.session && !last.undone && last.document === document && last.source === source && (last.conversation || '') === conversation
      && at - last.at >= 0 && at - last.at <= COALESCE_MS && last.changes.map(change => change.key).join(',') === keys
      && !last.changes.some(change => change.tooLarge) && !changes.some(change => change.tooLarge)) {
    // Keep the first "before", take the newest "after".
    const merged = Object.assign({}, last, { at, changes: last.changes.map((change, index) => {
      const next = Object.assign({}, change);
      delete next.after; delete next.removed;
      if (own(changes[index], 'after')) next.after = changes[index].after; else next.removed = true;
      return next;
    }) });
    // Keep evidence of an intervening edit even when a slider returns to its
    // starting value: an older explicit session must not overwrite that later edit.
    const protectsSession = entries.some(entry => entry.session && entry.document === document
      && entry.changes.some(change => changes.some(next => next.key === change.key)));
    if (!protectsSession && merged.changes.every(change => own(change, 'before') && own(change, 'after') && sameValue(change.before, change.after))) entries.pop();
    else entries[entries.length - 1] = merged;
    return { journal: bounded(Object.assign({}, current, { entries })), entry: merged };
  }
  const taken = new Set(entries.map(item => item.id));
  let serial = entries.length;
  while (taken.has(`c${at.toString(36)}-${serial.toString(36)}`)) serial++;
  const entry = { id: `c${at.toString(36)}-${serial.toString(36)}`, at, source, document, changes };
  if (conversation) entry.conversation = conversation;
  if (session) {
    entry.session = session;
    entry.sessionOrdinal = info.sessionOrdinal;
    if (sessionLabel) entry.sessionLabel = sessionLabel;
  }
  if (source === 'assistant' && typeof info.card === 'string' && idPattern.test(info.card)) entry.card = info.card;
  const label = trimmedLabel(info.label);
  if (label) entry.label = label;
  entries.push(entry);
  return { journal: bounded(Object.assign({}, current, { entries })), entry };
}

// Drops the oldest entries past the count and size limits.
function bounded(journal) {
  let entries = journal.entries.slice(-MAX_ENTRIES);
  while (entries.length > 1 && json(entries).length > MAX_BYTES) entries = entries.slice(1);
  return Object.assign({}, journal, { entries });
}

// Rolls entries back, newest first. Returns { writes: { document: value }, undone: [ids],
// conflicts: [{ id, document, key }], skipped: [ids] }. A key someone changed again since the entry
// is a conflict and stays as it is, unless `force`; the other keys of that entry still roll back.
export function undoPlan(journal, ids, documents, options) {
  const current = parseChanges(journal);
  const wanted = new Set(Array.isArray(ids) ? ids : []);
  const force = isObject(options) && options.force === true;
  const writes = {};
  const undone = [];
  const conflicts = [];
  const skipped = [];
  const partial = [];
  const entries = current.entries.filter(entry => wanted.has(entry.id)).reverse().sort((a, b) => b.at - a.at);
  for (const entry of entries) {
    if (entry.undone || entry.changes.some(change => change.tooLarge)) { skipped.push(entry.id); continue; }
    const base = own(writes, entry.document) ? writes[entry.document]
      : isObject(documents) && isObject(documents[entry.document]) ? documents[entry.document] : {};
    const next = Object.assign({}, base);
    let applied = 0;
    for (const change of entry.changes) {
      const now = own(next, change.key) ? next[change.key] : undefined;
      const expected = change.removed ? undefined : change.after;
      if (!force && !sameValue(now, expected)) {
        conflicts.push({ id: entry.id, document: entry.document, key: change.key });
        continue;
      }
      if (change.had === false) delete next[change.key];
      else next[change.key] = change.before;
      applied++;
    }
    if (applied) {
      writes[entry.document] = next;
      if (applied < entry.changes.length) partial.push(entry.id);
      undone.push(entry.id);
    } else skipped.push(entry.id);
  }
  return { writes, undone, conflicts, skipped, partial };
}

export function markUndone(journal, ids, now) {
  const current = parseChanges(journal);
  const marked = new Set(ids);
  return Object.assign({}, current, { entries: current.entries.map(entry =>
    marked.has(entry.id) ? Object.assign({}, entry, { undone: Number.isFinite(now) ? Math.round(now) : 0 }) : entry) });
}

// Entries of one conversation that can still be rolled back, newest first.
export function conversationEntries(journal, conversation) {
  return parseChanges(journal).entries
    .filter(entry => entry.conversation === conversation && !entry.undone)
    .sort((a, b) => b.at - a.at);
}

// The newest entries for a history list, newest first.
export function recentEntries(journal, limit) {
  const count = Number.isInteger(limit) && limit > 0 ? limit : 50;
  return parseChanges(journal).entries.slice(-count).reverse();
}

function validChange(change) {
  if (!isObject(change) || typeof change.key !== 'string' || !keyPattern.test(change.key)) return false;
  if (change.tooLarge === true) return true;
  if (change.had === false && own(change, 'before')) return false;
  if (change.had !== false && !own(change, 'before')) return false;
  if (change.removed === true && own(change, 'after')) return false;
  if (change.removed !== true && !own(change, 'after')) return false;
  return true;
}

// Reads a stored journal; entries that do not fit the shape are dropped one by one.
export function parseChanges(input) {
  if (!isObject(input) || input.schemaVersion !== 1 || !Array.isArray(input.entries)) return { schemaVersion: 1, entries: [] };
  const entries = input.entries.filter(entry => isObject(entry) && typeof entry.id === 'string' && idPattern.test(entry.id)
    && Number.isFinite(entry.at) && journaledDocuments.includes(entry.document) && sources.includes(entry.source)
    && Array.isArray(entry.changes) && entry.changes.length > 0 && entry.changes.every(validChange)
    && (entry.conversation === undefined || typeof entry.conversation === 'string' && idPattern.test(entry.conversation))
    && (entry.card === undefined || typeof entry.card === 'string' && idPattern.test(entry.card))
    && (entry.session === undefined || entry.source === 'settings' && !entry.conversation
      && typeof entry.session === 'string' && idPattern.test(entry.session)
      && Number.isSafeInteger(entry.sessionOrdinal) && entry.sessionOrdinal > 0)
    && (entry.sessionLabel === undefined || typeof entry.sessionLabel === 'string')
    && (entry.label === undefined || typeof entry.label === 'string')
    && (entry.undone === undefined || Number.isFinite(entry.undone)));
  return bounded({ schemaVersion: 1, entries });
}

// Exact, all-or-nothing preflight of a settings visit. This does not write anything.
// Every expected value must match; intervening saves of even the same value invalidate
// the older session. A truncated or partly undone visit is not a complete rollback.
export function sessionPlan(journal, ids, sessionId, documents) {
  const fail = (reason, conflicts = []) => ({ ok: false, reason, conflicts, entries: [], ids: [], steps: [] });
  if (!sessionId || !Array.isArray(ids) || !ids.length || new Set(ids).size !== ids.length)
    return fail('unavailable');
  const current = parseChanges(journal);
  if (!journal || !Array.isArray(journal.entries) || journal.entries.length !== current.entries.length)
    return fail('unavailable');
  const members = current.entries.filter(entry => entry.session === sessionId);
  if (members.length !== ids.length || members.some((entry, index) =>
    !ids.includes(entry.id) || entry.sessionOrdinal !== index + 1 || entry.undone !== undefined
    || entry.changes.some(change => change.tooLarge))) return fail('unavailable');
  const selected = new Set(ids);
  if (current.entries.some((entry, index) => current.entries.findIndex(other => other.id === entry.id) !== index))
    return fail('unavailable');
  for (const entry of members) {
    const later = current.entries.slice(current.entries.indexOf(entry) + 1)
      .find(other => !selected.has(other.id) && other.document === entry.document
        && other.changes.some(change => entry.changes.some(prior => prior.key === change.key)));
    if (later) return fail('conflict', [{ id: entry.id, document: entry.document, later: later.id }]);
  }
  const copies = {};
  const steps = [];
  for (const entry of members.slice().reverse()) {
    const before = own(copies, entry.document) ? copies[entry.document] : documents && documents[entry.document];
    if (!isObject(before)) return fail('unavailable');
    const after = Object.assign({}, before);
    for (const change of entry.changes) {
      const expected = change.removed ? undefined : change.after;
      if (!sameValue(own(after, change.key) ? after[change.key] : undefined, expected))
        return fail('conflict', [{ id: entry.id, document: entry.document, key: change.key }]);
      if (change.had === false) delete after[change.key];
      else after[change.key] = change.before;
    }
    copies[entry.document] = after;
    steps.push({ id: entry.id, document: entry.document, before, after });
  }
  return { ok: true, reason: '', sessionId, entries: members.slice().reverse(), ids: members.map(entry => entry.id), steps, conflicts: [] };
}
