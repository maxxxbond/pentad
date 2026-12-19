// The `threads` state document: the assistant's conversations, kept so a thread is still there after
// the shell restarts. Each thread is one conversation (assistant-conversation.mjs) plus the time it
// last changed. The title, status and recorded action for Activity are derived here too.
// Pure rules; services/Assistant.qml stores the conversations.

import { cleanResponse } from './assistant-response.mjs';
import { undoPlan } from './change-journal.mjs';

export const threadsDefaults = Object.freeze({ schemaVersion: 1, threads: Object.freeze([]) });
export const MAX_THREADS = 30;
// One thread on disk: its newest items and model turns, within this many characters.
export const MAX_STORED_ITEMS = 120;
export const MAX_THREAD_BYTES = 32 * 1024;
// The whole document stays well under the file helper's 1 MiB limit.
export const MAX_BYTES = 640 * 1024;
export const MAX_TITLE = 60;
const MAX_TEXT = 16 * 1024;
const MAX_HISTORY = 24;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const idPattern = /^[a-z0-9-]{1,40}$/;
const itemKinds = ['user', 'assistant', 'note', 'change', 'confirm', 'verdict'];
const roles = ['user', 'assistant'];
// A click on these could reach a process or the session that are gone after a restart.
const perishable = ['process.stop', 'session.reboot'];
const time = value => Number.isFinite(value) && value > 0 ? Math.round(value) : 0;
const firstLine = value => String(value || '').split('\n').map(line => line.trim()).find(Boolean) || '';

function shorten(value, limit) {
  const text = String(value || '').replace(/[\x00-\x1f\x7f]+/g, ' ').replace(/\s+/g, ' ').trim();
  return text.length > limit ? text.slice(0, limit - 1).replace(/\s+$/, '') + '…' : text;
}

// The thread's name: its first message, on one line.
export function threadTitle(conversation) {
  const first = isObject(conversation) && Array.isArray(conversation.items)
    ? conversation.items.find(item => item.kind === 'user' && String(item.text).trim()) : null;
  return first ? shorten(firstLine(first.text), MAX_TITLE) : '';
}

const actionInProgress = item => (item.kind === 'change' && item.state === 'saving')
  || (item.kind === 'confirm' && item.state === 'running');

// 'needs'   - a card waits for a click, or a held change counts down;
// 'working' - an answer or action is in progress;
// 'done'    - idle, not necessarily a successful action; 'empty' - nothing said yet.
export function threadStatus(conversation, busy) {
  if (!isObject(conversation) || !Array.isArray(conversation.items) || !conversation.items.length) return busy ? 'working' : 'empty';
  if (conversation.items.some(item => item.kind === 'confirm' && item.state === 'waiting'
      || item.kind === 'change' && item.state === 'held')) return 'needs';
  return busy || conversation.items.some(actionInProgress) ? 'working' : 'done';
}

// The one line under the title: what waits, or the newest thing said.
export function threadSummary(conversation, text) {
  const t = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
    args && args[key] !== undefined ? String(args[key]) : match);
  if (!isObject(conversation) || !Array.isArray(conversation.items)) return '';
  const items = conversation.items;
  const waiting = items.find(item => item.kind === 'confirm' && item.state === 'waiting');
  if (waiting) return shorten(waiting.title, 80);
  const held = items.find(item => item.kind === 'change' && item.state === 'held');
  if (held) return t('Goes back by itself: {label}', { label: held.label });
  for (let index = items.length - 1; index >= 0; index--) {
    const item = items[index];
    if (item.kind === 'assistant' || item.kind === 'note') return shorten(firstLine(item.text), 80);
  }
  return '';
}

// The first thing in the thread that waits for the person, for buttons on its feed row:
// { kind: 'confirm' | 'held', cardId, action, title, detail, label, before, after, until }, drawn
// on the feed as the same card the chat shows.
export function pendingCard(conversation) {
  if (!isObject(conversation) || !Array.isArray(conversation.items)) return null;
  for (const item of conversation.items) {
    if (item.kind === 'confirm' && item.state === 'waiting')
      return { kind: 'confirm', cardId: item.id, action: item.action, title: String(item.title || ''), detail: String(item.detail || ''), label: '' };
    if (item.kind === 'change' && item.state === 'held')
      return { kind: 'held', cardId: item.id, action: null, title: '', detail: '', label: String(item.label || ''), before: item.before, after: item.after, until: item.until || 0, entries: item.entries || [] };
  }
  return null;
}

// How many of the thread's changes are still in place.
export function appliedChanges(conversation) {
  return isObject(conversation) && Array.isArray(conversation.items)
    ? conversation.items.filter(item => item.kind === 'change' && (item.state === 'applied' || item.state === 'held')).length : 0;
}

function trimmed(conversation) {
  let items = conversation.items.slice(-MAX_STORED_ITEMS);
  let history = conversation.history.slice(-MAX_HISTORY);
  const size = () => JSON.stringify(items).length + JSON.stringify(history).length;
  while (history.length > 2 && size() > MAX_THREAD_BYTES) history = history.slice(2);
  while (items.length > 1 && size() > MAX_THREAD_BYTES) items = items.slice(1);
  // A model conversation starts with the person.
  while (history.length && history[0].role !== 'user') history = history.slice(1);
  return Object.assign({}, conversation, { items, history });
}

// Puts a conversation into the store, newest first; the oldest threads past MAX_THREADS go.
export function storeThread(store, conversation, now) {
  const current = parseThreads(store);
  if (!isObject(conversation) || !idPattern.test(String(conversation.id))) return current;
  const others = current.threads.filter(thread => thread.id !== conversation.id);
  if (!Array.isArray(conversation.items) || !conversation.items.length) return Object.assign({}, current, { threads: others });
  const thread = trimmed(Object.assign({}, conversation, { updated: time(now) || time(conversation.updated) }));
  let threads = [thread].concat(others).slice(0, MAX_THREADS);
  while (threads.length > 1 && JSON.stringify(threads).length > MAX_BYTES) threads = threads.slice(0, -1);
  return Object.assign({}, current, { threads });
}

export function removeThread(store, id) {
  const current = parseThreads(store);
  return Object.assign({}, current, { threads: current.threads.filter(thread => thread.id !== id) });
}

function cleanItem(item, conversationId) {
  if (!isObject(item) || !itemKinds.includes(item.kind) || typeof item.id !== 'string' || !item.id.startsWith(conversationId + '-')) return null;
  const next = Object.assign({}, item);
  if (next.text !== undefined) next.text = String(next.text).slice(0, MAX_TEXT);
  if (next.kind === 'change') {
    if (!Array.isArray(next.entries) || !next.entries.every(id => typeof id === 'string' && idPattern.test(id))) next.entries = [];
    // Nothing counts down after a restart; a save that never answered did not happen as far as we know.
    if (next.state === 'held') next.state = 'applied';
    if (next.state === 'saving') next.state = 'failed';
    next.until = 0;
  }
  if (next.kind === 'confirm') {
    if (!isObject(next.action) || typeof next.action.name !== 'string') return null;
    if (next.state === 'waiting' && perishable.includes(next.action.name)) next.state = 'expired';
    if (next.state === 'running') next.state = 'expired';
  }
  return next;
}

function cleanThread(thread) {
  if (!isObject(thread) || typeof thread.id !== 'string' || !idPattern.test(thread.id)) return null;
  const items = (Array.isArray(thread.items) ? thread.items : []).map(item => cleanItem(item, thread.id)).filter(Boolean);
  if (!items.length) return null;
  const history = (Array.isArray(thread.history) ? thread.history : [])
    .filter(turn => isObject(turn) && roles.includes(turn.role) && typeof turn.content === 'string')
    .map(turn => ({ role: turn.role, content: turn.content.slice(0, MAX_TEXT) }));
  const result = {
    id: thread.id, started: time(thread.started), updated: time(thread.updated), items, history,
    tainted: thread.tainted === true,
    changes: (Array.isArray(thread.changes) ? thread.changes : []).filter(Number.isFinite).slice(-50),
    caseId: typeof thread.caseId === 'string' && idPattern.test(thread.caseId) ? thread.caseId : '',
    serial: Number.isInteger(thread.serial) && thread.serial >= items.length ? thread.serial : items.length + 1,
  };
  const response = cleanResponse(thread.response);
  if (Object.keys(response).length) result.response = response;
  return result;
}

// Reads a stored document; threads that do not fit the shape are dropped one by one.
export function parseThreads(input) {
  if (!isObject(input) || input.schemaVersion !== 1 || !Array.isArray(input.threads)) return { schemaVersion: 1, threads: [] };
  const seen = new Set();
  const threads = [];
  for (const thread of input.threads) {
    const clean = cleanThread(thread);
    if (!clean || seen.has(clean.id)) continue;
    seen.add(clean.id);
    threads.push(clean);
  }
  threads.sort((a, b) => b.updated - a.updated);
  return { schemaVersion: 1, threads: threads.slice(0, MAX_THREADS) };
}

// Show one real action in the overview. A pending question or timed change has its own controls;
// it takes precedence over this preview. A confirm form is not a receipt: settings.set is
// acknowledged before its save finishes, jobs have their own journal rows, and a detached
// system action can be dispatched without any confirmation that it completed.
function journalAction(items) {
  let latest = null;
  for (let index = items.length - 1; index >= 0; index--) {
    const item = items[index];
    let action = null;
    if (item.kind === 'change' && ['saving', 'applied', 'failed', 'undone'].includes(item.state)) {
      action = { kind: 'change', cardId: item.id, state: item.state, label: shorten(item.label, 120),
        before: item.before, after: item.after, entries: item.entries || [], note: shorten(item.message, 120) };
    } else if (item.kind === 'confirm' && ['running', 'failed', 'declined', 'expired'].includes(item.state)) {
      action = { kind: 'confirm', cardId: item.id, state: item.state, label: shorten(item.title, 120) };
    }
    if (!action || !action.label) continue;
    if (actionInProgress(item)) return action;
    if (!latest) latest = action;
  }
  return latest;
}

// Offer Undo only for the card's own surviving, reversible journal entries. Use the same
// conflict check as a real Undo, limited to this card's entries rather than the whole journal.
// A later edit must not be overwritten. The full view can handle a possible partial rollback.
export function journalUndoAvailability(threadId, cardId, ids, documents) {
  if (!threadId || !cardId || !Array.isArray(ids) || !ids.length
      || !documents || !documents.changes || !Array.isArray(documents.changes.entries)) return 'unavailable';
  const wanted = new Set(ids);
  const journal = documents.changes;
  const entries = journal.entries.filter(entry => entry && wanted.has(entry.id) && entry.source === 'assistant'
    && entry.conversation === threadId && entry.card === cardId);
  if (entries.length !== wanted.size) return 'unavailable';
  const plan = undoPlan(Object.assign({}, journal, { entries }), ids, documents);
  if (plan.conflicts.length) return 'conflict';
  return plan.undone.length === wanted.size ? 'ready' : 'unavailable';
}

// Rows for the thread list and the feed, newest first.
export function threadRows(conversations, busy, text) {
  const all = isObject(conversations) ? Object.keys(conversations).map(id => conversations[id]) : [];
  return all.filter(conversation => isObject(conversation) && Array.isArray(conversation.items) && conversation.items.length)
    .map(conversation => {
      const working = !!(isObject(busy) && busy[conversation.id]);
      const status = threadStatus(conversation, working);
      const action = journalAction(conversation.items);
      return {
        id: conversation.id,
        at: time(conversation.updated) || time(conversation.started),
        title: threadTitle(conversation),
        status,
        summary: status === 'working' ? action ? action.label : '' : threadSummary(conversation, text),
        changes: appliedChanges(conversation),
        pending: pendingCard(conversation),
        tainted: conversation.tainted === true,
        journalAction: action,
      };
    })
    .sort((a, b) => b.at - a.at);
}

// Partition the same feed rows for both the list and the composer badges. Each thread has one
// status: threadStatus already gives waiting/held priority over an in-flight reply.
export function groupThreadRows(threads) {
  const groups = { needs: [], working: [], done: [] };
  for (const row of Array.isArray(threads) ? threads : []) {
    if (row && (row.status === 'needs' || row.status === 'working' || row.status === 'done'))
      groups[row.status].push(row);
  }
  return groups;
}
