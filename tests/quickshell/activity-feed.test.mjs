import test from 'node:test';
import assert from 'node:assert/strict';
import * as Feed from '../../quickshell/logic/activity-feed.mjs';

const HOUR = 60 * 60 * 1000;
const now = new Date(2026, 11, 16, 18, 0).getTime();
const job = (id, state, at) => ({ id, state, createdAt: at, startedAt: at, finishedAt: state === 'done' ? at : 0, outputs: [], inputs: [] });
const entry = (id, at, extra) => Object.assign({ id, at, source: 'settings', document: 'theme',
  changes: [{ key: 'appearance', before: 'light', after: 'dark' }] }, extra);

test('day labels: today, yesterday, then the date', () => {
  assert.equal(Feed.dayLabel(now - HOUR, now), 'Today');
  assert.equal(Feed.dayLabel(now - 24 * HOUR, now), 'Yesterday');
  assert.equal(Feed.dayLabel(new Date(2026, 11, 12, 9).getTime(), now), 'December 12');
});

test('a change is named like the Settings window names it', () => {
  const words = Feed.describeChange(entry('c1', now));
  assert.equal(words.label, 'Mode');
  assert.ok(words.place.length > 0);
  assert.equal(words.detail, 'Light → Dark');
  assert.equal(Feed.describeChange({ document: 'layout', changes: [{ key: 'widgets', before: [], after: [1] }] }), null);
});

test('rows: active work first, then each day newest first', () => {
  const rows = Feed.feedRows({
    now,
    jobs: [job('j1', 'done', now - 2 * HOUR), job('j2', 'running', now - HOUR), job('old', 'done', now - 9 * 24 * HOUR)],
    changes: { entries: [entry('c1', now - 26 * HOUR), entry('c2', now - 3 * HOUR, { conversation: 'a1', source: 'assistant' }),
      entry('c3', now - 4 * HOUR, { source: 'undo' })] },
    threads: [{ id: 'a1', at: now - HOUR, status: 'done' }, { id: 'a2', at: now - 5 * HOUR, status: 'needs' }],
  });
  assert.deepEqual(rows.map(row => row.key), ['day:now', 'job:j2', 'thread:a2',
    'day:' + Feed.dayStart(now), 'thread:a1', 'job:j1',
    'day:' + Feed.dayStart(now - 26 * HOUR), 'change:c1']);
  assert.equal(rows[0].label, 'Now');
  assert.equal(rows.find(row => row.key === 'change:c1').undoable, true);
});

test('an undone change stays listed without its Undo', () => {
  const rows = Feed.feedRows({ now, changes: { entries: [entry('c1', now - HOUR, { undone: now })] } });
  const row = rows.find(item => item.kind === 'change');
  assert.equal(row.undone, true);
  assert.equal(row.undoable, false);
});

test('the resting peek: a waiting thread first, then the newest unseen result', () => {
  assert.equal(Feed.restingPeek([{ id: 'a', status: 'done' }, { id: 'b', status: 'needs' }], [job('j', 'done', 1)]).thread.id, 'b');
  const peek = Feed.restingPeek([], [job('j1', 'done', 1), job('j2', 'done', 2)]);
  assert.equal(peek.job.id, 'j2');
  assert.equal(peek.count, 2);
  assert.equal(Feed.restingPeek([], []), null);
});

test('in chat order each day heading follows its rows, for a list laid out bottom to top', async () => {
  const { chatOrder } = await import('../../quickshell/logic/activity-feed.mjs');
  const rows = [{ kind: 'day', key: 'now' }, { kind: 'thread', key: 'a' }, { kind: 'day', key: 'today' }, { kind: 'job', key: 'b' }, { kind: 'job', key: 'c' }];
  assert.deepEqual(chatOrder(rows).map(row => row.key), ['a', 'now', 'b', 'c', 'today']);
  assert.deepEqual(chatOrder([]), []);
});
