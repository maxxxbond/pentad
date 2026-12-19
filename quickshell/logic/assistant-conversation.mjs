// One assistant conversation: what the person sees (`items`) and what the model is sent
// (`history`). Items are messages and cards the shell draws from structured actions:
//   { kind: 'user' | 'assistant' | 'note', text }
//   { kind: 'change', id, key, label, before, after, state: 'applied' | 'undone' | 'failed', entries: [ids] }
//   { kind: 'confirm', id, action: { name, args }, title, detail, state: 'waiting' | 'done' | 'declined' | 'failed', message? }
//   { kind: 'verdict', id, caseId, attemptId, label, state: 'pending' | 'helped' | 'no-change' | 'worse' }
// Pure rules; services/Assistant.qml keeps the conversations.
import { systemPrompt } from './assistant-tools.mjs';
import { cleanResponse, responseHistoryLimits } from './assistant-response.mjs';

export const MAX_ITEMS = 200;
export const MAX_HISTORY = 24;
export const MAX_HISTORY_CHARS = 48 * 1024;
export const MAX_TEXT = 16 * 1024;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const clip = (value, limit) => String(value === undefined || value === null ? '' : value).slice(0, limit || MAX_TEXT);

export function newConversation(id, now) {
  return { id, started: Number.isFinite(now) ? now : 0, items: [], history: [], tainted: false, changes: [], caseId: '', serial: 0 };
}

function withItem(conversation, item) {
  const items = conversation.items.concat([item]).slice(-MAX_ITEMS);
  return Object.assign({}, conversation, { items, serial: conversation.serial + 1 });
}

export function nextItemId(conversation) {
  return `${conversation.id}-${(conversation.serial + 1).toString(36)}`;
}

// The person's words. `outside` marks text that came from somewhere else (a file, a notification,
// a page): the conversation becomes tainted for good.
// Two turns of the same role in a row become one: some providers refuse them.
function appendHistory(history, role, content) {
  const last = history[history.length - 1];
  if (last && last.role === role) return history.slice(0, -1).concat([{ role, content: `${last.content}\n\n${content}` }]);
  return history.concat([{ role, content }]);
}

export function addUser(conversation, text, outside) {
  const next = withItem(conversation, { kind: 'user', id: nextItemId(conversation), text: clip(text) });
  next.history = appendHistory(conversation.history, 'user', clip(text));
  if (outside === true) next.tainted = true;
  return next;
}

// The model's answer: `raw` goes back to the model as it was, `say` is shown.
export function addAssistant(conversation, raw, say) {
  let next = conversation;
  if (String(say).trim()) next = withItem(next, { kind: 'assistant', id: nextItemId(next), text: clip(say) });
  else next = Object.assign({}, next);
  next.history = appendHistory(conversation.history, 'assistant', clip(raw));
  return next;
}

export function addResults(conversation, message, tainting) {
  const next = Object.assign({}, conversation, { history: appendHistory(conversation.history, 'user', clip(message, 16000)) });
  if (tainting === true) next.tainted = true;
  return next;
}

export function addNote(conversation, text) {
  return withItem(conversation, { kind: 'note', id: nextItemId(conversation), text: clip(text, 600) });
}

export function addCard(conversation, card) {
  return withItem(conversation, Object.assign({ id: nextItemId(conversation) }, card));
}

export function updateCard(conversation, id, patch) {
  return Object.assign({}, conversation, { items: conversation.items.map(item => item.id === id ? Object.assign({}, item, patch) : item) });
}

export function findCard(conversation, id) {
  return conversation.items.find(item => item.id === id) || null;
}

export function noteChange(conversation, now) {
  return Object.assign({}, conversation, { changes: conversation.changes.concat([now]).slice(-100) });
}

// What the model is sent: the instructions and the newest turns that fit.
export function modelMessages(conversation, context = {}) {
  const kept = [];
  let size = 0;
  const limit = responseHistoryLimits[cleanResponse(conversation.response).history || 'full'];
  for (let index = conversation.history.length - 1; index >= 0 && kept.length < limit; index--) {
    const message = conversation.history[index];
    size += message.content.length;
    if (size > MAX_HISTORY_CHARS && kept.length) break;
    kept.unshift(message);
  }
  // A conversation never starts with the model's own turn.
  while (kept.length && kept[0].role !== 'user') kept.shift();
  return [{ role: 'system', content: systemPrompt({ tainted: conversation.tainted, localFileCount: context.localFileCount }) }].concat(kept);
}

// The card text for an action that waits for a click, built from the action itself.
export function confirmText(action, context, text) {
  const t = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (_, key) => isObject(args) && key in args ? args[key] : '');
  const info = isObject(context) ? context : {};
  if (action.name === 'tools.open')
    return { title: t('Open {tool}', { tool: t(info.tool || 'Tool') }), detail: t('Open this tool in the left panel.') };
  if (action.name === 'tools.run') {
    const name = t(info.label || 'Run');
    const format = info.format ? String(info.format).toUpperCase() : '';
    return { title: format ? t('{action} to {format}', { action: name, format }) : name,
      detail: t('Use attached files or choose them now. The originals stay unchanged.') };
  }
  if (action.name === 'settings.set') {
    return { title: t('Change {label}', { label: t(info.label || action.args.key) }),
      detail: t('{before} → {after}', { before: shown(info.before, t), after: shown(action.args.value, t) }) };
  }
  if (action.name === 'process.stop')
    return { title: action.args.force ? t('Force {name} to quit', { name: clip(action.args.name, 15) }) : t('Close {name}', { name: clip(action.args.name, 15) }),
      detail: action.args.force ? t('Unsaved work in it is lost.') : t('The app is asked to close and may ask to save first.') };
  if (action.name === 'session.reboot')
    return { title: t('Restart the computer'), detail: t('Save your work first. Open apps close.') };
  return { title: t(action.name), detail: '' };
}

export function shown(value, t) {
  if (value === true) return t('On');
  if (value === false) return t('Off');
  if (value === undefined || value === null || value === '') return '—';
  return clip(typeof value === 'string' ? value : JSON.stringify(value), 80);
}

// The word on a confirm card's button: what happens on the click, never the model's own text.
export function confirmVerb(action, text) {
  const t = typeof text === 'function' ? text : source => String(source);
  if (!isObject(action)) return t('Allow');
  if (action.name === 'tools.open') return t('Open');
  if (action.name === 'tools.run') return t('Run');
  if (action.name === 'settings.set') return t('Change');
  if (action.name === 'process.stop') return isObject(action.args) && action.args.force ? t('Force quit') : t('Close', { context: 'close an app' });
  if (action.name === 'session.reboot') return t('Restart');
  return t('Allow');
}
