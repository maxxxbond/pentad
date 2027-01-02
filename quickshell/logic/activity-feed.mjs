// The Activity feed of the left panel: one list of what happened, newest first. It merges three
// sources that live apart:
//   jobs     - runs of a tool (jobs.mjs), started by a button or a drop;
//   changes  - settings saves from the change journal (change-journal.mjs) made outside a thread;
//   threads  - conversations with the assistant (assistant-threads.mjs), one row each;
// and puts a day row above every new day. Pure rules; features/sidebar/ActivityFeed.qml draws them.
import { catalogSettings } from './assistant-tools.mjs';
import { shown } from './assistant-conversation.mjs';
import { formatDate } from './i18n.mjs';

export const FEED_DAYS = 7;
const DAY = 24 * 60 * 60 * 1000;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && args[key] !== undefined ? String(args[key]) : match);

// Local midnight of the day `ms` falls on.
export function dayStart(ms) {
  const date = new Date(ms);
  return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
}

// 'Today', 'Yesterday' or the date ("December 14"), through `tr` (services.i18n) when given.
export function dayLabel(ms, now, text, tr) {
  const t = typeof text === 'function' ? text : english;
  const days = Math.round((dayStart(now) - dayStart(ms)) / DAY);
  if (days <= 0) return t('Today');
  if (days === 1) return t('Yesterday');
  return formatDate(tr, new Date(ms), dayStart(ms) < dayStart(now) - 300 * DAY, false);
}

let settingsCache = null;
function settingsByField() {
  if (settingsCache) return settingsCache;
  const map = {};
  for (const setting of catalogSettings()) {
    const field = String(setting.path).split('.')[0];
    const key = setting.document + '/' + field;
    (map[key] = map[key] || []).push(setting);
  }
  settingsCache = map;
  return map;
}

function optionText(setting, value, t) {
  if (setting && Array.isArray(setting.options)) {
    const index = setting.options.findIndex(option => JSON.stringify(option) === JSON.stringify(value));
    if (index >= 0 && typeof setting.optionLabels[index] === 'string') return t(setting.optionLabels[index]);
  }
  return shown(value, t);
}

// What one journal entry changed, as people name it: the setting's label and, for a plain value,
// "before → after". Entries that touch nothing the Settings window names (a widget's own layout,
// a moved window) give null: they stay in the journal but out of the feed.
export function describeChange(entry, text) {
  const t = typeof text === 'function' ? text : english;
  if (!isObject(entry) || !Array.isArray(entry.changes)) return null;
  const named = [];
  for (const change of entry.changes) {
    const settings = settingsByField()[entry.document + '/' + change.key] || [];
    if (settings.length) named.push({ change, setting: settings.find(setting => setting.path === change.key) || settings[0] });
  }
  if (!named.length) return null;
  const first = named[0];
  const plain = first.setting.path === first.change.key && !first.change.tooLarge
    && first.change.had !== false && first.change.removed !== true;
  return {
    label: t(first.setting.label),
    place: t(first.setting.sectionLabel || first.setting.pageLabel),
    detail: plain ? optionText(first.setting, first.change.before, t) + ' → ' + optionText(first.setting, first.change.after, t) : t('Changed'),
    more: named.length - 1,
    settingKey: first.setting.key,
  };
}

// Full list of what a reviewed settings write will restore. Even uncatalogued keys are
// identified; do not reduce a multi-key save to the first label and a count.
export function changeFacts(entry, text) {
  const t = typeof text === 'function' ? text : english;
  const raw = value => typeof value === 'string' ? value : JSON.stringify(value);
  return (entry?.changes || []).map(change => {
    const settings = settingsByField()[entry.document + '/' + change.key] || [];
    const exact = settings.find(s => s.path === change.key);
    const word = (value, absent) => absent ? t('Not set') : change.tooLarge ? t('Not recorded') :
      exact && (typeof value !== 'object' || value === null) ? optionText(exact, value, t) : raw(value) || '""';
    return { label: exact ? t(exact.label) : change.key, path: entry.document + '.' + change.key,
      before: word(change.before, change.had === false), after: word(change.after, change.removed === true),
      rawBefore: change.had === false ? t('Not set') : change.tooLarge ? t('Not recorded') : JSON.stringify(change.before),
      rawAfter: change.removed === true ? t('Not set') : change.tooLarge ? t('Not recorded') : JSON.stringify(change.after),
      known: !change.tooLarge };
  });
}
function jobTime(job) {
  return job.finishedAt || job.startedAt || job.createdAt || 0;
}

// The activity view's structural model depends on the local calendar day
// and on how its live "now" rows compare with fixed event timestamps. Build
// the sorted breakpoints only when the sources change, not on countdown ticks.
export function activityTimelineTimes(input) {
  const options = isObject(input) ? input : {};
  const times = new Set();
  const add = value => { if (Number.isFinite(value)) times.add(value); };
  for (const job of Array.isArray(options.jobs) ? options.jobs : [])
    if (isObject(job)) add(jobTime(job));
  for (const entry of Array.isArray(options.changes?.entries) ? options.changes.entries : [])
    if (isObject(entry)) add(entry.at);
  for (const thread of Array.isArray(options.threads) ? options.threads : [])
    if (isObject(thread)) add(thread.at || 0);
  return Array.from(times).sort((a,b) => a - b);
}

// A representative instant in the same local day, preserving <, = and >
// against every fixed event. This also handles future-dated data and backward
// clock jumps: a timestamp crossing invalidates the model just as midnight does.
// The live clock itself still drives relative labels and held countdowns.
export function activityTimelineTime(now, sortedTimes) {
  const day = dayStart(now);
  if (!Number.isFinite(day)) return now;
  const times = Array.isArray(sortedTimes) ? sortedTimes : [];
  let low = 0, high = times.length;
  while (low < high) {
    const mid = Math.floor((low + high) / 2);
    if (times[mid] < now) low = mid + 1;
    else high = mid;
  }
  if (times[low] === now) return now;
  const previous = low ? Math.floor(times[low - 1]) + 1 : day;
  return Math.min(now, Math.max(day, previous));
}

// Rows newest first. Working and waiting jobs and threads that need a click stay at the top.
// input: { jobs, changes (journal), threads (threadRows), now, days, text, tr }.
export function feedRows(input) {
  const options = isObject(input) ? input : {};
  const now = Number.isFinite(options.now) ? options.now : Date.now();
  const since = options.allDates === true ? -Infinity : dayStart(now) - ((Number.isInteger(options.days) && options.days > 0 ? options.days : FEED_DAYS) - 1) * DAY;
  const t = typeof options.text === 'function' ? options.text : english;
  const pinned = [];
  const dated = [];
  for (const job of Array.isArray(options.jobs) ? options.jobs : []) {
    if (!isObject(job) || typeof job.id !== 'string') continue;
    const active = job.state === 'queued' || job.state === 'running';
    const row = { kind: 'job', key: 'job:' + job.id, at: active ? now : jobTime(job), job };
    if (active) pinned.push(row);
    else if (row.at >= since) dated.push(row);
  }
  const journal = isObject(options.changes) && Array.isArray(options.changes.entries) ? options.changes.entries : [];
  for (const entry of journal) {
    // A thread's own changes are on its cards; an undo shows as the undone entry.
    if (!isObject(entry) || entry.conversation || entry.source === 'undo' || entry.source === 'assistant' || entry.at < since) continue;
    if (!Array.isArray(entry.changes) || !entry.changes.length) continue;
    const words = describeChange(entry, t) || (options.includeSessions === true && entry.source === 'settings' && entry.session
      ? { label: t(entry.label || 'Settings change'), detail: t('Changed'), place: '', more: 0, settingKey: '' } : null);
    if (!words) continue;
    dated.push({ kind: 'change', key: 'change:' + entry.id, at: entry.at, entry, label: words.label, place: words.place, detail: words.detail,
      more: words.more, settingKey: words.settingKey, undone: !!entry.undone, undoable: !entry.undone && !entry.changes.some(change => change.tooLarge) });
  }
  for (const thread of Array.isArray(options.threads) ? options.threads : []) {
    if (!isObject(thread) || typeof thread.id !== 'string') continue;
    const row = { kind: 'thread', key: 'thread:' + thread.id, at: thread.at || 0, thread };
    if (thread.status === 'needs' || thread.status === 'working') pinned.push(Object.assign(row, { at: now }));
    else if (row.at >= since) dated.push(row);
  }
  dated.sort((a, b) => b.at - a.at);
  const rows = [];
  if (pinned.length) rows.push({ kind: 'day', key: 'day:now', at: now, label: t('Now') });
  rows.push(...pinned);
  let lastDay = null;
  for (const row of dated) {
    const day = dayStart(row.at);
    if (day !== lastDay) {
      rows.push({ kind: 'day', key: 'day:' + day, at: day, label: dayLabel(row.at, now, t, options.tr) });
      lastDay = day;
    }
    rows.push(row);
  }
  return rows;
}

// The journal: the feed's rows with the routine folded away, so what is left reads at a glance.
//   - three or more runs of the same tool action in a row become one row ("Compress video · 8 files");
//   - three or more settings changes in a row become one row ("5 settings changed");
//   - a day before yesterday becomes its heading with a count ("December 12 · 9").
// What needs eyes never folds: a job that works, waits or stopped, a chat, and the newest row of
// all (the result of what was just done). `open` holds the keys of the rows the person unfolded;
// an unfolded row is followed by its members, each marked `nested`.
// options: { open: { [key]: true }, filter: 'all' | 'needs' | 'errors' | 'results', now, text, plural }.
export const JOURNAL_FILTERS = ['all', 'needs', 'errors', 'results'];
export const FOLD_FROM = 3;

const stopped = row => row.kind === 'job' && row.job.state !== 'done';
// Rows the person has to see whatever surrounds them.
export function isSignal(row) {
  if (!row) return false;
  if (row.kind === 'thread') return true;
  return stopped(row);
}

export function matchesFilter(row, filter) {
  if (!row || row.kind === 'day') return false;
  if (filter === 'needs') return row.kind === 'thread' ? row.thread.status === 'needs' || row.thread.status === 'working'
    : row.kind === 'job' && (row.job.state === 'queued' || row.job.state === 'running');
  // An idle conversation is neither a failed action nor a successful result on its own.
  const action = row.kind === 'thread' && row.thread.status === 'done' ? row.thread.journalAction : null;
  if (filter === 'errors') return row.kind === 'job' ? row.job.state === 'failed' || row.job.state === 'interrupted'
    : !!action && (action.state === 'failed' || action.state === 'expired');
  if (filter === 'results') return row.kind === 'job' ? row.job.state === 'done'
    : !!action && action.kind === 'change' && action.state === 'applied';
  return true;
}

// How many rows each filter would show, for the dots on the filter's choices.
export function filterCounts(rows) {
  const counts = { all: 0, needs: 0, errors: 0, results: 0 };
  for (const row of Array.isArray(rows) ? rows : [])
    for (const filter of JOURNAL_FILTERS) if (matchesFilter(row, filter)) counts[filter]++;
  return counts;
}

const foldKind = row => row.kind === 'change' ? 'change' : row.kind === 'job' && row.job.state === 'done'
  ? 'job:' + (row.job.actionId || row.job.label) : '';

function foldRow(kind, members, t, plural) {
  const first = members[0];
  if (kind === 'change')
    return { kind: 'fold', of: 'change', key: 'fold:' + first.key, at: first.at, count: members.length, members,
      title: plural(members.length, '{count} setting changed', '{count} settings changed') };
  const files = members.reduce((sum, row) => sum + Math.max(1, (row.job.outputs || []).length), 0);
  return { kind: 'fold', of: 'job', key: 'fold:' + first.key, at: first.at, count: members.length, members,
    title: t(first.job.label) + ' · ' + plural(files, '{count} file', '{count} files') };
}

export function journalRows(rows, options) {
  const input = isObject(options) ? options : {};
  const open = isObject(input.open) ? input.open : {};
  const filter = JOURNAL_FILTERS.includes(input.filter) ? input.filter : 'all';
  const now = Number.isFinite(input.now) ? input.now : Date.now();
  const t = typeof input.text === 'function' ? input.text : english;
  const plural = typeof input.plural === 'function' ? input.plural
    : (count, one, other) => english(count === 1 ? one : other, { count });
  const list = (Array.isArray(rows) ? rows : []).filter(row => row && (row.kind === 'day' || matchesFilter(row, filter)));
  const out = [];
  let newest = null;
  // One day at a time: its heading, then its rows.
  let index = 0;
  while (index < list.length) {
    const heading = list[index].kind === 'day' ? list[index++] : null;
    const day = [];
    while (index < list.length && list[index].kind !== 'day') day.push(list[index++]);
    if (!day.length) continue;
    const live = !!heading && heading.key === 'day:now';
    const old = !!heading && !live && heading.at < dayStart(now) - DAY;
    // The newest thing that ended is the result of what was just done: it stays a row of its own.
    if (!live && !newest) newest = day[0];
    const body = [];
    let run = [];
    let runKind = '';
    const flush = () => {
      if (run.length >= FOLD_FROM) {
        const fold = foldRow(runKind, run, t, plural);
        fold.open = !!open[fold.key];
        body.push(fold);
        if (fold.open) for (const member of run) body.push(Object.assign({}, member, { nested: true }));
      } else body.push(...run);
      run = [];
      runKind = '';
    };
    for (const row of day) {
      const kind = row === newest ? '' : foldKind(row);
      if (!kind || kind !== runKind) flush();
      if (kind) {
        run.push(row);
        runKind = kind;
      } else body.push(row);
    }
    flush();
    if (old && filter === 'all') {
      // An old day keeps only what stopped in sight; the rest waits behind its heading.
      const quiet = day.filter(row => !isSignal(row)).length;
      const isOpen = !!open[heading.key];
      if (quiet > 0) {
        out.push(Object.assign({}, heading, { count: quiet, folded: true, open: isOpen }));
        out.push(...(isOpen ? body : day.filter(isSignal)));
        continue;
      }
    }
    if (heading) out.push(heading);
    out.push(...body);
  }
  // A heading with nothing under it says nothing.
  return out.filter((row, at) => row.kind !== 'day' || row.folded || (out[at + 1] && out[at + 1].kind !== 'day'));
}

// "5.9 MB → 1.3 MB" as what it started from and what it came to, so a row can set the outcome apart.
export function factParts(fact) {
  const words = String(fact || '');
  const at = words.lastIndexOf(' → ');
  return at < 0 ? { lead: '', fact: words } : { lead: words.slice(0, at + 2), fact: words.slice(at + 3) };
}

// "now", "9m", "3h", "2d": the time at a row's edge, short enough to stand in a column.
export function shortAgo(elapsedMs, text) {
  const t = typeof text === 'function' ? text : english;
  const minutes = Math.floor(Math.max(0, elapsedMs) / 60000);
  if (minutes < 1) return t('now');
  if (minutes < 60) return t('{count}m', { count: minutes });
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return t('{count}h', { count: hours });
  return t('{count}d', { count: Math.floor(hours / 24) });
}
