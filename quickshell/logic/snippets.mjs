// Text snippets: a short keyword such as `;mail` stands for a longer text. This module holds the
// `snippets` config document, the rules a new snippet has to meet and the rows Spotlight shows.
// tools/pentad_snippets.py expands them while typing; services/Snippets.qml runs it.
// Qt-free; English source text, translated by the caller.
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`.
import { utf8Length } from './tool-catalog.mjs';

export const SCHEMA_VERSION = 1;
export const MAX_SNIPPETS = 200;
export const MIN_KEYWORD = 2;
export const MAX_KEYWORD = 32;
// One message to an app carries at most 4000 bytes.
export const MAX_TEXT_BYTES = 4000;

export const defaults = Object.freeze({ schemaVersion: SCHEMA_VERSION, enabled: true, items: Object.freeze([]) });

const isLetterOrDigit = character => /[0-9]/.test(character) || character.toLowerCase() !== character.toUpperCase();

// The text on one line, for a list.
export function oneLine(text, limit) {
  const line = String(text).replace(/\s+/g, ' ').trim();
  return line.length > limit ? line.slice(0, limit - 1).trim() + '…' : line;
}

export function normalText(value) {
  return typeof value === 'string' ? value.replace(/\r\n?/g, '\n').replace(/\u0000/g, '') : '';
}

// Why this keyword and text cannot be saved at `index` (-1 for a new snippet), or ''.
export function problem(items, index, keyword, text) {
  if (typeof keyword !== 'string' || keyword.length < MIN_KEYWORD) return 'short';
  if (keyword.length > MAX_KEYWORD) return 'long';
  if (/[\s\u0000-\u001f\u007f]/.test(keyword)) return 'space';
  // A keyword that is an ordinary word would fire in the middle of a sentence.
  if (isLetterOrDigit(keyword.charAt(0))) return 'sign';
  // It expands with its last letter, so `;ma` would always win over `;mail`.
  for (let i = 0; i < items.length; i++) {
    if (i === index) continue;
    const other = items[i].keyword;
    if (other === keyword) return 'taken';
    if (other.indexOf(keyword) === 0 || keyword.indexOf(other) === 0) return 'overlap';
  }
  const clean = normalText(text);
  if (!clean.trim()) return 'empty';
  if (utf8Length(clean) > MAX_TEXT_BYTES) return 'text-long';
  if (index < 0 && items.length >= MAX_SNIPPETS) return 'full';
  return '';
}

// { schemaVersion: 1, enabled, items: [{ keyword, text }] }.
export function parseSnippets(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Snippets must be an object');
  if (input.schemaVersion !== undefined && input.schemaVersion !== SCHEMA_VERSION) throw new Error('Unsupported snippets version');
  if (input.enabled !== undefined && typeof input.enabled !== 'boolean') throw new Error('Invalid snippets switch');
  const list = input.items === undefined ? [] : input.items;
  if (!Array.isArray(list) || list.length > MAX_SNIPPETS) throw new Error('Invalid snippets');
  const items = [];
  for (const item of list) {
    // The keyword and text themselves are private, so an error names only the reason.
    const reason = item && typeof item === 'object' ? problem(items, -1, item.keyword, item.text) : 'item';
    if (reason) throw new Error('Invalid snippet: ' + reason);
    items.push({ keyword: item.keyword, text: normalText(item.text) });
  }
  return { schemaVersion: SCHEMA_VERSION, enabled: input.enabled !== false, items: items };
}

export function itemsOf(doc) {
  return doc && Array.isArray(doc.items) ? doc.items : [];
}

// A new document with the snippet at `index` replaced, or added when `index` is -1. Kept in keyword order.
export function withSnippet(doc, index, keyword, text) {
  const items = itemsOf(doc).slice();
  const reason = problem(items, index, keyword, text);
  if (reason) throw new Error(reason);
  const item = { keyword: keyword, text: normalText(text) };
  if (index >= 0 && index < items.length) items[index] = item;
  else items.push(item);
  items.sort(function(a, b) { return a.keyword < b.keyword ? -1 : a.keyword > b.keyword ? 1 : 0; });
  return { schemaVersion: SCHEMA_VERSION, enabled: !doc || doc.enabled !== false, items: items };
}

export function withoutSnippet(doc, index) {
  return { schemaVersion: SCHEMA_VERSION, enabled: !doc || doc.enabled !== false,
    items: itemsOf(doc).filter(function(_, at) { return at !== index; }) };
}

// What the reader is told about a `problem`.
export function problemText(reason) {
  switch (reason) {
    case '': return '';
    case 'short': return 'The keyword needs at least 2 characters.';
    case 'long': return 'The keyword can have up to 32 characters.';
    case 'space': return 'Enter a keyword without spaces.';
    case 'sign': return 'Start the keyword with a sign, such as ;mail.';
    case 'taken': return 'Another snippet has this keyword.';
    case 'overlap': return 'Another keyword starts the same way, so only one of them could expand. Choose a different keyword.';
    case 'empty': return 'Enter the text to insert.';
    case 'text-long': return 'The text can have up to 4000 characters, fewer with accents or emoji.';
    case 'full': return 'Remove a snippet before adding another.';
    default: return 'Could not save the snippet.';
  }
}

// Rows for Spotlight's snippet source (spotlight-sources.mjs): found by keyword or text. Enter pastes
// into the window in use where the desktop allows it, and copies elsewhere.
export function spotlightItems(doc, pastes) {
  return itemsOf(doc).map(function(item) {
    const paste = { label: 'Paste', kind: 'snippet', paste: true, text: item.text };
    const copy = { label: 'Copy', kind: 'snippet', paste: false, text: item.text };
    return { id: 'snippet-' + item.keyword, title: item.keyword, subtitle: oneLine(item.text, 120), content: item.text,
      icon: '', image: '', keywords: [], actions: pastes ? [paste, copy] : [copy] };
  });
}
