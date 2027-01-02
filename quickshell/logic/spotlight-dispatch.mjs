import { detectIntent, MAX_SPOTLIGHT_QUERY_LENGTH } from './spotlight-intent.mjs';

export function createSearchDispatcher(providers = []) {
  let active = null;
  return {
    cancel: function() {
      if (active) active.aborted = true;
      active = null;
    },
    query: function(rawQuery, browseApps) {
      browseApps = !!browseApps;
      if (active) active.aborted = true;
      const signal = { aborted: false };
      active = signal;
      const query = typeof rawQuery === 'string' ? rawQuery.trim().slice(0, MAX_SPOTLIGHT_QUERY_LENGTH) : '';
      if (!query && !browseApps) return Promise.resolve([]);
      const intent = detectIntent(query);
      const candidates = providers.filter(provider => {
        if (!provider || !provider.category) return false;
        if (!query && browseApps) return provider.category === 'app' && typeof provider.browse === 'function';
        if (intent.mode !== 'all' && provider.category !== intent.mode) return false;
        try { return typeof provider.matches === 'function' && provider.matches(query); }
        catch (error) { return false; }
      });
      const tasks = candidates.map(provider => Promise.resolve().then(function() {
        if (signal.aborted) return [];
        return !query && browseApps ? provider.browse(signal) : provider.search(query, signal);
      }).then(function(results) { return Array.isArray(results) ? results.slice(0, 500) : []; }, function(error) { return []; }));
      return Promise.all(tasks).then(function(batches) {
        if (signal.aborted) return [];
        const results = [];
        for (const batch of batches) for (const result of batch) results.push(result);
        return results.sort((a, b) => b.score - a.score);
      });
    },
  };
}

export const emptyHistory = () => ({ version: 1, pinned: [], recent: [] });
const MAX_RECENT = 200;
// Only applications can be pinned; applications, commands, source items and files are remembered
// for ranking. Windows and one-off results (a calculation, a typed shell command) are not.
const pinnable = id => typeof id === 'string' && id.startsWith('app-') && id.length < 512;
export const remembered = id => typeof id === 'string' && id.length < 512
  && /^(?:app|cmd|src|file)-/.test(id) && id !== 'cmd-run' && id !== 'cmd-run-terminal';

export function moveGridSelection(index, count, columns, direction) {
  if (count <= 0) return 0;
  columns = Math.max(1, Math.floor(columns));
  index = Math.max(0, Math.min(count - 1, index));
  if (direction === 'left') return Math.max(0, index - 1);
  if (direction === 'right') return Math.min(count - 1, index + 1);
  if (direction === 'up') return index < columns ? index : index - columns;
  if (direction === 'down') return Math.floor(index / columns) >= Math.floor((count - 1) / columns)
    ? index : Math.min(count - 1, index + columns);
  return index;
}

// Return to the tile the keyboard left, even if its column moved during a refresh.
export function restoreHomeTile(results, tileCount, bookmark) {
  const tiles = results.slice(0, tileCount);
  const byId = bookmark.id ? tiles.findIndex(item => item.id === bookmark.id) : -1;
  return byId >= 0 ? byId : Math.max(0, Math.min(tiles.length - 1, bookmark.index));
}

export function parseHistory(text) {
  const empty = emptyHistory();
  if (typeof text !== 'string' || text.length > 262144) return empty;
  try {
    const value = JSON.parse(text);
    if (!value || typeof value !== 'object' || Array.isArray(value) || value.version !== 1) return empty;
    const pinned = [];
    if (Array.isArray(value.pinned)) {
      for (const id of value.pinned) if (pinnable(id) && !pinned.includes(id) && pinned.length < 40) pinned.push(id);
    }
    const byId = new Map();
    if (Array.isArray(value.recent)) for (const item of value.recent) {
      if (!item || !remembered(item.id) || !Number.isSafeInteger(item.count) || item.count <= 0
          || !Number.isFinite(item.used) || item.used < 0) continue;
      byId.set(item.id, { id: item.id, count: Math.min(10000, item.count), used: item.used });
    }
    const recent = [];
    byId.forEach(item => recent.push(item));
    recent.sort((a, b) => b.used - a.used);
    return { version: 1, pinned, recent: recent.slice(0, MAX_RECENT) };
  } catch (error) { return empty; }
}

export function togglePinned(history, id) {
  if (!pinnable(id)) return history;
  const pinned = history.pinned.includes(id) ? history.pinned.filter(value => value !== id) : history.pinned.concat([id]).slice(-40);
  return Object.assign({}, history, { pinned });
}

export function recordLaunch(history, id, now = Date.now()) {
  if (!remembered(id) || !Number.isFinite(now) || now < 0) return history;
  const old = history.recent.find(item => item.id === id);
  const recent = [{ id, count: Math.min(10000, (old?.count || 0) + 1), used: now }]
    .concat(history.recent.filter(item => item.id !== id)).slice(0, MAX_RECENT);
  return Object.assign({}, history, { recent });
}

// Frecency: how often a result was chosen, faded by how long ago. A result used every day keeps
// its lead; one used often a month ago gives way to what is used now. Half-life of two weeks.
const HALF_LIFE = 14 * 24 * 3600 * 1000;
export function frecency(entry, now = Date.now()) {
  if (!entry || !(entry.count > 0)) return 0;
  const age = Math.max(0, now - (Number(entry.used) || 0));
  return Math.min(8, Math.log2(entry.count + 1) * 2) * Math.pow(0.5, age / HALF_LIFE);
}

export function usageRanking(history, now = Date.now()) {
  const usage = Object.create(null), pins = Object.create(null), scores = Object.create(null);
  for (const entry of history?.recent || []) {
    usage[entry.id] = entry;
    scores[entry.id] = frecency(entry, now);
  }
  // Optional derived, local game activity is deliberately separate from launch counts.
  for (const [id, bonus] of Object.entries(history?.gameActivity || {}))
    if (Number.isFinite(bonus) && bonus > 0) scores[id] = Math.max(scores[id] || 0, Math.min(8, bonus));
  (history?.pinned || []).forEach((id, index) => { pins[id] = index; });
  return {
    preferred: id => pins[id] !== undefined || usage[id] !== undefined || scores[id] > 0,
    bonus: id => (pins[id] !== undefined ? 6 : 0) + (scores[id] || 0),
    homeOrder(a, b) {
      const ap = pins[a.id], bp = pins[b.id];
      if (ap !== undefined || bp !== undefined) return ap === undefined ? 1 : bp === undefined ? -1 : ap - bp;
      return (scores[b.id] || 0) - (scores[a.id] || 0)
        || (usage[b.id]?.used || 0) - (usage[a.id]?.used || 0)
        || Number(!!b.homeShortcut) - Number(!!a.homeShortcut)
        || a.title.localeCompare(b.title) || a.id.localeCompare(b.id);
    },
  };
}

// Compare the same four precedence buckets as before; layout is secondary.
const resultPriority = category => category === 'calc' ? 0
  : category === 'assistant' ? 3 : category === 'web' ? 2 : 1;

function compareResultRows(ranking, a, b) {
  const order = resultPriority(a.category) - resultPriority(b.category);
  if (order) return order;
  if (!!a.layoutQuery !== !!b.layoutQuery) return a.layoutQuery ? 1 : -1;
  return b.score + ranking.bonus(b.id) - a.score - ranking.bonus(a.id);
}

export function rankResults(results, history, home = false, now = Date.now()) {
  const ranking = usageRanking(history, now);
  if (home) return results.slice().sort(ranking.homeOrder);
  // Sort-only keys are local to this operation, never stored on a result or in history.
  const ranked = [];
  for (let i = 0; i < results.length; i++) {
    const row = results[i];
    // Preserve native sort behavior for sparse/malformed lists as well.
    if (row == null) return groupedByKind(results.slice().sort((a, b) => compareResultRows(ranking, a, b)));
    ranked.push({ row, priority: resultPriority(row.category), layout: !!row.layoutQuery,
      bonus: ranking.bonus(row.id) });
  }
  ranked.sort((a, b) => {
    if (a.priority !== b.priority) return a.priority - b.priority;
    if (a.layout !== b.layout) return a.layout ? 1 : -1;
    // Keep the original arithmetic order, including ties and fractional scores.
    return b.row.score + b.bonus - a.row.score - a.bonus;
  });
  return groupedByKind(ranked.map(entry => entry.row));
}

// The list shows a heading wherever the kind of result changes, so a ranking that interleaves
// kinds (an app, a window, then more apps) would repeat a heading. Keep each kind together, in
// the order of its best result, and keep the ranking inside each kind.
function groupedByKind(ranked) {
  const groups = new Map();
  let suggestions = 0;
  for (const result of ranked) {
    if (result?.layoutQuery && ++suggestions > 5) continue;
    // Keep suggestions separate: grouping them with direct apps would move them
    // above files or windows matching exactly what the user typed.
    const key = result?.layoutQuery ? 'layout:' + result.layoutQuery
      : result?.category === 'source' ? `source:${result.group || ''}` : String(result?.category || '');
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(result);
  }
  // Not Array.prototype.flat: the QML engine does not have it.
  const grouped = [];
  for (const group of groups.values()) for (const result of group) grouped.push(result);
  return grouped;
}

export class LauncherSession {
  constructor() {
    this.session = 0;
    this.revision = 0;
    this.opened = false;
    this.action = null;
    this.results = [];
    this.selected = 0;
    this.pending = false;
  }
  open() { this.session++; this.opened = true; this.reset(); }
  close() { this.session++; this.opened = false; this.reset(); }
  reset() { this.revision++; this.results = []; this.selected = 0; this.pending = false; this.action = null; }
  token() { return { session: this.session, revision: this.revision }; }
  live(token) { return this.opened && token.session === this.session; }
  current(token) { return this.live(token) && token.revision === this.revision; }
  beginQuery() { this.revision++; this.pending = true; return this.token(); }
  accept(token, results) {
    if (!this.current(token) || !Array.isArray(results)) return false;
    const previous = this.selectedResult?.id;
    this.results = results.slice(0, 500);
    this.selected = Math.max(0, this.results.findIndex(item => item.id === previous));
    this.pending = false;
    return true;
  }
  get selectedResult() { return this.results[this.selected]; }
  get actionPending() { return this.action !== null; }
  move(delta) {
    if (!this.results.length || this.pending || !Number.isInteger(delta)) return;
    this.selected = ((this.selected + delta) % this.results.length + this.results.length) % this.results.length;
  }
  beginAction() {
    if (!this.opened || this.pending || this.action || !this.selectedResult) return null;
    this.action = this.token();
    return this.action;
  }
  endAction(token) {
    if (this.action !== token) return false;
    this.action = null;
    return this.current(token);
  }
}
