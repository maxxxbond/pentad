import test from 'node:test';
import assert from 'node:assert/strict';
import {
  diffDocuments, recordSave, undoPlan, markUndone, conversationEntries, recentEntries, parseChanges,
  changesDefaults, MAX_ENTRIES, COALESCE_MS,
} from '../../quickshell/logic/change-journal.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const theme = (patch) => Object.assign({ schemaVersion: 1, appearance: 'dark', accent: '#869677', reducedMotion: false }, patch);

test('a diff lists changed top-level keys with old and new values', () => {
  assert.deepEqual(diffDocuments(theme(), theme({ appearance: 'light' })), [{ key: 'appearance', before: 'dark', after: 'light' }]);
  assert.deepEqual(diffDocuments({ a: 1 }, { b: 2 }), [{ key: 'a', before: 1, removed: true }, { key: 'b', had: false, after: 2 }]);
  assert.deepEqual(diffDocuments(theme(), theme()), []);
  assert.deepEqual(diffDocuments({ schemaVersion: 1 }, { schemaVersion: 2 }), []);
});

test('a save is recorded with its source and conversation; unknown documents are not', () => {
  const { journal, entry } = recordSave(changesDefaults, 'theme', theme(), theme({ appearance: 'light' }),
    { source: 'assistant', conversation: 'conv-1', label: 'Dark\nmode' }, 1000);
  assert.equal(entry.source, 'assistant');
  assert.equal(entry.conversation, 'conv-1');
  assert.equal(entry.label, 'Dark mode');
  assert.equal(journal.entries.length, 1);
  assert.equal(recordSave(changesDefaults, 'models', {}, { providers: [] }, null, 1).entry, null);
  assert.equal(recordSave(changesDefaults, 'theme', theme(), theme(), null, 1).entry, null);
  assert.equal(recordSave(changesDefaults, 'theme', theme(), theme({ accent: '#000000' }), { source: 'hacker' }, 1).entry.source, 'settings');
});

test('quick saves of the same keys merge into one entry and vanish when they return to the start', () => {
  let state = recordSave(changesDefaults, 'layout', { barHeight: 32 }, { barHeight: 34 }, null, 1000).journal;
  state = recordSave(state, 'layout', { barHeight: 34 }, { barHeight: 36 }, null, 1000 + COALESCE_MS - 1).journal;
  assert.equal(state.entries.length, 1);
  assert.deepEqual(state.entries[0].changes, [{ key: 'barHeight', before: 32, after: 36 }]);
  state = recordSave(state, 'layout', { barHeight: 36 }, { barHeight: 32 }, null, 1000 + COALESCE_MS).journal;
  assert.equal(state.entries.length, 0);
  state = recordSave(state, 'layout', { barHeight: 32 }, { barHeight: 34 }, null, 50000).journal;
  state = recordSave(state, 'layout', { barHeight: 34 }, { barHeight: 36 }, null, 50000 + COALESCE_MS + 1).journal;
  assert.equal(state.entries.length, 2);
});

test('undo restores old values, newest first, and reports keys changed since as conflicts', () => {
  let state = recordSave(changesDefaults, 'theme', theme(), theme({ appearance: 'light' }), { conversation: 'c1' }, 1000).journal;
  state = recordSave(state, 'theme', theme({ appearance: 'light' }), theme({ appearance: 'light', accent: '#112233' }), { conversation: 'c1' }, 9000).journal;
  const ids = state.entries.map(entry => entry.id);
  const docs = { theme: theme({ appearance: 'light', accent: '#112233' }) };
  const plan = undoPlan(state, ids, docs);
  assert.deepEqual(plan.writes.theme, theme());
  assert.deepEqual(plan.undone, [ids[1], ids[0]]);
  assert.deepEqual(plan.conflicts, []);
  const moved = undoPlan(state, [ids[0]], { theme: theme({ appearance: 'auto', accent: '#112233' }) });
  assert.deepEqual(moved.conflicts, [{ id: ids[0], document: 'theme', key: 'appearance' }]);
  assert.deepEqual(moved.writes, {});
  assert.deepEqual(undoPlan(state, [ids[0]], { theme: theme({ appearance: 'auto' }) }, { force: true }).writes.theme.appearance, 'dark');
});

test('undo removes a key that was added and skips undone entries', () => {
  let state = recordSave(changesDefaults, 'interface', { a: 1 }, { a: 1, extra: true }, null, 1).journal;
  const id = state.entries[0].id;
  assert.deepEqual(undoPlan(state, [id], { interface: { a: 1, extra: true } }).writes.interface, { a: 1 });
  state = markUndone(state, [id], 5);
  assert.deepEqual(undoPlan(state, [id], { interface: { a: 1, extra: true } }).skipped, [id]);
});

test('conversation and recent lists', () => {
  let state = recordSave(changesDefaults, 'theme', theme(), theme({ appearance: 'light' }), { conversation: 'c1' }, 1).journal;
  state = recordSave(state, 'layout', { barHeight: 32 }, { barHeight: 34 }, null, 99999).journal;
  assert.equal(conversationEntries(state, 'c1').length, 1);
  assert.equal(recentEntries(state, 1)[0].document, 'layout');
});

test('the journal stays bounded and a stored file with broken entries keeps the good ones', () => {
  let state = changesDefaults;
  for (let index = 0; index < MAX_ENTRIES + 20; index++)
    state = recordSave(state, 'layout', { barHeight: 32 }, { barHeight: 34, n: index }, null, index * 10000).journal;
  assert.equal(state.entries.length, MAX_ENTRIES);
  const parsed = parseChanges({ schemaVersion: 1, entries: [state.entries[0], { id: 'x', at: 'no' }, { id: 'y', at: 1, source: 'settings', document: 'models', changes: [{ key: 'a', before: 1, after: 2 }] }] });
  assert.equal(parsed.entries.length, 1);
  assert.deepEqual(parseChanges(null), { schemaVersion: 1, entries: [] });
  const stored = parseDocument('changes', JSON.stringify(state));
  assert.equal(stored.ok, true);
  assert.equal(stored.value.entries.length, MAX_ENTRIES);
});

test('a value too large to keep is listed but cannot be rolled back', () => {
  const big = 'x'.repeat(70 * 1024);
  const { journal, entry } = recordSave(changesDefaults, 'layout', { widgets: [] }, { widgets: [big] }, null, 1);
  assert.equal(entry.changes[0].tooLarge, true);
  assert.deepEqual(undoPlan(journal, [entry.id], { layout: { widgets: [big] } }).skipped, [entry.id]);
});

test('two assistant cards on one field keep distinct entries and undo in reverse order even at the same time', () => {
  const first = recordSave(changesDefaults, 'layout', { value: 1 }, { value: 2 },
    { source: 'assistant', conversation: 'conv-1', card: 'conv-1-2' }, 1000);
  const second = recordSave(first.journal, 'layout', { value: 2 }, { value: 3 },
    { source: 'assistant', conversation: 'conv-1', card: 'conv-1-3' }, 1000);
  const ids = [first.entry.id, second.entry.id];
  assert.notEqual(ids[0], ids[1]);
  assert.deepEqual(parseChanges(second.journal).entries.map(entry => entry.card), ['conv-1-2', 'conv-1-3']);
  assert.deepEqual(undoPlan(second.journal, [ids[1]], { layout: { value: 3 } }).writes.layout, { value: 2 });
  const result = undoPlan(second.journal, ids, { layout: { value: 3, keep: true } });
  assert.deepEqual(result.writes.layout, { value: 1, keep: true });
  assert.deepEqual(result.undone, ids.slice().reverse());
});
