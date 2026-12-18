// The list of saved captures and the text recognised in each. One store serves every place that
// lists or searches captures. Entries are newest first.
export const HISTORY_VERSION = 1;
export const MAX_ENTRIES = 500;
export const MAX_TEXT_LENGTH = 20000;
export const MAX_QUERY_TOKENS = 8;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const fold = value => String(value).normalize('NFKC').toLowerCase();
const fileName = path => path.slice(path.lastIndexOf('/') + 1);

function cleanEntry(input) {
  if (!isObject(input)) return null;
  const path = typeof input.path === 'string' ? input.path : '';
  if (!path.startsWith('/') || path.includes('\0') || path.length > 4096) return null;
  const time = Number(input.time);
  if (!Number.isFinite(time) || time < 0) return null;
  const size = value => Number.isInteger(value) && value > 0 && value <= 65535 ? value : 0;
  const entry = { path, time: Math.round(time), width: size(input.width), height: size(input.height) };
  // `text` is absent until recognition has run; an empty string means it ran and found nothing.
  if (typeof input.text === 'string') entry.text = input.text.slice(0, MAX_TEXT_LENGTH);
  return entry;
}

export function emptyHistory() {
  return { version: HISTORY_VERSION, entries: [] };
}

// Anything unreadable becomes an empty history; bad entries and repeated paths are dropped.
export function parseHistory(input) {
  if (!isObject(input) || input.version !== HISTORY_VERSION || !Array.isArray(input.entries)) return emptyHistory();
  const seen = new Set();
  const entries = [];
  for (const item of input.entries) {
    const entry = cleanEntry(item);
    if (!entry || seen.has(entry.path)) continue;
    seen.add(entry.path);
    entries.push(entry);
  }
  entries.sort((a, b) => b.time - a.time);
  return { version: HISTORY_VERSION, entries: entries.slice(0, MAX_ENTRIES) };
}

// A capture saved again under the same path replaces its entry and loses the old text.
export function addEntry(history, input) {
  const entry = cleanEntry(input);
  if (!entry) return history;
  const entries = [entry].concat(history.entries.filter(item => item.path !== entry.path));
  entries.sort((a, b) => b.time - a.time);
  return { version: HISTORY_VERSION, entries: entries.slice(0, MAX_ENTRIES) };
}

export function setText(history, path, text) {
  if (typeof text !== 'string' || !history.entries.some(item => item.path === path)) return history;
  return { version: HISTORY_VERSION, entries: history.entries.map(item => item.path === path
    ? Object.assign({}, item, { text: text.slice(0, MAX_TEXT_LENGTH) }) : item) };
}

export function removeEntry(history, path) {
  if (!history.entries.some(item => item.path === path)) return history;
  return { version: HISTORY_VERSION, entries: history.entries.filter(item => item.path !== path) };
}

// A probe only owns the immutable entries it started with. A file may be saved for the first
// time, or replaced under the same path, while the check is running. Never prune those entries.
export function pruneMissing(history, checked, output) {
  const rows = String(output || '').trim();
  if (!rows) return history;
  const missing = new Set();
  for (const row of rows.split('\n')) {
    if (!/^(0|[1-9]\d*)$/.test(row) || Number(row) >= checked.length) return history;
    missing.add(checked[Number(row)]);
  }
  const entries = history.entries.filter(item => !missing.has(item));
  return entries.length === history.entries.length ? history : { version: HISTORY_VERSION, entries };
}

// Captures still waiting for recognition, newest first.
export function pendingText(history) {
  return history.entries.filter(item => item.text === undefined).map(item => item.path);
}

export function queryTokens(query) {
  return fold(query || '').split(/\s+/).filter(Boolean).slice(0, MAX_QUERY_TOKENS);
}

// The words around the first place `token` occurs, on one line.
export function snippet(text, token, radius = 40) {
  const at = fold(text).indexOf(token);
  if (at < 0) return '';
  const from = Math.max(0, at - radius), to = Math.min(text.length, at + token.length + radius);
  return (from > 0 ? '…' : '') + text.slice(from, to).replace(/\s+/g, ' ').trim() + (to < text.length ? '…' : '');
}

// Every word of the query must occur in the recognised text or in the file name. An empty query
// lists everything. Results stay newest first; `match` is a piece of text around the first word,
// `radius` characters to each side.
export function searchHistory(history, query, radius = 40) {
  const tokens = queryTokens(query);
  if (!tokens.length) return history.entries.map(item => Object.assign({}, item, { match: '' }));
  const results = [];
  for (const item of history.entries) {
    const text = item.text || '';
    const haystack = fold(text) + '\n' + fold(fileName(item.path));
    if (!tokens.every(token => haystack.includes(token))) continue;
    const inText = tokens.find(token => fold(text).includes(token));
    results.push(Object.assign({}, item, { match: inText ? snippet(text, inText, radius) : '' }));
  }
  return results;
}
