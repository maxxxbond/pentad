import test from 'node:test';
import assert from 'node:assert/strict';
import * as Talk from '../../quickshell/logic/assistant-conversation.mjs';
import * as Threads from '../../quickshell/logic/assistant-threads.mjs';
import { recordSave } from '../../quickshell/logic/change-journal.mjs';

function conversation(id = 'a1') {
  let c = Talk.newConversation(id, 1000);
  c = Talk.addUser(c, '  the screen is too bright at night\nand more', false);
  c = Talk.addAssistant(c, '{"say":"Done"}', 'Done, it turns dark at 19:00.');
  return c;
}

test('title is the first message on one line, cut with an ellipsis', () => {
  assert.equal(Threads.threadTitle(conversation()), 'the screen is too bright at night');
  let c = Talk.addUser(Talk.newConversation('a2', 0), 'x'.repeat(200), false);
  const title = Threads.threadTitle(c);
  assert.equal(title.length, Threads.MAX_TITLE);
  assert.ok(title.endsWith('…'));
  assert.equal(Threads.threadTitle(Talk.newConversation('a3', 0)), '');
});

test('status: a waiting card or a held change needs the person', () => {
  const c = conversation();
  assert.equal(Threads.threadStatus(c, false), 'done');
  assert.equal(Threads.threadStatus(c, true), 'working');
  assert.equal(Threads.threadStatus(Talk.newConversation('a9', 0), false), 'empty');
  const waiting = Talk.addCard(c, { kind: 'confirm', action: { name: 'process.stop', args: {} }, title: 'Close Steam', state: 'waiting' });
  assert.equal(Threads.threadStatus(waiting, true), 'needs');
  assert.equal(Threads.threadSummary(waiting), 'Close Steam');
  const held = Talk.addCard(c, { kind: 'change', label: 'Refresh rate', state: 'held', entries: [] });
  assert.equal(Threads.threadStatus(held, false), 'needs');
  assert.equal(Threads.threadSummary(held), 'Goes back by itself: Refresh rate');
  assert.equal(Threads.threadSummary(c), 'Done, it turns dark at 19:00.');
});

test('store keeps newest first, drops empty threads and the oldest past the limit', () => {
  let store = Threads.threadsDefaults;
  for (let index = 0; index < Threads.MAX_THREADS + 5; index++) store = Threads.storeThread(store, conversation('t' + index), 1000 + index);
  assert.equal(store.threads.length, Threads.MAX_THREADS);
  assert.equal(store.threads[0].id, 't' + (Threads.MAX_THREADS + 4));
  store = Threads.storeThread(store, Talk.newConversation('t34', 0), 5000);
  assert.ok(!store.threads.some(thread => thread.id === 't34'));
  store = Threads.removeThread(store, 't33');
  assert.ok(!store.threads.some(thread => thread.id === 't33'));
});

test('a stored thread stays within its size and starts the model turns with the person', () => {
  let c = conversation('big');
  for (let index = 0; index < 60; index++) {
    c = Talk.addUser(c, 'question '.repeat(400), false);
    c = Talk.addAssistant(c, 'answer '.repeat(400), 'ok');
  }
  const stored = Threads.storeThread(Threads.threadsDefaults, c, 10).threads[0];
  assert.ok(JSON.stringify(stored.items).length + JSON.stringify(stored.history).length <= Threads.MAX_THREAD_BYTES);
  assert.equal(stored.history[0].role, 'user');
});

test('after a restart nothing counts down and process cards expire', () => {
  let c = conversation('r1');
  c = Talk.addCard(c, { kind: 'change', label: 'Rate', state: 'held', until: 99, entries: ['c1-1'] });
  c = Talk.addCard(c, { kind: 'change', label: 'Theme', state: 'saving', entries: [] });
  c = Talk.addCard(c, { kind: 'confirm', action: { name: 'process.stop', args: { pid: 4 } }, title: 'Close', state: 'waiting' });
  c = Talk.addCard(c, { kind: 'confirm', action: { name: 'settings.set', args: { key: 'k', value: 1 } }, title: 'Change', state: 'waiting' });
  const parsed = Threads.parseThreads(JSON.parse(JSON.stringify(Threads.storeThread(null, c, 5))));
  const items = parsed.threads[0].items;
  assert.equal(items.find(item => item.label === 'Rate').state, 'applied');
  assert.equal(items.find(item => item.label === 'Theme').state, 'failed');
  assert.equal(items.find(item => item.title === 'Close').state, 'expired');
  assert.equal(items.find(item => item.title === 'Change').state, 'waiting');
});

test('parse drops foreign and broken threads and items', () => {
  const parsed = Threads.parseThreads({ schemaVersion: 1, threads: [
    { id: 'Bad Id', items: [{ kind: 'user', id: 'x-1', text: 'hi' }] },
    { id: 'ok', updated: 3, items: [{ kind: 'user', id: 'ok-1', text: 'hi' }, { kind: 'shell', id: 'ok-2' }, { kind: 'user', id: 'other-1', text: 'x' }],
      history: [{ role: 'system', content: 'evil' }, { role: 'user', content: 'hi' }] },
    { id: 'ok', items: [{ kind: 'user', id: 'ok-1', text: 'dup' }] },
    'nonsense',
  ] });
  assert.equal(parsed.threads.length, 1);
  assert.deepEqual(parsed.threads[0].items.map(item => item.id), ['ok-1']);
  assert.deepEqual(parsed.threads[0].history, [{ role: 'user', content: 'hi' }]);
  assert.deepEqual(Threads.parseThreads({ schemaVersion: 2, threads: [] }), { schemaVersion: 1, threads: [] });
});

test('rows: newest first with status and summary', () => {
  const a = Object.assign(conversation('a'), { updated: 10 });
  const b = Object.assign(conversation('b'), { updated: 20 });
  const rows = Threads.threadRows({ a, b, empty: Talk.newConversation('empty', 0) }, { a: 'req' });
  assert.deepEqual(rows.map(row => row.id), ['b', 'a']);
  assert.equal(rows[1].status, 'working');
  assert.equal(rows[0].summary, 'Done, it turns dark at 19:00.');
  assert.equal(rows[0].journalAction, null);
  assert.equal(rows[0].reply, undefined);
  assert.equal(rows[0].asked, undefined);
});

test('the pending card gives the feed row its buttons', () => {
  let c = conversation('p1');
  assert.equal(Threads.pendingCard(c), null);
  c = Talk.addCard(c, { kind: 'confirm', action: { name: 'process.stop', args: { pid: 1, name: 'steam' } }, title: 'Close steam', detail: 'It uses 2.1 GB', state: 'waiting' });
  const pending = Threads.pendingCard(c);
  assert.equal(pending.kind, 'confirm');
  assert.equal(pending.detail, 'It uses 2.1 GB');
  assert.equal(Talk.confirmVerb(pending.action), 'Close');
  assert.equal(Talk.confirmVerb({ name: 'process.stop', args: { force: true } }), 'Force quit');
  assert.equal(Threads.threadRows({ p1: c }, {})[0].pending.cardId, pending.cardId);
});

test('thread badge groups count one row per thread and keep needs ahead of working', () => {
  const attention = Talk.addCard(conversation('attention'), {
    kind: 'confirm', action: { name: 'settings.set', args: {} }, title: 'Choose a setting', state: 'waiting',
  });
  const held = Talk.addCard(conversation('held'), { kind: 'change', label: 'Rate', state: 'held' });
  const items = Object.assign({}, {
    attention, held, active: conversation('active'), finished: conversation('finished'),
    draft: Talk.newConversation('draft', 0),
  });
  const grouped = Threads.groupThreadRows(Threads.threadRows(items, { attention: 'reply', active: 'reply', draft: 'reply' }));
  assert.deepEqual(grouped.needs.map(row => row.id), ['attention', 'held']);
  assert.deepEqual(grouped.working.map(row => row.id), ['active']);
  assert.deepEqual(grouped.done.map(row => row.id), ['finished']);
  assert.deepEqual(Threads.groupThreadRows(null), { needs: [], working: [], done: [] });
});

function settingCard(c, state, entries = []) {
  return Talk.addCard(c, { kind: 'change', key: 'barTransparent', label: 'Transparent background',
    before: false, after: true, state, entries });
}

const rowFor = c => Threads.threadRows({ [c.id]: c }, {})[0];

test('an activity preview describes the real setting action, not the answer or the latest question', () => {
  const c = settingCard(Talk.addUser(conversation(), 'Did that work?', false), 'applied', ['c1-1']);
  const row = rowFor(c);
  assert.equal(row.title, 'the screen is too bright at night');
  assert.equal(row.changes, 1);
  assert.deepEqual(row.journalAction, {
    kind: 'change', cardId: c.items.at(-1).id, state: 'applied', label: 'Transparent background',
    before: false, after: true, entries: ['c1-1'], note: '',
  });
  assert.equal(rowFor(settingCard(conversation(), 'applied')).journalAction.state, 'applied');
  assert.equal(rowFor(settingCard(conversation(), 'failed')).journalAction.state, 'failed');
  assert.equal(rowFor(settingCard(conversation(), 'undone')).journalAction.state, 'undone');
});

test('a saving setting or running tool is working even after the model replied', () => {
  const c = settingCard(conversation(), 'saving');
  const row = rowFor(c);
  assert.equal(row.status, 'working');
  assert.equal(row.changes, 0);
  assert.equal(row.journalAction.state, 'saving');
  const confirm = Talk.addCard(conversation(), {
    kind: 'confirm', action: { name: 'tools.run', args: {} }, title: 'Convert to WEBP', state: 'running',
  });
  assert.equal(rowFor(confirm).status, 'working');
  assert.equal(rowFor(confirm).journalAction.state, 'running');
  const restarted = Threads.parseThreads(Threads.storeThread(null, confirm, 99)).threads[0];
  assert.equal(rowFor(restarted).status, 'done');
  assert.equal(rowFor(restarted).journalAction.state, 'expired');
});

test('an acknowledged request is not a successful save, and does not duplicate its actual change', () => {
  const c = Talk.addCard(conversation(), {
    kind: 'confirm', action: { name: 'settings.set', args: {} }, title: 'Change Transparent background', state: 'done',
  });
  assert.equal(rowFor(c).journalAction, null);
  assert.equal(rowFor(settingCard(c, 'saving')).status, 'working');
  assert.equal(rowFor(settingCard(c, 'failed')).journalAction.state, 'failed');
  assert.equal(rowFor(settingCard(c, 'applied')).journalAction.label, 'Transparent background');
  const opened = Talk.addCard(conversation(), {
    kind: 'confirm', action: { name: 'session.reboot', args: {} }, title: 'Restart the computer', state: 'done',
  });
  assert.equal(rowFor(opened).journalAction, null);
});

test('Undo uses only still-reversible, confirmed journal records for the exact thread action', () => {
  const c = settingCard(conversation(), 'applied');
  const action = rowFor(c).journalAction;
  const before = { barTransparent: false };
  const after = { barTransparent: true };
  const { journal, entry } = recordSave(null, 'layout', before, after, { source: 'assistant', conversation: c.id, card: action.cardId }, 1000);
  const check = (args = [entry.id], docs = { changes: journal, layout: after }, id = c.id, cardId = action.cardId) =>
    Threads.journalUndoAvailability(id, cardId, args, docs);
  assert.equal(check(), 'ready');
  assert.equal(check([]), 'unavailable');
  assert.equal(check(['missing']), 'unavailable');
  assert.equal(check([entry.id, 'missing']), 'unavailable');
  assert.equal(check([entry.id], undefined, 'other'), 'unavailable');
  assert.equal(check([entry.id], undefined, c.id, 'other-card'), 'unavailable');
  assert.equal(check([entry.id], { changes: journal, layout: before }), 'conflict');
  assert.equal(check([entry.id], { changes: { ...journal, entries: [{ ...entry, undone: 1200 }] }, layout: after }), 'unavailable');
  assert.equal(check([entry.id], { changes: { ...journal, entries: [{ ...entry, changes: [{ key: 'barTransparent', tooLarge: true }] }] }, layout: after }), 'unavailable');
});
