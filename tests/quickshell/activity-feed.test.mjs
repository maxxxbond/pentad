import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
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
  assert.equal(words.label, 'Theme');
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

const run = (id, action, at, state = 'done') => Object.assign(job(id, state, at), { actionId: action, label: action });
const journal = (jobs, changes, options) => Feed.journalRows(Feed.feedRows({ now, jobs, changes: { entries: changes || [] } }), Object.assign({ now }, options));

test('journal: runs of one action fold into a row, the newest result stays its own', () => {
  const jobs = [1, 2, 3, 4].map(n => run('a' + n, 'image.compress', now - n * HOUR));
  const rows = journal(jobs);
  assert.deepEqual(rows.map(row => row.kind), ['day', 'job', 'fold']);
  assert.equal(rows[1].job.id, 'a1');
  assert.equal(rows[2].count, 3);
  assert.equal(rows[2].title, 'image.compress · 3 files');
  const open = journal(jobs, [], { open: { [rows[2].key]: true } });
  assert.deepEqual(open.map(row => row.kind), ['day', 'job', 'fold', 'job', 'job', 'job']);
  assert.ok(open.slice(3).every(row => row.nested));
});

test('journal: a stopped run never folds and breaks the run around it', () => {
  const jobs = [run('a1', 'x', now - HOUR), run('a2', 'x', now - 2 * HOUR), run('a3', 'x', now - 3 * HOUR),
    run('bad', 'x', now - 4 * HOUR, 'failed'), run('a4', 'x', now - 5 * HOUR), run('a5', 'x', now - 6 * HOUR)];
  jobs[3].finishedAt = now - 4 * HOUR;
  assert.deepEqual(journal(jobs).map(row => row.kind + (row.job ? ':' + row.job.id : '')),
    ['day', 'job:a1', 'job:a2', 'job:a3', 'job:bad', 'job:a4', 'job:a5']);
});

test('journal: settings changed in a row fold, with the count in the plural', () => {
  const rows = journal([run('new', 'x', now - HOUR)], [2, 3, 4].map(n => entry('c' + n, now - n * HOUR)));
  assert.deepEqual(rows.map(row => row.kind), ['day', 'job', 'fold']);
  assert.equal(rows[2].title, '3 settings changed');
});

test('journal: a day before yesterday waits behind its heading, what stopped stays in sight', () => {
  const old = now - 3 * 24 * HOUR;
  const failed = Object.assign(run('bad', 'x', old - HOUR, 'failed'), { finishedAt: old - HOUR });
  const jobs = [run('new', 'x', now - HOUR), run('o1', 'x', old), failed, run('o2', 'y', old - 2 * HOUR)];
  const rows = journal(jobs);
  assert.deepEqual(rows.map(row => row.kind + (row.job ? ':' + row.job.id : '')), ['day', 'job:new', 'day', 'job:bad']);
  assert.equal(rows[2].folded, true);
  assert.equal(rows[2].count, 2);
  const open = journal(jobs, [], { open: { [rows[2].key]: true } });
  assert.deepEqual(open.slice(2).map(row => row.kind + (row.job ? ':' + row.job.id : '')), ['day', 'job:o1', 'job:bad', 'job:o2']);
});

test('journal: a filter keeps its kind and drops empty days', () => {
  const failed = Object.assign(run('bad', 'x', now - 30 * HOUR, 'failed'), { finishedAt: now - 30 * HOUR });
  const jobs = [run('a1', 'x', now - HOUR), failed, run('live', 'x', now, 'running')];
  const all = Feed.feedRows({ now, jobs });
  assert.deepEqual(Feed.filterCounts(all), { all: 3, needs: 1, errors: 1, results: 1 });
  assert.deepEqual(Feed.journalRows(all, { now, filter: 'errors' }).map(row => row.kind + (row.job ? ':' + row.job.id : '')), ['day', 'job:bad']);
  assert.deepEqual(Feed.journalRows(all, { now, filter: 'needs' }).map(row => row.kind + (row.job ? ':' + row.job.id : '')), ['day', 'job:live']);
});

test('overview: the latest active work and days start at the top, then each heading precedes its rows', () => {
  const jobs = [1, 2, 3, 4].map(n => run('a' + n, 'x', now - n * HOUR));
  const fold = journal(jobs)[2];
  const order = journal(jobs.concat(run('live', 'x', now, 'running')), [], { open: { [fold.key]: true } });
  assert.deepEqual(order.map(row => row.kind + (row.job ? ':' + row.job.id : '')),
    ['day', 'job:live', 'day', 'job:a1', 'fold', 'job:a2', 'job:a3', 'job:a4']);
});

test('Ready and Stopped distinguish an actual thread action from idle narration', () => {
  const thread = (id, status, state) => ({ id, status, at: now - HOUR,
    journalAction: state ? { kind: 'change', state } : null });
  const rows = Feed.feedRows({ now, threads: [thread('plain', 'done'), thread('failed', 'done', 'failed'),
    thread('saved', 'done', 'applied'), thread('running', 'working', 'saving'), thread('undone', 'done', 'undone')] });
  assert.deepEqual(Feed.filterCounts(rows), { all: 5, needs: 1, errors: 1, results: 1 });
  assert.deepEqual(rows.filter(row => Feed.matchesFilter(row, 'results')).map(row => row.thread.id), ['saved']);
  assert.deepEqual(rows.filter(row => Feed.matchesFilter(row, 'errors')).map(row => row.thread.id), ['failed']);
});

test('short times for the edge of a row', () => {
  assert.equal(Feed.shortAgo(20000), 'now');
  assert.equal(Feed.shortAgo(9 * 60000), '9m');
  assert.equal(Feed.shortAgo(3 * HOUR), '3h');
  assert.equal(Feed.shortAgo(50 * HOUR), '2d');
});

test('a fact splits into where it started and what it came to', () => {
  assert.deepEqual(Feed.factParts('5.9 MB → 1.3 MB'), { lead: '5.9 MB →', fact: '1.3 MB' });
  assert.deepEqual(Feed.factParts('3 files'), { lead: '', fact: '3 files' });
  assert.deepEqual(Feed.factParts(''), { lead: '', fact: '' });
});

test('timeline clock selects a same-day representative preserving all fixed timestamp comparisons',()=>{
  const base=new Date(2026,11,16,12).getTime();
  const data={
    jobs:[job('done','done',base-2),job('active','running',base+3)],
    changes:{entries:[entry('old',base-4),entry('future',base+12)]},
    threads:[{id:'p',at:base+8,status:'needs'},{id:'a',at:base+8,status:'done'},{id:'old',at:base-100,status:'done'}]
  };
  const times=Feed.activityTimelineTimes(data);
  assert.deepEqual(times,[base-100,base-4,base-2,base+3,base+8,base+12]);
  for(let n=base-120;n<base+40;n++) {
    const representative=Feed.activityTimelineTime(n,times);
    assert.equal(Feed.dayStart(representative),Feed.dayStart(n));
    assert.ok(representative<=n);
    for(const fixed of times)assert.equal(Math.sign(representative-fixed),Math.sign(n-fixed));
  }
  assert.equal(Feed.activityTimelineTime(base+12,times),base+12,'exact equality changes the tie group');
  assert.equal(Feed.activityTimelineTime(base+13,times),base+13);
  assert.equal(Feed.activityTimelineTime(base+100000,times),base+13,'same bucket after all fixed events');
  assert.equal(Feed.activityTimelineTime(base-90,times),base-99,'backward clock crosses back');
});

test('same-day empty timeline and midnight/DST remain calendar-correct',()=>{
  const previous=process.env.TZ;
  try {
    process.env.TZ='Europe/Berlin';
    for(const ymd of [[2026,2,29],[2026,9,25],[2026,11,31]]) {
      const morning=new Date(...ymd,1,0).getTime(),evening=new Date(...ymd,23,59).getTime();
      assert.equal(Feed.activityTimelineTime(morning,[]),Feed.activityTimelineTime(evening,[]));
      assert.equal(Feed.activityTimelineTime(evening,[]),Feed.dayStart(evening));
      const next=new Date(...ymd,23,59).getTime()+60000;
      assert.notEqual(Feed.activityTimelineTime(next,[]),Feed.activityTimelineTime(evening,[]));
      assert.equal(Feed.dayLabel(morning,next),'Yesterday');
    }
  } finally { if(previous===undefined)delete process.env.TZ;else process.env.TZ=previous; }
});

test('the Activity view separates the live countdown from the model clock and observes visibility/zone',()=>{
  const code=readFileSync(new URL('../../quickshell/features/sidebar/ActivityFeed.qml',import.meta.url),'utf8');
  const bounds=code.slice(code.indexOf('readonly property var allRows:'),code.indexOf('// Status counts only serve'));
  assert.doesNotMatch(bounds,/now:\s*root\.now/);
  assert.equal((bounds.match(/now:\s*root\.modelTime/g)||[]).length,2);
  assert.match(code,/modelTime: Feed\.activityTimelineTime\(now, modelTimes\)/);
  assert.match(code,/modelTimes: Feed\.activityTimelineTimes\(modelInput\)/);
  assert.match(code,/if \(visible\) \{ now = Date\.now\(\); modelVisit\+\+; \}/);
  assert.match(code,/return Math\.max\(0, Math\.ceil\(\(until - root\.now\) \/ 1000\)\)/);
  assert.match(code,/return Feed\.shortAgo\(root\.now - at, root\.t\)/);
});
