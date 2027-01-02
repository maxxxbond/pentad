import { presentationDefaults, parsePresentation } from './spotlight-layout.mjs';
import { parseSavedActions } from './spotlight-saved-actions.mjs';
import { fileUri } from './local-file-uri.mjs';
import { usageRanking } from './spotlight-dispatch.mjs';
import { aliasMatches, parseAppAliases, parseLaunchAliases } from './spotlight-personalization.mjs';
import { detectIntent } from './spotlight-intent.mjs';
import { parseFileQuery, filterMenu, assistantText, filterSuggestionEntries } from './spotlight-filters.mjs';

const MAX_QUERY = 256;
const MAX_APPS = 2000;
const MAX_CLIPS = 1000;
const MAX_RESULTS = 60;
const MAX_EMOJI_RECORDS = 30000;
export const supportedEmojiLanguages = Object.freeze(['bn', 'da', 'de', 'en', 'en-gb', 'es', 'es-mx', 'et', 'fi', 'fr', 'hi', 'hu', 'it', 'ja', 'ko', 'lt', 'ms', 'nb', 'nl', 'pl', 'pt', 'ru', 'sv', 'th', 'uk', 'vi', 'zh', 'zh-hant']);
let emojiCacheRecords = null;
let emojiIndexCache = new Map();
const action = (id, label, shortcut = 'Enter', data = undefined) => {
  const result = { id, label, shortcut };
  if (data !== undefined) result.data = data;
  return result;
};

const normalizedQuery = query => String(query).toLowerCase().trim().slice(0, MAX_QUERY);

export function fuzzyScore(query, target) {
  return fuzzyScoreNormalized(normalizedQuery(query), target);
}

// Reuse the normalized query across many fields. Subsequence scoring can exceed
// 100: each matched UTF-16 code unit contributes at most 15 points.
export function compileFuzzyScorer(query) {
  const normalized = normalizedQuery(query);
  return { score: target => fuzzyScoreNormalized(normalized, target),
    upperBound: Math.max(100, normalized.length * 15) };
}

function normalizedTarget(target) {
  return String(target).toLowerCase().trim().slice(0, 512);
}

function fuzzyScoreNormalized(q, target, prepared = false) {
  const t = prepared ? target : String(target).toLowerCase().trim().slice(0, 512);
  if (!q || !t) return 0;
  if (q === t) return 100;
  if (t.startsWith(q)) return 80 + q.length / t.length * 15;
  if (t.includes(q)) return 50 + q.length / t.length * 15;
  // Initials are themselves a subsequence of the original text. Reject
  // impossible matches before allocating words or running the scoring loop.
  // indexOf uses the same UTF-16 code-unit positions as the existing scorer.
  let at = -1;
  for (let qi = 0; qi < q.length; qi++) {
    at = t.indexOf(q[qi], at + 1);
    if (at < 0) return 0;
  }
  const words = t.split(/[\s\-_]+/);
  const initials = words.map(word => word[0] || '').join('');
  if (initials.includes(q)) return 40 + q.length / initials.length * 20;
  let qi = 0, ti = 0, score = 0, last = -1;
  while (qi < q.length && ti < t.length) {
    if (q[qi] === t[ti]) {
      const previous = t[ti - 1];
      score += ti === 0 || (previous !== undefined && /[\s\-_]/.test(previous)) ? 15 : last === ti - 1 ? 8 : 4;
      last = ti++;
      qi++;
    } else ti++;
  }
  return qi === q.length ? score : 0;
}

// A description or keyword counts only where one of its words begins with the query: letters
// scattered across a long sentence ("text chat for gamers" for "ter") are not a match.
export function wordStartScore(query, target) {
  return wordStartScoreNormalized(normalizedQuery(query), target);
}

function wordStartScoreNormalized(q, target, prepared = false) {
  const t = prepared ? target : String(target).toLowerCase().trim().slice(0, 512);
  if (!q || !t) return 0;
  if (q === t) return 100;
  if (t.startsWith(q)) return 80 + q.length / t.length * 15;
  for (let at = t.indexOf(q); at > 0; at = t.indexOf(q, at + 1))
    if (/[^a-z0-9\u00c0-\uffff]/.test(t[at - 1])) return 50 + q.length / t.length * 15;
  return 0;
}

// An alternate reading must start a word in the visible name. Never use a fuzzy
// subsequence or a hidden keyword to suggest an unrelated app in a different layout.
export function layoutMatch(queries, title, alias = '') {
  let best = null;
  for (const query of queries) {
    const score = Math.max(wordStartScore(query, title), alias ? wordStartScore(query, alias) * 0.9 : 0);
    if (score > (best?.score || 0)) best = { layoutQuery: query, score };
  }
  return best;
}

// The keyboard adapter supplies at most three alternate spellings per query.
// Prepare them once and reuse the normalized app title on layout fallback.
// Keep the original matcher for other callers' array/iterable shapes.
export function compileLayoutMatcher(queries) {
  const fallback = (title, alias) => layoutMatch(queries, title, alias);
  if (!Array.isArray(queries) || queries.length > 3 || queries[Symbol.iterator] !== Array.prototype[Symbol.iterator])
    return fallback;
  if (!queries.length) return () => null;
  for (let i = 0; i < queries.length; i++)
    if (typeof queries[i] !== 'string') return fallback;
  const originals = Array.from(queries);
  const normalized = originals.map(normalizedQuery);
  return (title, alias = '', preparedTitle) => {
    let best = null;
    const t = preparedTitle === undefined ? normalizedTarget(title) : preparedTitle;
    const a = alias ? normalizedTarget(alias) : '';
    for (let i = 0; i < normalized.length; i++) {
      const q = normalized[i];
      const score = Math.max(wordStartScoreNormalized(q, t, true), a ? wordStartScoreNormalized(q, a, true) * 0.9 : 0);
      if (score > (best?.score || 0)) best = { layoutQuery: originals[i], score };
    }
    return best;
  };
}

// Apply this before the per-provider cap as well as in final ranking. Otherwise
// popular suggestions can evict results actually matching the typed query.
export function localMatchOrder(a, b) {
  return !!a.layoutQuery === !!b.layoutQuery ? b.score - a.score : a.layoutQuery ? 1 : -1;
}

// Derived desktop metadata only, owned by a visible Spotlight search session.
// Check the current raw string before reusing its exact normalization.
// Admission is bounded even when the catalog changes in place.
export function createAppSearchCache(catalog) {
  let rows = Object.create(null);
  let enabled = Array.isArray(catalog) && catalog.length >= 100;
  let entries = 0, units = 0, slots = 0, waves = 0;
  return {
    begin() { return enabled && ++waves > 1; },
    record(id) {
      if (!enabled || typeof id !== 'string' || id.length > 512) return null;
      let row = rows[id];
      if (row) return row;
      if (entries >= 2000) return null;
      entries++;
      row = { raw: [], normalized: [] };
      rows[id] = row;
      return row;
    },
    store(row, k, value) {
      const normalized = normalizedTarget(value);
      if (enabled && slots < 24000 && units + value.length + normalized.length <= 524288) {
        slots++;
        units += value.length + normalized.length;
        row.raw[k] = value;
        row.normalized[k] = normalized;
      } else {
        row.raw[k] = undefined;
        row.normalized[k] = undefined;
      }
      return normalized;
    },
    // The last dispatcher may retain its provider after cancel(). Release the
    // derived table even if that old provider still holds this object.
    dispose() {
      enabled = false;
      rows = Object.create(null);
      entries = slots = units = waves = 0;
    },
    stats() { return { entries, slots, units, waves }; },
  };
}

export function searchIndexedApps(query, apps, layoutQueries = [], personalization = {}, appSearchCache = null) {
  const clean = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  if (!Array.isArray(apps)) return [];
  const normalized = normalizedQuery(clean);
  const useCache = clean && appSearchCache && appSearchCache.begin();
  let matchLayout;
  const prepareTitle = clean && Array.isArray(layoutQueries) && layoutQueries.length > 0 && layoutQueries.length <= 3;
  const scored = [], preferred = [];
  const history = personalization.history;
  const ranking = clean ? usageRanking(history, personalization.now) : null;
  const aliases = clean ? personalization.matches || aliasMatches(clean, personalization.aliases, personalization.reservedKeywords || []) : null;
  const haveAliases = !!aliases?.size;
  const pendingPreferred = clean ? null
    : new Set((history?.pinned || []).concat((history?.recent || []).map(item => item.id), Object.keys(history?.gameActivity || {})).filter(id => id.startsWith('app-')));
  for (let i = 0; i < Math.min(apps.length, MAX_APPS); i++) {
    const app = apps[i];
    if (!app || typeof app.id !== 'string' || typeof app.name !== 'string') continue;
    if (!clean) {
      // Keep history and pins before the fallback cap; without history retain the early exit.
      if (pendingPreferred.delete('app-' + app.id)) preferred.push({ app, score: 0 });
      else if (scored.length < 500) scored.push({ app, score: 0 });
      if (!pendingPreferred.size && scored.length + preferred.length >= 500) break;
      continue;
    }
    const alias = haveAliases ? aliases.get('app-' + app.id) : null;
    const name = app.name;
    const cached = useCache ? appSearchCache.record(app.id) : null;
    const cacheName = cached && typeof name === 'string' && name.length <= 512;
    const title = cacheName ? (cached.raw[16] === name ? cached.normalized[16] : appSearchCache.store(cached, 16, name))
      : prepareTitle ? normalizedTarget(name) : undefined;
    let best = Math.max(fuzzyScoreNormalized(normalized, title === undefined ? name : title, title !== undefined) * 1.5, alias?.score || 0);
    // Word-start scoring is capped at 100. Stop once the maximum cannot increase.
    if (best < 100 && Array.isArray(app.keywords)) {
      const keywords = app.keywords, length = keywords.length;
      // Like reduce, skip missing entries in sparse keyword arrays.
      for (let k = 0; k < length && best < 100; k++) {
        if (!(k in keywords)) continue;
        const word = keywords[k];
        if (cached && k < 16 && typeof word === 'string' && word.length <= 512) {
          const value = cached.raw[k] === word ? cached.normalized[k] : appSearchCache.store(cached, k, word);
          best = Math.max(best, wordStartScoreNormalized(normalized, value, true));
        } else best = Math.max(best, wordStartScoreNormalized(normalized, word));
      }
    }
    // A weighted comment contributes at most 80.
    if (best < 80 && app.comment) {
      const comment = app.comment;
      const cacheComment = cached && typeof comment === 'string' && comment.length <= 512;
      const value = cacheComment ? (cached.raw[17] === comment ? cached.normalized[17] : appSearchCache.store(cached, 17, comment)) : comment;
      best = Math.max(best, wordStartScoreNormalized(normalized, value, !!cacheComment) * 0.8);
    }
    const score = Math.round(best);
    if (score > 15) scored.push({ app, score, weighted: score + ranking.bonus('app-' + app.id), matchedAlias: alias?.alias });
    else if (layoutQueries.length) {
      if (!matchLayout) matchLayout = compileLayoutMatcher(layoutQueries);
      const currentName = app.name;
      const match = matchLayout(currentName, '', currentName === name ? title : undefined);
      if (match) scored.push({ app, score: match.score * 1.5, layoutQuery: match.layoutQuery });
    }
  }
  if (clean) scored.sort((a, b) => !!a.layoutQuery === !!b.layoutQuery
    ? (b.weighted ?? b.score) - (a.weighted ?? a.score)
    : localMatchOrder(a, b));
  return (clean ? scored.slice(0, 40) : preferred.concat(scored).slice(0, 500)).map(({ app, score, layoutQuery, matchedAlias }) => {
    const result = { id: `app-${app.id}`, category: 'app', title: app.name, subtitle: app.comment || app.exec || '',
    icon: app.iconName || 'application-x-executable', score, layoutQuery,
    actions: [action('launch-app', `Launch ${app.name}`, 'Enter', { desktopId: app.id })],
    preview: { type: 'app-info', content: app.comment || app.name,
      metadata: { Name: app.name, Executable: app.exec || '', Keywords: Array.isArray(app.keywords) ? app.keywords.join(', ') || 'None' : 'None' } },
    };
    if (matchedAlias) result.matchedAlias = matchedAlias;
    return result;
  });
}

export function createAppsProvider(initialApps = [], layoutQueries = [], personalization = {}, appSearchCache = null) {
  let apps = Array.isArray(initialApps) ? initialApps.slice(0, MAX_APPS) : [];
  return {
    id: 'apps', category: 'app', matches: query => typeof query === 'string' && query.trim().length > 0,
    setApps(value) { apps = Array.isArray(value) ? value.slice(0, MAX_APPS) : []; },
    browse(signal) { return this.search('', signal); },
    search(query, signal) { return Promise.resolve(signal?.aborted ? [] : searchIndexedApps(query, apps, layoutQueries, personalization, appSearchCache)); },
  };
}

function tokenizeExpression(input) {
  const source = input.trim();
  if (!source || source.length > MAX_QUERY) throw new Error('Expression is empty or too long');
  const tokens = [];
  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (/\s/.test(ch)) { i++; continue; }
    if (/[\d.]/.test(ch)) {
      let value = '';
      while (i < source.length && /[\d.]/.test(source[i])) value += source[i++];
      tokens.push({ type: 'number', value });
    } else if (/[a-z]/i.test(ch)) {
      let value = '';
      while (i < source.length && /[a-z0-9]/i.test(source[i])) value += source[i++];
      tokens.push({ type: 'ident', value: value.toLowerCase() });
    } else if ('+-*/^%'.includes(ch)) { tokens.push({ type: 'op', value: ch }); i++; }
    else if (ch === '(' || ch === ')') { tokens.push({ type: ch, value: ch }); i++; }
    else throw new Error(`Unexpected character: ${ch}`);
    if (tokens.length > 256) throw new Error('Expression is too complex');
  }
  tokens.push({ type: 'eof', value: '' });
  return tokens;
}

class ExpressionParser {
  constructor(tokens) { this.tokens = tokens; this.pos = 0; this.depth = 0; }
  current() { return this.tokens[this.pos] || { type: 'eof', value: '' }; }
  eat(type, value) {
    const token = this.current();
    if (token.type !== type || (value !== undefined && token.value !== value)) throw new Error(`Unexpected token: ${token.value}`);
    this.pos++;
    return token;
  }
  parse() { const result = this.expr(); if (this.current().type !== 'eof') throw new Error('Extra tokens'); return result; }
  expr() { let left = this.term(); while (this.current().type === 'op' && ['+', '-'].includes(this.current().value)) { const op = this.eat('op').value, right = this.term(); left = op === '+' ? left + right : left - right; } return left; }
  term() { let left = this.factor(); while (this.current().type === 'op' && '*/%'.includes(this.current().value)) { const op = this.eat('op').value, right = this.factor(); if ((op === '/' || op === '%') && right === 0) throw new Error('Division by zero'); left = op === '*' ? left * right : op === '/' ? left / right : left % right; } return left; }
  factor() { let left = this.unary(); while (this.current().type === 'op' && this.current().value === '^') { this.eat('op'); left = Math.pow(left, this.unary()); } return left; }
  unary() { if (++this.depth > 64) throw new Error('Expression nesting limit exceeded'); try { if (this.current().type === 'op' && ['-', '+'].includes(this.current().value)) { const op = this.eat('op').value; const value = this.unary(); return op === '-' ? -value : value; } return this.primary(); } finally { this.depth--; } }
  primary() {
    const token = this.current();
    if (token.type === 'number') {
      this.eat('number');
      if (!/^([0-9]+(\.[0-9]*)?|\.[0-9]+)$/.test(token.value)) throw new Error('Invalid number');
      const value = Number(token.value);
      if (!Number.isFinite(value)) throw new Error('Invalid number');
      return value;
    }
    if (token.type === 'ident') {
      const name = this.eat('ident').value;
      if (name === 'pi') return Math.PI;
      if (name === 'e') return Math.E;
      if (this.current().type !== '(') throw new Error(`Unknown identifier: ${name}`);
      this.eat('('); const arg = this.expr(); this.eat(')');
      const functions = { sqrt: value => value < 0 ? NaN : Math.sqrt(value), abs: Math.abs, round: Math.round, floor: Math.floor, ceil: Math.ceil, sin: Math.sin, cos: Math.cos, tan: Math.tan, log: value => value <= 0 ? NaN : Math.log(value), ln: value => value <= 0 ? NaN : Math.log(value), log10: value => value <= 0 ? NaN : Math.log10(value) };
      if (!Object.prototype.hasOwnProperty.call(functions, name)) throw new Error(`Unknown function: ${name}`);
      const result = functions[name](arg);
      if (!Number.isFinite(result)) throw new Error(name === 'sqrt' ? 'Square root requires a non-negative value' : 'Invalid function input');
      return result;
    }
    if (token.type === '(') { this.eat('('); const value = this.expr(); this.eat(')'); return value; }
    throw new Error(`Expected a number, got: ${token.value}`);
  }
}

export function evaluateExpression(expression) {
  try {
    const result = new ExpressionParser(tokenizeExpression(String(expression || ''))).parse();
    if (!Number.isFinite(result)) return { success: false, error: 'Result is not finite' };
    const formatted = Number.isInteger(result) ? String(result) : String(Number(result.toFixed(6)));
    return { success: true, result, formatted };
  } catch (error) { return { success: false, error: error?.message || 'Invalid expression' }; }
}

export function createMathProvider() {
  return {
    id: 'math', category: 'calc',
    matches(query) { const clean = query.startsWith('=') ? query.slice(1).trim() : query.trim(); return !!clean && /\d/.test(clean) && evaluateExpression(clean).success; },
    search(query, signal) {
      if (signal?.aborted) return Promise.resolve([]);
      const clean = query.startsWith('=') ? query.slice(1).trim() : query.trim();
      const result = evaluateExpression(clean);
      if (!result.success || result.formatted === undefined) return Promise.resolve([]);
      return Promise.resolve([{ id: `math-${clean}`, category: 'calc', title: result.formatted, subtitle: `${clean} = ${result.formatted}`,
        icon: 'calculator', score: 100, actions: [action('copy-result', 'Copy result', 'Enter', { text: result.formatted })],
        preview: { type: 'math', content: `${clean} = ${result.formatted}`, metadata: { Result: result.formatted, Expression: clean } } }]);
    },
  };
}

export function parseCliphistLine(line) {
  if (typeof line !== 'string' || line.length > 8192) return null;
  const tab = line.indexOf('\t');
  if (tab < 1) return null;
  const id = line.slice(0, tab).trim(), rest = line.slice(tab + 1);
  if (!/^\d{1,20}$/.test(id)) return null;
  if (!rest.includes('[[ binary data')) return { id, isBinary: false, preview: rest.trim().slice(0, 2048) };
  const info = rest.match(/\[\[ binary data\s*(.*?)\s*\]\]/)?.[1]?.trim() || '';
  const parts = info.match(/^(\d+x\d+)\s+([a-z]+)\s+(.+)$/i);
  if (parts) return { id, isBinary: true, preview: `${parts[2].toUpperCase()} image (${parts[1]}, ${parts[3]})` };
  if (/^\d+x\d+$/.test(info)) return { id, isBinary: true, preview: `PNG image (${info})` };
  return { id, isBinary: true, preview: info ? `PNG image (${info})` : 'PNG image' };
}

// The provider can only search the first MAX_CLIPS valid rows. Walk the
// native list once, without allocating strings/objects for the unused tail.
export function parseCliphistList(text) {
  if (typeof text !== 'string' || !text.length) return [];
  const entries = [];
  let start = 0;
  while (start < text.length && entries.length < MAX_CLIPS) {
    const next = text.indexOf('\n', start);
    const end = next < 0 ? text.length : next;
    if (end - start <= 8192) {
      const entry = parseCliphistLine(text.slice(start, end));
      if (entry !== null) entries.push(entry);
    }
    if (next < 0) break;
    start = next + 1;
  }
  return entries;
}

// A changed source list can recycle IDs after an external wipe. Do not retain
// decoded previews across a change; an identical list preserves warm previews.
export function sameClipboardEntries(before, after) {
  if (before.length !== after.length) return false;
  for (let index = 0; index < before.length; index++) {
    const entry = before[index], next = after[index];
    if (entry.id !== next.id || entry.isBinary !== next.isBinary || entry.preview !== next.preview) return false;
  }
  return true;
}

// What a clipboard entry holds, for its glyph and preview: image, link, color, path or text.
export function clipboardKind(entry) {
  if (!entry || entry.isBinary) return 'image';
  const text = typeof entry.preview === 'string' ? entry.preview.trim() : '';
  if (/^(?:https?|ftp):\/\/[^\s/$.?#][^\s]*$/i.test(text)) return 'link';
  // Only hex: it is what a colour picker copies and what a QML color parses for the swatch.
  if (/^#(?:[\da-f]{3}|[\da-f]{6}|[\da-f]{8})$/i.test(text)) return 'color';
  if (/^(?:~\/|\/|file:\/\/)[^\n]+$/.test(text) && !/\s{2}/.test(text)) return 'path';
  return 'text';
}

function linkHost(text) {
  return text.match(/^[a-z]+:\/\/(?:[^@/\s]*@)?([^/:?#\s]+)/i)?.[1]?.replace(/^www\./i, '') || '';
}

export function searchClipboardEntries(query, entries) {
  const clean = typeof query === 'string' ? query.toLowerCase().trim().slice(0, MAX_QUERY) : '';
  if (!Array.isArray(entries)) return [];
  // The result cap is applied after matching, within the original input cap.
  // Stop reading preview text as soon as the visible result window is full.
  const results = [];
  const limit = Math.min(entries.length, MAX_CLIPS);
  for (let at = 0; at < limit && results.length < 30; at++) {
    const entry = entries[at];
    if (!entry || typeof entry.id !== 'string' || typeof entry.preview !== 'string'
        || (clean && !entry.preview.toLowerCase().includes(clean))) continue;
    const index = results.length;
    results.push({
      id: `clip-${entry.id}`, category: 'clipboard', title: entry.preview.slice(0, 2048),
      subtitle: entry.isBinary ? 'Image' : `Clipboard item ${entry.id}`, icon: entry.isBinary ? 'photo' : 'clipboard-text', score: 100 - index,
      actions: [action('copy-to-clipboard', 'Paste', 'Enter', { clipboardId: entry.id })],
      preview: { type: entry.isBinary ? 'image' : 'text', kind: clipboardKind(entry), host: linkHost(entry.preview.trim()),
        content: entry.preview.slice(0, 2048), metadata: { ID: entry.id, Type: entry.isBinary ? 'Image' : 'Text' } },
    });
  }
  return results;
}

export function createClipboardProvider(initialEntries = []) {
  let entries = Array.isArray(initialEntries) ? initialEntries.slice(0, MAX_CLIPS) : [];
  return {
    id: 'clipboard', category: 'clipboard',
    matches(query) { const clean = query.trim(); return clean === 'cb' || clean.startsWith('cb '); },
    setEntries(value) { entries = Array.isArray(value) ? value.slice(0, MAX_CLIPS) : []; },
    search(query, signal) { if (signal?.aborted) return Promise.resolve([]); const clean = query.trim().replace(/^cb(?:\s|$)/, '').trim(); return Promise.resolve(searchClipboardEntries(clean, entries)); },
  };
}

const MAX_FILES = 60;
// Index the static extension groups on first file classification, preserving first match.
// No filename or user data is cached.
let fileKindByExtension = null;
function makeFileKindIndex() {
  const index = Object.create(null);
  for (const [kind, extensions] of [
    ['image', ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg', 'avif', 'tif', 'tiff', 'ico']],
    ['video', ['mp4', 'mkv', 'webm', 'mov', 'avi', 'm4v']],
    ['audio', ['mp3', 'flac', 'ogg', 'opus', 'wav', 'm4a', 'aac']],
    ['pdf', ['pdf']],
    ['archive', ['zip', 'tar', 'gz', 'xz', 'zst', '7z', 'rar', 'bz2']],
    ['text', ['txt', 'md', 'json', 'csv', 'log', 'conf', 'ini', 'toml', 'yaml', 'yml', 'xml', 'html', 'css',
      'js', 'mjs', 'ts', 'py', 'sh', 'qml', 'c', 'h', 'cpp', 'rs', 'go', 'java', 'lua']],
    ['document', ['odt', 'doc', 'docx', 'rtf', 'ods', 'xls', 'xlsx', 'odp', 'ppt', 'pptx', 'epub']],
  ]) {
    for (const extension of extensions) {
      if (!(extension in index)) index[extension] = kind;
    }
  }
  return index;
}
// Freedesktop icon names, resolved through the user's icon theme.
export const fileKindIcons = Object.freeze({ folder: 'folder', image: 'image-x-generic', video: 'video-x-generic',
  audio: 'audio-x-generic', pdf: 'application-pdf', archive: 'package-x-generic', text: 'text-x-generic',
  document: 'x-office-document', other: 'text-x-generic' });

export function fileKind(name, directory = false) {
  if (directory) return 'folder';
  const dot = typeof name === 'string' ? name.lastIndexOf('.') : -1;
  const extension = dot > 0 ? name.slice(dot + 1).toLowerCase() : '';
  const index = fileKindByExtension || (fileKindByExtension = makeFileKindIndex());
  return index[extension] || 'other';
}

// Dragging, Quick Look and Stash use the same local URI. Keep the existing fileUrl export.
export const fileUrl = fileUri;

// Never accept clipboard or plugin data as files. Keep the original absolute path.
function indexedFileUri(result) {
  const file = result?.preview, path = file?.path;
  if (result?.category !== 'file' || file?.type !== 'file'
      || typeof path !== 'string' || path.length > 8192 || !/^\/[^/]/.test(path)
      || /[\u0000-\u001f\u007f]/.test(path) || /\/\.{1,2}(\/|$)/.test(path)) return '';
  try {
    const uri = fileUrl(path);
    return uri.length <= 8192 ? uri : '';
  } catch (error) { return ''; }
}

// Selection, drag and preview are for files. FileManager1 can also reveal a subfolder.
export function selectionUri(result) {
  return result?.preview?.kind === 'folder' ? '' : indexedFileUri(result);
}

export function fileRevealCommands(result) {
  const uri = indexedFileUri(result);
  if (!uri) return null;
  const path = result.preview.path.replace(/\/+$/, '');
  const folder = path.replace(/\/[^/]*$/, '') || '/';
  return {
    showItems: ['dbus-send', '--session', '--print-reply', '--reply-timeout=1500',
      '--dest=org.freedesktop.FileManager1', '/org/freedesktop/FileManager1',
      'org.freedesktop.FileManager1.ShowItems', 'array:string:' + uri, 'string:'],
    openFolder: ['sh', '-c', 'exec "$@" </dev/null >/dev/null 2>&1', 'sh', 'xdg-open', folder],
  };
}

export function quickLookUri(result) {
  const uri = selectionUri(result);
  if (!uri) return '';
  const path = result.preview.path;
  const kind = fileKind(path.slice(path.lastIndexOf('/') + 1));
  return ['image', 'pdf', 'text', 'audio', 'video', 'other'].includes(kind) ? uri : '';
}

export function formatFileSize(bytes, units = ['B', 'KB', 'MB', 'GB', 'TB']) {
  if (!Number.isFinite(bytes) || bytes < 0) return '';
  let value = bytes, unit = 0;
  while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++; }
  return `${unit === 0 || value >= 10 ? Math.round(value) : value.toFixed(1)} ${units[unit]}`;
}

// Files rank below applications (whose matches score above 15) and above web search.
// `rankedFor` is the query the entries were found for, when the finder ranks them itself (the
// live index sends a `score` with each file: it also matches words in the folders above a file
// and letters in order, which a look at the name alone would throw away). For that query the
// entries are kept as they came, best first. For any other text (the user typed on and the next
// answer is on its way) the names are filtered here.
export function searchFileEntries(query, entries, rankedFor = '') {
  const clean = typeof query === 'string' ? query.toLowerCase().trim().slice(0, MAX_QUERY) : '';
  const terms = clean.split(/\s+/).filter(Boolean);
  if (!terms.length || !Array.isArray(entries)) return [];
  // Explicit filters are applied by the local metadata helper before its cap. Never
  // reuse previous query results, even transiently, for a different filter.
  const advanced = parseFileQuery(query);
  if (advanced.local && (!advanced.ok || rankedFor !== String(query).trim())) return [];
  const list = entries.slice(0, MAX_FILES);
  const ranked = typeof rankedFor === 'string' && rankedFor.toLowerCase().trim() === clean
    && list.length > 0 && list.every(entry => entry && Number.isFinite(entry.score));
  if (advanced.local && !ranked) return [];
  const results = [];
  for (const entry of list) {
    if (!entry || typeof entry.path !== 'string' || typeof entry.name !== 'string' || !entry.path.startsWith('/')) continue;
    // The local finder has already ordered ranked rows; only fallback rows need a name score.
    const name = ranked ? '' : entry.name.toLowerCase();
    if (!ranked && !terms.every(term => name.includes(term))) continue;
    const start = ranked ? 0 : name.startsWith(terms[0]) ? 3 : name.includes(` ${terms[0]}`) || name.includes(`_${terms[0]}`)
      || name.includes(`-${terms[0]}`) ? 2 : 0;
    const folder = entry.folder || '';
    let depth = 0;
    // Preserve malformed metadata's existing failure path. For valid strings, ranked
    // rows ignore depth and fallback rows only need up to nine split components.
    if (typeof folder !== 'string') depth = Math.min(9, folder.split('/').length);
    else if (!ranked) {
      depth = 1;
      let at = -1;
      while (depth < 9 && (at = folder.indexOf('/', at + 1)) >= 0) depth++;
    }
    const kind = fileKind(entry.name, entry.directory === true);
    results.push({
      id: `file-${entry.path}`, category: 'file', title: entry.name.slice(0, 512), subtitle: (entry.folder || '').slice(0, 1024),
      icon: fileKindIcons[kind],
      score: ranked ? 13 - results.length * 0.05 : 10 + start - depth * 0.1 - results.length * 0.001,
      actions: [action('open-file', 'Open', 'Enter', { path: entry.path }), action('copy-path', 'Copy path', 'Ctrl+C', { text: entry.path })],
      preview: { type: 'file', kind, path: entry.path, content: entry.path,
        size: entry.directory === true ? -1 : Number(entry.size), modified: Number(entry.modified) },
    });
  }
  return results;
}

export function createFilesProvider(initialEntries = [], rankedFor = '') {
  let entries = Array.isArray(initialEntries) ? initialEntries.slice(0, MAX_FILES) : [];
  let answered = rankedFor;
  return {
    id: 'files', category: 'file',
    matches(query) { return query.trim().length >= 2; },
    setEntries(value, query = '') { entries = Array.isArray(value) ? value.slice(0, MAX_FILES) : []; answered = query; },
    search(query, signal) { return Promise.resolve(signal?.aborted ? [] : searchFileEntries(query, entries, answered)); },
  };
}

// A contextual guide is a local result list, not a second toolbar. Activating a guide row
// fills a query example; it never opens a provider or transmits text.
export function createFilterProvider(text = source => source) {
  return {
    id: 'filters', category: 'filter',
    matches: query => filterMenu(query) || detectIntent(query).mode === 'filter',
    search(query, signal) {
      if (signal?.aborted) return Promise.resolve([]);
      const entries = filterSuggestionEntries(query);
      const icons = {
        kind: 'material/media/description-symbolic.svg', ext: 'material/tools/filter-list-symbolic.svg',
        name: 'material/media/search-symbolic.svg', in: 'material/tools/folder-open-symbolic.svg',
        modified: 'material/tools/schedule-symbolic.svg', size: 'material/tools/filter-list-symbolic.svg',
        exclude: 'material/tools/remove-symbolic.svg', ask: 'material/tools/chat-bubble-symbolic.svg',
        commands: 'spotlight/apps.svg', calculator: 'material/tools/filter-list-symbolic.svg', clipboard: 'spotlight/clipboard.svg'
      };
      return Promise.resolve(entries.map((entry, index) => ({
        id: 'filter-' + index, category: 'filter', title: entry.example, subtitle: text(entry.label),
        icon: 'asset:' + icons[entry.key], score: 100 - index,
        actions: [action('fill-filter', text(['ask', 'commands', 'calculator', 'clipboard'].includes(entry.key) ? 'Use mode' : 'Use filter'), 'Enter', { query: entry.query || entry.example })],
        preview: { type: 'text', content: text(entry.hint), metadata: { [text('Example')]: entry.example } },
      })));
    },
  };
}

// Ask is an explicit new-chat draft, not a live inference provider. The service revalidates
// the route on activation; a passive suggestion never invokes a model.
export function createAssistantDraftProvider(enabled, text = source => source) {
  return {
    id: 'assistant-draft', category: 'assistant',
    matches(query) {
      if (!enabled) return false;
      const intent = detectIntent(query);
      if (intent.mode === 'assistant') return true;
      const clean = intent.cleanQuery;
      return intent.mode === 'all' && !intent.isMathExpression && clean.length >= 5
        && /\S\s+\S/.test(clean) && !/^(?:~?\/|\w+:\/\/)/.test(clean);
    },
    search(query, signal) {
      if (signal?.aborted || !this.matches(query)) return Promise.resolve([]);
      const explicit = assistantText(query);
      const words = explicit === null ? query.trim() : explicit;
      const missing = !words;
      return Promise.resolve([{ id: 'assistant-draft', category: 'assistant', title: text('Ask Pentad'),
        subtitle: text(missing ? 'Type a question after ask:' : 'Open an unsent chat draft'),
        icon: 'asset:material/tools/chat-bubble-symbolic.svg', score: -10,
        actions: [action(missing ? 'fill-ask' : 'ask-draft', text(missing ? 'Type question' : 'Open draft'), 'Enter',
          missing ? { query: 'ask: ' } : { text: words })],
        preview: { type: 'text', content: words || text('Type a question after ask:'), metadata: {
          [text('Assistant')]: text('Nothing is sent until you press Send in chat.') } } }]);
    },
  };
}

export function buildWebSearchUrl(query, template = 'https://duckduckgo.com/?q=%s') {
  const clean = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  if (!clean || typeof template !== 'string' || template.length > 512 || !template.includes('%s')) return '';
  return template.replace('%s', encodeURIComponent(clean));
}

// An opt-in address, not a result: Enter must never send an unmatched query to a
// new destination. Keep paths, URLs, commands and other special modes out.
export function packageSearchUrl(query, results, options) {
  if (options?.webSearch === false || !Array.isArray(results)
      || results.some(item => item?.category === 'app' || item?.category === 'window')) return '';
  const intent = detectIntent(query);
  if (intent.mode !== 'all' || intent.isMathExpression || !/^[a-zA-Z0-9][a-zA-Z0-9.+_ -]{1,79}$/.test(intent.cleanQuery)
      || !/[a-zA-Z]/.test(intent.cleanQuery)) return '';
  return buildWebSearchUrl(intent.cleanQuery, 'https://archlinux.org/packages/?q=%s');
}

export const webSearchEngines = Object.freeze([
  Object.freeze({ id: 'duckduckgo', name: 'DuckDuckGo', template: 'https://duckduckgo.com/?q=%s' }),
  Object.freeze({ id: 'google', name: 'Google', template: 'https://www.google.com/search?q=%s' }),
  Object.freeze({ id: 'bing', name: 'Bing', template: 'https://www.bing.com/search?q=%s' }),
  Object.freeze({ id: 'brave', name: 'Brave Search', template: 'https://search.brave.com/search?q=%s' }),
  Object.freeze({ id: 'startpage', name: 'Startpage', template: 'https://www.startpage.com/do/search?q=%s' }),
  Object.freeze({ id: 'ecosia', name: 'Ecosia', template: 'https://www.ecosia.org/search?q=%s' }),
]);
export const clipboardEnterActions = Object.freeze(['paste', 'copy']);
export const pasteShortcuts = Object.freeze(['auto', 'ctrl-v', 'ctrl-shift-v', 'shift-insert']);
export const spotlightOptionDefaults = Object.freeze({ calculator: true, webSearch: true, webEngine: 'duckduckgo',
  clipboardEnter: 'paste', pasteShortcut: 'auto', windows: true, fileIndex: true, layoutFallback: false, useGameActivity: false,
  presentation: presentationDefaults,
  sources: Object.freeze({ ssh: true, vscode: true, tmux: true, obsidian: true, captures: true, games: true, snippets: true }) });

// Terminals paste with Ctrl+Shift+V because Ctrl+V reaches the program inside them.
const TERMINAL_CLASSES = new Set(['kitty', 'foot', 'footclient', 'alacritty', 'org.wezfurlong.wezterm', 'wezterm',
  'com.mitchellh.ghostty', 'ghostty', 'org.kde.konsole', 'konsole', 'gnome-terminal-server', 'org.gnome.terminal',
  'org.gnome.console', 'kgx', 'org.gnome.ptyxis', 'ptyxis', 'com.gexperts.tilix', 'tilix', 'terminator',
  'xfce4-terminal', 'lxterminal', 'mate-terminal', 'qterminal', 'terminology', 'com.raggesilver.blackbox', 'rio', 'contour']);
const PASTE_KEYS = Object.freeze({
  // Keys go by evdev keycode (V is 55, Insert 118): Hyprland looks a key name up in the active
  // layout only, so a name fails under a non-Latin layout, while apps map Ctrl+code back to Ctrl+V.
  'ctrl-v': Object.freeze({ mods: 'CTRL', key: 'code:55' }),
  'ctrl-shift-v': Object.freeze({ mods: 'CTRL SHIFT', key: 'code:55' }),
  'shift-insert': Object.freeze({ mods: 'SHIFT', key: 'code:118' }),
});

export function isTerminalClass(windowClass) {
  return typeof windowClass === 'string' && TERMINAL_CLASSES.has(windowClass.trim().toLowerCase());
}

// The shortcut that pastes into a window of this class; 'auto' picks by whether it is a terminal.
export function pasteKeys(shortcut, windowClass) {
  const id = PASTE_KEYS[shortcut] ? shortcut : isTerminalClass(windowClass) ? 'ctrl-shift-v' : 'ctrl-v';
  return PASTE_KEYS[id];
}

// Validates the result options of spotlight.json; missing keys take their defaults.
export function parseSpotlightOptions(input) {
  const value = Object.assign({}, spotlightOptionDefaults);
  if (!input || typeof input !== 'object' || Array.isArray(input)) return value;
  for (const key of ['calculator', 'webSearch', 'windows', 'fileIndex', 'layoutFallback']) {
    if (input[key] === undefined) continue;
    if (typeof input[key] !== 'boolean') throw new Error(key + ' must be a boolean');
    value[key] = input[key];
  }
  if (input.webEngine !== undefined) {
    if (!webSearchEngines.some(engine => engine.id === input.webEngine)) throw new Error('webEngine is not supported');
    value.webEngine = input.webEngine;
  }
  if (input.appAliases !== undefined) value.appAliases = parseAppAliases(input.appAliases);
  if (input.presentation !== undefined) value.presentation = parsePresentation(input.presentation);
  if (input.savedActions !== undefined) value.savedActions = parseSavedActions(input.savedActions);
  if (input.launchAliases !== undefined) value.launchAliases = parseLaunchAliases(input.launchAliases);
  if ((value.appAliases?.length || 0) + (value.launchAliases?.length || 0) > 200) throw new Error('Too many launch aliases');
  if (input.useGameActivity !== undefined) {
    if (typeof input.useGameActivity !== 'boolean') throw new Error('useGameActivity must be a boolean');
    value.useGameActivity = input.useGameActivity;
  }
  // Result sources by id (built-in names or widget ids), each on unless set to false.
  if (input.sources !== undefined) {
    if (!input.sources || typeof input.sources !== 'object' || Array.isArray(input.sources)) throw new Error('sources must be an object');
    const sources = Object.assign({}, spotlightOptionDefaults.sources);
    for (const [id, enabled] of Object.entries(input.sources).slice(0, 256)) {
      if (typeof enabled !== 'boolean' || id.length > 128) throw new Error('sources values must be booleans');
      sources[id] = enabled;
    }
    value.sources = sources;
  }
  for (const [key, allowed] of [['clipboardEnter', clipboardEnterActions], ['pasteShortcut', pasteShortcuts]]) {
    if (input[key] === undefined) continue;
    if (!allowed.includes(input[key])) throw new Error(key + ' is not supported');
    value[key] = input[key];
  }
  return value;
}

export function createWebSearchProvider(template, engineName = 'DuckDuckGo', titleFor) {
  return {
    id: 'web', category: 'web', matches: query => query.trim().length > 0,
    search(query, signal) {
      if (signal?.aborted) return Promise.resolve([]);
      const clean = query.trim().startsWith('?') ? query.trim().slice(1).trim() : query.trim();
      const url = buildWebSearchUrl(clean, template || 'https://duckduckgo.com/?q=%s');
      if (!url) return Promise.resolve([]);
      return Promise.resolve([{ id: `web-${clean}`, category: 'web', title: titleFor ? titleFor(clean) : `Search the web for ${clean}`,
        subtitle: url, icon: 'world-search', score: 20,
        actions: [action('open-web', 'Search in browser', 'Enter', { url })],
        preview: { type: 'text', content: url, metadata: { Query: clean, Engine: engineName } } }]);
    },
  };
}

export function normalizeEmojiLocale(value) {
  if (typeof value !== 'string') return undefined;
  const locale = value.trim().split(/[.@]/)[0].replace(/_/g, '-').toLowerCase();
  if (!locale || locale === 'c' || locale === 'posix') return undefined;
  if (/^zh-(hant|tw|hk|mo)(-|$)/.test(locale)) return 'zh-hant';
  if (supportedEmojiLanguages.includes(locale)) return locale;
  const language = locale.split('-')[0];
  return supportedEmojiLanguages.includes(language) ? language : undefined;
}

const keyboardLayoutLanguages = {
  us: 'en', gb: 'en', au: 'en', ca: 'en', ua: 'uk', de: 'de', at: 'de', ch: 'de', fr: 'fr', be: 'fr',
  es: 'es', latam: 'es', mx: 'es-mx', pt: 'pt', br: 'pt', it: 'it', ru: 'ru', pl: 'pl', nl: 'nl', dk: 'da',
  fi: 'fi', ee: 'et', se: 'sv', no: 'nb', lt: 'lt', hu: 'hu', jp: 'ja', kr: 'ko', cn: 'zh', tw: 'zh-hant',
  hk: 'zh-hant', vn: 'vi', th: 'th', in: 'hi', bd: 'bn', my: 'ms',
};

export function resolveEmojiLanguages(options = {}) {
  const result = [];
  const add = value => {
    const language = normalizeEmojiLocale(value);
    if (language && !result.includes(language)) result.push(language);
  };
  if (Array.isArray(options.languages) && options.languages.length) {
    for (const value of options.languages.slice(0, 64)) add(value);
  } else {
    const locales = Array.isArray(options.locales) ? options.locales.slice(0, 64) : [];
    for (const locale of locales) for (const part of String(locale).split(':')) add(part);
    const layouts = Array.isArray(options.layouts) ? options.layouts.slice(0, 64) : [];
    for (const layout of layouts) for (const code of String(layout).toLowerCase().split(',')) {
      const language = keyboardLayoutLanguages[code.trim().replace(/\([^)]*\)/g, '')];
      if (language) add(language);
    }
  }
  if (!result.includes('en')) result.push('en');
  return result;
}

export function parseEmojiPreferences(text) {
  if (typeof text !== 'string') throw new Error('Spotlight configuration exceeds 64 KiB');
  let byteLength = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code < 0x80) byteLength++;
    else if (code < 0x800) byteLength += 2;
    else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length
        && text.charCodeAt(i + 1) >= 0xdc00 && text.charCodeAt(i + 1) <= 0xdfff) { byteLength += 4; i++; }
    else byteLength += 3;
    if (byteLength > 65536) throw new Error('Spotlight configuration exceeds 64 KiB');
  }
  const input = JSON.parse(text);
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Spotlight configuration must be an object');
  const emoji = input.emoji;
  if (emoji === undefined) return { languages: 'auto' };
  if (!emoji || typeof emoji !== 'object' || Array.isArray(emoji)) throw new Error('emoji must be an object');
  const languages = emoji.languages;
  if (languages === undefined || languages === 'auto') return { languages: 'auto' };
  if (!Array.isArray(languages) || !languages.length || languages.length > 64
      || !languages.every(value => typeof value === 'string' && normalizeEmojiLocale(value)))
    throw new Error('emoji.languages must be auto or a nonempty array of supported language codes');
  const normalized = [];
  for (const value of languages) {
    const locale = normalizeEmojiLocale(value);
    if (!normalized.includes(locale)) normalized.push(locale);
  }
  return { languages: normalized };
}

export function keyboardEmojiLayouts(devices) {
  if (!devices || typeof devices !== 'object' || !Array.isArray(devices.keyboards)) return [];
  const layouts = [];
  for (const keyboard of devices.keyboards) {
    if (!keyboard || typeof keyboard !== 'object') continue;
    const layout = keyboard.layout !== undefined && keyboard.layout !== null ? keyboard.layout : keyboard.xkb_layout;
    if (typeof layout === 'string' && layout.trim()) layouts.push(layout);
  }
  return layouts;
}

const normalizeEmojiText = value => String(value).normalize('NFKD').toLowerCase().replace(/[\u0300-\u036f]/g, '')
  .replace(/[^\p{L}\p{N}+]+/gu, ' ').trim().replace(/\s+/g, ' ');
function oneEmojiTypo(left, right) {
  if (left.length < 4 || Math.abs(left.length - right.length) > 1) return false;
  let a = 0, b = 0, edits = 0;
  while (a < left.length && b < right.length) {
    if (left[a] === right[b]) { a++; b++; continue; }
    if (++edits > 1) return false;
    if (left.length === right.length && left[a] === right[b + 1] && left[a + 1] === right[b]) { a += 2; b += 2; }
    else if (left.length > right.length) a++;
    else if (left.length < right.length) b++;
    else { a++; b++; }
  }
  return edits + Number(a < left.length || b < right.length) <= 1;
}
const emojiTermScore = (query, term) => query === term ? 100 : term.startsWith(query) ? 80 : term.includes(query) ? 60
  : !term.includes(' ') && oneEmojiTypo(query, term) ? 35 : 0;

export function searchEmojiRecords(query, recordsByLocale, options = {}, signal = undefined) {
  if (signal?.aborted || typeof query !== 'string' || query.length > MAX_QUERY || !recordsByLocale || typeof recordsByLocale !== 'object') return [];
  const languages = resolveEmojiLanguages(options);
  const requested = normalizeEmojiLocale(options.displayLocale);
  const preferred = requested && languages.includes(requested) ? requested : languages[0] || 'en';
  const order = [preferred];
  for (const language of languages) if (language !== preferred) order.push(language);
  const key = JSON.stringify(order);
  if (emojiCacheRecords !== recordsByLocale) { emojiCacheRecords = recordsByLocale; emojiIndexCache = new Map(); }
  const cache = emojiIndexCache;
  let items = cache.get(key);
  if (!items) {
    const index = new Map();
    let processed = 0;
    for (const locale of order) {
      if (processed >= MAX_EMOJI_RECORDS) break;
      const rows = Array.isArray(recordsByLocale[locale]) ? recordsByLocale[locale].slice(0, 10000) : [];
      for (const row of rows) {
        if (processed++ >= MAX_EMOJI_RECORDS) break;
        if (!Array.isArray(row) || typeof row[0] !== 'string' || typeof row[1] !== 'string') continue;
        const glyph = row[0], name = row[1], tags = row[2], shortcode = row[3];
        let item = index.get(glyph);
        if (!item) { item = { glyph, name, shortcode: typeof shortcode === 'string' ? shortcode : '', labels: new Set(), terms: new Set() }; index.set(glyph, item); }
        item.labels.add(normalizeEmojiText(name));
        const terms = [name, item.shortcode];
        if (Array.isArray(tags)) for (const tag of tags.slice(0, 32)) if (typeof tag === 'string') terms.push(tag.slice(0, 256));
        for (const term of terms) {
          const normalized = normalizeEmojiText(term);
          if (normalized) { item.terms.add(normalized); for (const word of normalized.split(' ')) item.terms.add(word); }
        }
      }
    }
    items = [];
    index.forEach(item => items.push(item));
    cache.set(key, items);
    if (cache.size > 8) cache.delete(cache.keys().next().value);
  }
  const clean = query.trim().replace(/^:/, '').replace(/:$/, '').trim();
  const normalized = normalizeEmojiText(clean), tokens = normalized.split(' ').filter(Boolean);
  if (tokens.length > 16) return [];
  if (!clean) return items.slice(0, MAX_RESULTS).map(item => mapEmoji(item, 95));
  if (!tokens.length) return items.filter(item => item.glyph === clean).slice(0, MAX_RESULTS).map(item => mapEmoji(item, 150));
  const ranked = [];
  for (const item of items) {
    let total = 0, all = true;
    for (const token of tokens) {
      let best = 0;
      for (const term of item.terms) best = Math.max(best, emojiTermScore(token, term));
      if (!best) { all = false; break; }
      total += best;
      if (signal?.aborted) return [];
    }
    if (all) {
      let exactName = item.labels.has(normalized), typoName = false;
      if (!exactName) item.labels.forEach(label => { if (oneEmojiTypo(normalized, label)) typoName = true; });
      ranked.push({ item, score: total / tokens.length + (exactName ? 40 : typoName ? 20 : 0) });
    }
  }
  ranked.sort((a, b) => b.score - a.score);
  return ranked.slice(0, MAX_RESULTS).map(({ item, score }) => mapEmoji(item, score));
}

function mapEmoji(item, score) {
  const codepoints = [];
  for (let i = 0; i < item.glyph.length; i++) {
    const point = item.glyph.codePointAt(i);
    codepoints.push(point.toString(16).toUpperCase());
    if (point > 0xffff) i++;
  }
  return { id: `emoji-${codepoints.join('-')}`, category: 'emoji', title: `${item.glyph} :${item.shortcode}:`, subtitle: item.name,
    score, actions: [action('copy-emoji', `Copy ${item.glyph}`, 'Enter', { text: item.glyph })],
    preview: { type: 'emoji', content: item.glyph, metadata: { Name: item.name, Shortcode: `:${item.shortcode}:`, CodePoint: codepoints.map(point => `U+${point}`).join(' ') } } };
}

export function createEmojiProvider(recordsByLocale, options = {}) {
  return { id: 'emoji', category: 'emoji', matches: query => /^\s*:/.test(query),
    search(query, signal) { return Promise.resolve(searchEmojiRecords(query, recordsByLocale, options, signal)); } };
}

export function createDefaultProviders({ apps = [], layoutQueries = [], appSearchCache = null, personalization = {}, clipboard = [], emojiRecords = {}, emoji = {}, files = [], filesQuery = '', webTemplate, webTitle, options = {} } = {}, scope = undefined) {
  const settings = Object.assign({}, spotlightOptionDefaults, options);
  // The host creates a new dispatcher for every wave. A scoped factory need not
  // snapshot data for categories the dispatcher cannot ask. Calls without a
  // scope still return the reusable, complete provider set.
  const allows = category => !scope || (scope === 'home' ? category === 'app'
    : scope === 'all' ? category !== 'clipboard' && category !== 'emoji' : category === scope);
  const providers = [];
  if (allows('calc') && settings.calculator !== false) providers.push(createMathProvider());
  if (allows('app')) providers.push(createAppsProvider(apps, layoutQueries, personalization, appSearchCache));
  if (allows('clipboard')) providers.push(createClipboardProvider(clipboard));
  if (allows('emoji')) providers.push(createEmojiProvider(emojiRecords, emoji));
  if (allows('file')) providers.push(createFilesProvider(files, filesQuery));
  if (allows('web') && settings.webSearch !== false) {
    const engine = webSearchEngines.find(item => item.id === settings.webEngine) || webSearchEngines[0];
    providers.push(createWebSearchProvider(webTemplate || engine.template, webTemplate ? undefined : engine.name, webTitle));
  }
  return providers;
}
