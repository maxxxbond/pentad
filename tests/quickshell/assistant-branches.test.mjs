import test from 'node:test';
import assert from 'node:assert/strict';
import * as Talk from '../../quickshell/logic/assistant-conversation.mjs';
import * as Threads from '../../quickshell/logic/assistant-threads.mjs';

const parent = () => Talk.addAssistant(Talk.addUser(Talk.newConversation('parent', 10), 'Visible question', false), '{"action":"hidden raw"}', 'Visible answer');

test('branch is an independently persisted empty draft, and retains only a real local parent and cutoff', () => {
  const root = parent();
  const child = Threads.branchConversation(root, 'child', 20, { model: 'local/model', apiKey: 'secret' });
  assert.deepEqual(child.items, []);
  assert.deepEqual(child.history, []);
  assert.deepEqual(child.changes, []);
  assert.equal(child.caseId, '');
  assert.deepEqual(child.response, { model: 'local/model' });
  assert.equal(child.parentId, root.id);
  assert.equal(child.parentCutoff, root.items.at(-1).id);
  let store = Threads.storeThread(null, root, 11);
  store = Threads.storeThread(store, child, 20);
  const loaded = Threads.parseThreads(JSON.parse(JSON.stringify(store))).threads;
  assert.equal(loaded.length, 2);
  assert.equal(loaded[0].parentId, root.id);
  const rows = Threads.threadRows(Object.fromEntries(loaded.map(c => [c.id, c])), {});
  assert.equal(rows[0].parentId, 'parent');
  assert.equal(rows[0].status, 'done');
  assert.deepEqual(rows[0].journalActions, []);
});

test('missing/truncated/cyclic parent links cannot lose threads or recurse forever', () => {
  const a = Object.assign(parent(), { parentId: 'b' });
  const b = Object.assign(Talk.addUser(Talk.newConversation('b', 0), 'Hello', false), { parentId: 'parent' });
  const c = Object.assign(Talk.newConversation('c', 1), { parentId: 'missing' });
  const rows = Threads.threadRows({ parent: a, b, c }, {});
  assert.equal(rows.length, 3);
  assert.ok(rows.every(row => row.parentId === ''));
  const d = Object.assign(Talk.newConversation('d', 1), { parentId: 'd' });
  assert.equal(Threads.threadRows({ d }, {}).length, 0);
});

test('review borrows only visible bounded text up to exact cutoff, never raw history, cards, or later turns', () => {
  const root = Talk.addCard(parent(), { kind: 'change', label: 'Secret card detail', state: 'applied', entries: ['journal-1'] });
  const child = Threads.branchConversation(root, 'child', 20, {});
  const later = Talk.addUser(root, 'Private message later', false);
  assert.deepEqual(Threads.branchContext(child, later), [
    { role: 'user', content: 'Visible question' }, { role: 'assistant', content: 'Visible answer' },
  ]);
  assert.deepEqual(Threads.branchContext(child, Object.assign({}, later, { tainted: true })), []);
  assert.deepEqual(Threads.branchContext(child, Object.assign({}, later, { items: [] })), []);
  assert.deepEqual(Threads.branchContext(child, null), []);
  const long = Talk.addUser(root, 'X'.repeat(10000), false);
  const longChild = Threads.branchConversation(long, 'long', 20, {});
  const borrowed = Threads.branchContext(longChild, long);
  assert.equal(borrowed[0].content.length, Threads.MAX_BRANCH_CONTEXT);
  const taintedChild = Threads.branchConversation(Object.assign({}, root, { tainted: true }), 'unsafe', 20, {});
  assert.equal(taintedChild.tainted, true);
  assert.deepEqual(Threads.branchContext(taintedChild, root), []);
});

test('no branch for in-flight work, pending confirmations, verdicts or timed changes', () => {
  const root = parent();
  assert.equal(Threads.canBranch(root, true), false);
  for (const card of [ { kind: 'change', state: 'saving' }, { kind: 'change', state: 'held' },
    { kind: 'confirm', state: 'waiting' }, { kind: 'confirm', state: 'running' }, { kind: 'verdict', state: 'pending' } ]) {
    assert.equal(Threads.branchConversation(Talk.addCard(root, card), 'child', 20, {}), null);
  }
});

test('all real own receipts are listed without pretending that dispatch or acknowledgement completed', () => {
  let root = parent();
  root = Talk.addCard(root, { kind: 'change', label: 'Appearance', state: 'applied', entries: ['c1'] });
  root = Talk.addCard(root, { kind: 'confirm', action: { name: 'settings.set' }, title: 'Same setting', state: 'done' });
  root = Talk.addCard(root, { kind: 'confirm', action: { name: 'session.reboot' }, title: 'Restart', state: 'done' });
  root = Talk.addCard(root, { kind: 'confirm', action: { name: 'tools.run' }, title: 'Tool', state: 'failed' });
  root = Talk.addCard(root, { kind: 'change', label: 'Motion', state: 'undone', entries: ['c2'] });
  const row = Threads.threadRows({ parent: root }, {})[0];
  assert.deepEqual(row.journalActions.map(r => [r.label, r.state]), [['Motion', 'undone'], ['Tool', 'failed'], ['Restart', 'dispatched'], ['Appearance', 'applied']]);
  assert.equal(row.journalAction.label, 'Motion');
  const child = Threads.branchConversation(root, 'child', 20, {});
  assert.deepEqual(Threads.threadRows({ child }, {})[0].journalActions, []);
});
