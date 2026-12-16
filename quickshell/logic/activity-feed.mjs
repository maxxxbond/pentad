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

function jobTime(job) {
  return job.finishedAt || job.startedAt || job.createdAt || 0;
}

// Rows newest first. Working and waiting jobs and threads that need a click stay at the top.
// input: { jobs, changes (journal), threads (threadRows), now, days, text, tr }.
export function feedRows(input) {
  const options = isObject(input) ? input : {};
  const now = Number.isFinite(options.now) ? options.now : Date.now();
  const since = dayStart(now) - ((Number.isInteger(options.days) && options.days > 0 ? options.days : FEED_DAYS) - 1) * DAY;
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
    const words = describeChange(entry, t);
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

// The one thing the resting sheet shows above the search: a thread that waits for a click first,
// then the newest result nobody looked at.
export function restingPeek(threads, unseenJobs) {
  const waiting = (Array.isArray(threads) ? threads : []).find(thread => thread.status === 'needs');
  if (waiting) return { kind: 'thread', thread: waiting };
  const jobs = Array.isArray(unseenJobs) ? unseenJobs : [];
  return jobs.length ? { kind: 'job', job: jobs[jobs.length - 1], count: jobs.length } : null;
}

// The feed reads like a chat: the newest at the bottom, next to the field. A list laid out bottom
// to top takes the rows newest first, so each day's heading moves after its rows (it then stands
// above them on screen).
export function chatOrder(rows) {
  const out = [];
  let heading = null;
  let group = [];
  const flush = () => {
    out.push(...group);
    if (heading) out.push(heading);
    heading = null;
    group = [];
  };
  for (const row of Array.isArray(rows) ? rows : []) {
    if (row && row.kind === 'day') {
      flush();
      heading = row;
    } else group.push(row);
  }
  flush();
  return out;
}
