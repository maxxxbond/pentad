import test from 'node:test';
import assert from 'node:assert/strict';
import { KEEP_MS, MAX_FINISHED, activityGroups, agoText, clearFinished, createJob, finishJob, isActive, jobPresentation, jobResult, progressFraction, islandJobs, finishedNotice, rememberedOptions, shouldNotify, NOTIFY_AFTER_MS,
  markRunning, parseJobs, prune, removeJob, rerunSpec, serializeJobs, startable } from '../../quickshell/logic/jobs.mjs';

const file = name => ({ kind: 'file', uri: 'file:///tmp/' + encodeURIComponent(name), name, mimeType: 'application/octet-stream', sizeBytes: 1000 });
const spec = (actionId, names, extra = {}) => Object.assign({ toolId: 'pentad.' + actionId.split('.')[0], actionId, label: 'Compress',
  options: {}, inputs: names.map(file), timeoutMs: 60000 }, extra);
const add = (jobs, id, actionId, names, now = 1000, extra) => jobs.concat([createJob(spec(actionId, names, extra), id, now)]);
const NOW = 10 * 3600000;

test('a new job waits and keeps only local files and plain option values', () => {
  const job = createJob(spec('image.convert', ['a.png'], { options: { format: 'webp', nested: { x: 1 } },
    inputs: [file('a.png'), { uri: 'https://example.org/b.png', name: 'b.png' }, null] }), 'job-1', 5000);
  assert.equal(job.state, 'queued');
  assert.equal(job.createdAt, 5000);
  assert.deepEqual(job.options, { format: 'webp' });
  assert.deepEqual(job.inputs.map(item => item.name), ['a.png']);
  assert.ok(isActive(job));
});

test('up to three jobs run at once, oldest first', () => {
  let jobs = [];
  for (let index = 1; index <= 5; index++) jobs = add(jobs, 'j' + index, 'image.convert', [`${index}.png`]);
  assert.deepEqual(startable(jobs), ['j1', 'j2', 'j3']);
  for (const id of startable(jobs)) jobs = markRunning(jobs, id, 2000);
  assert.deepEqual(startable(jobs), []);
  jobs = finishJob(jobs, 'j2', { ok: true, outputs: [file('2.webp')] }, 3000);
  assert.deepEqual(startable(jobs), ['j4']);
});

test('only one video runs, and it does not hold back lighter jobs behind it', () => {
  let jobs = add([], 'v1', 'media.video', ['a.mov']);
  jobs = add(jobs, 'v2', 'media.gif', ['b.mov']);
  jobs = add(jobs, 'p1', 'pdf.compress', ['c.pdf']);
  assert.deepEqual(startable(jobs), ['v1', 'p1']);
  for (const id of startable(jobs)) jobs = markRunning(jobs, id, 2000);
  assert.deepEqual(startable(jobs), []);
  jobs = finishJob(jobs, 'v1', { ok: true, outputs: [file('a.mp4')] }, 3000);
  assert.deepEqual(startable(jobs), ['v2']);
});

test('a job ends as done, failed or cancelled and then stays as it is', () => {
  let jobs = add(add(add([], 'a', 'pdf.compress', ['a.pdf']), 'b', 'pdf.compress', ['b.pdf']), 'c', 'pdf.compress', ['c.pdf']);
  for (const id of startable(jobs)) jobs = markRunning(jobs, id, 2000);
  jobs = finishJob(jobs, 'a', { ok: true, outputs: [file('a-compressed.pdf')], summary: 'Compressed', inputBytes: 2000, outputBytes: 800 }, 3000);
  jobs = finishJob(jobs, 'b', { ok: false, reason: 'Wrong password' }, 3000);
  jobs = finishJob(jobs, 'c', { ok: false, cancelled: true, reason: 'Canceled' }, 3000);
  assert.deepEqual(jobs.map(job => job.state), ['done', 'failed', 'cancelled']);
  assert.equal(jobs[0].outputs[0].name, 'a-compressed.pdf');
  assert.equal(jobs[1].reason, 'Wrong password');
  assert.equal(jobs[2].reason, '');
  assert.equal(finishJob(jobs, 'a', { ok: false, reason: 'late' }, 4000)[0].state, 'done');
  assert.deepEqual(jobResult(jobs[0]), { ok: true, outputs: jobs[0].outputs, text: '', summary: 'Compressed', inputBytes: 2000, outputBytes: 800 });
  assert.deepEqual(jobResult(jobs[1]), { ok: false, reason: 'Wrong password' });
  assert.deepEqual(jobResult(jobs[2]), { ok: false, cancelled: true, reason: 'Canceled' });
  assert.equal(markRunning(jobs, 'b', 4000)[1].state, 'failed');
});

test('a queued job can be cancelled before it starts', () => {
  const jobs = finishJob(add([], 'a', 'pdf.compress', ['a.pdf']), 'a', { ok: false, cancelled: true }, 2000);
  assert.equal(jobs[0].state, 'cancelled');
  assert.equal(jobs[0].startedAt, 0);
});

test('groups show working, waiting and done, each newest first', () => {
  let jobs = [];
  for (let index = 1; index <= 6; index++) jobs = add(jobs, 'j' + index, 'image.convert', [`${index}.png`], index * 1000);
  for (const id of startable(jobs)) jobs = markRunning(jobs, id, 7000);
  jobs = finishJob(jobs, 'j1', { ok: true, outputs: [file('1.webp')] }, 8000);
  const groups = activityGroups(jobs);
  assert.deepEqual(groups.working.map(job => job.id), ['j3', 'j2']);
  assert.deepEqual(groups.waiting.map(job => job.id), ['j6', 'j5', 'j4']);
  assert.deepEqual(groups.done.map(job => job.id), ['j1']);
});

test('finished jobs leave after a week or beyond the newest fifty; active ones stay', () => {
  let jobs = [];
  for (let index = 0; index < MAX_FINISHED + 5; index++) {
    jobs = add(jobs, 'j' + index, 'image.convert', ['a.png'], 1000 + index);
    jobs = finishJob(jobs, 'j' + index, { ok: true, outputs: [file('a.webp')] }, 2000 + index);
  }
  jobs = add(jobs, 'old-active', 'image.convert', ['a.png'], 1);
  const kept = prune(jobs, 5000);
  assert.equal(kept.length, MAX_FINISHED + 1);
  assert.equal(kept[0].id, 'j5');
  assert.ok(kept.some(job => job.id === 'old-active'));
  assert.deepEqual(prune(jobs, 5000 + KEEP_MS + 5000).map(job => job.id), ['old-active']);
});

test('remove and clear never drop a job that is still going', () => {
  let jobs = add(add([], 'a', 'pdf.compress', ['a.pdf']), 'b', 'pdf.compress', ['b.pdf']);
  jobs = finishJob(jobs, 'a', { ok: false, cancelled: true }, 2000);
  assert.deepEqual(removeJob(jobs, 'b').map(job => job.id), ['a', 'b']);
  assert.deepEqual(removeJob(jobs, 'a').map(job => job.id), ['b']);
  assert.deepEqual(clearFinished(jobs).map(job => job.id), ['b']);
});

test('saved history drops passwords and brings a cut-off job back as interrupted', () => {
  let jobs = add([], 'a', 'pdf.unlock', ['a.pdf'], 1000, { options: { password: 'secret', pages: '1-3' } });
  jobs = add(jobs, 'b', 'pdf.compress', ['b.pdf'], 2000);
  jobs = markRunning(jobs, 'a', 3000);
  const saved = JSON.parse(JSON.stringify(serializeJobs(jobs)));
  assert.deepEqual(saved.jobs[0].options, { pages: '1-3' });
  const loaded = parseJobs(saved, 4000);
  assert.deepEqual(loaded.map(job => job.state), ['interrupted', 'interrupted']);
  assert.equal(loaded[0].finishedAt, 3000);
  assert.equal(loaded[1].finishedAt, 2000);
  assert.deepEqual(rerunSpec(loaded[0]).options, { pages: '1-3' });
  assert.equal(rerunSpec(loaded[0]).inputs[0].name, 'a.pdf');
});

test('an unreadable history is empty, and bad or repeated jobs are dropped', () => {
  assert.deepEqual(parseJobs(null, 0), []);
  assert.deepEqual(parseJobs({ version: 99, jobs: [] }, 0), []);
  const good = finishJob(add([], 'a', 'pdf.compress', ['a.pdf']), 'a', { ok: true, outputs: [file('a-compressed.pdf')] }, 2000)[0];
  const loaded = parseJobs({ version: 1, jobs: [good, good, { id: 'x', state: 'weird' }, { id: 'y', state: 'done' }, 7] }, 3000);
  assert.deepEqual(loaded.map(job => job.id), ['a']);
  assert.equal(loaded[0].state, 'done');
});

test('a row says what is happening in the same order every time', () => {
  let jobs = add([], 'v1', 'media.video', ['trip.mov']);
  jobs = add(jobs, 'v2', 'media.video', ['party.mov']);
  jobs = add(jobs, 'i1', 'image.convert', ['a.png', 'b.png'], 1000, { label: 'Convert' });
  jobs = markRunning(jobs, 'v1', 2000);
  const row = id => jobPresentation(jobs.find(job => job.id === id), jobs, NOW);
  assert.deepEqual(row('v1'), { title: 'Compress trip.mov', state: 'Working…', tone: 'text', detail: '', action: 'cancel' });
  assert.deepEqual(row('v2'), { title: 'Compress party.mov', state: 'Waiting', tone: 'text', detail: 'starts after trip.mov', action: 'cancel' });
  assert.deepEqual(row('i1'), { title: 'Convert 2 files', state: 'Waiting', tone: 'text', detail: '', action: 'cancel' });
});

test('a finished row names the result, what changed and when', () => {
  let jobs = add([], 'v', 'media.video', ['trip.mov']);
  jobs = add(jobs, 't', 'image.ocr', ['scan.png'], 1000, { label: 'Recognize text' });
  jobs = add(jobs, 'z', 'archive.create', ['a.png', 'b.png'], 1000, { label: 'Compress' });
  jobs = add(jobs, 'c', 'pdf.compress', ['a.pdf']);
  jobs = add(jobs, 'm', 'image.convert', ['a.png', 'b.png'], 1000, { label: 'Convert' });
  for (const job of jobs) jobs = markRunning(jobs, job.id, 2000);
  jobs = finishJob(jobs, 'v', { ok: true, outputs: [Object.assign(file('trip.mp4'), { sizeBytes: 41 * 1048576 })], inputBytes: 148 * 1048576, outputBytes: 41 * 1048576 }, NOW - 2 * 60000);
  jobs = finishJob(jobs, 't', { ok: true, text: 'Hello', summary: '1 word' }, NOW - 9 * 60000);
  jobs = finishJob(jobs, 'z', { ok: false, reason: 'Not enough space' }, NOW);
  jobs = finishJob(jobs, 'c', { ok: false, cancelled: true }, NOW);
  jobs = finishJob(jobs, 'm', { ok: true, outputs: [file('a.webp'), file('b.webp')] }, NOW - 3 * 3600000);
  const row = id => jobPresentation(jobs.find(job => job.id === id), jobs, NOW);
  assert.deepEqual(row('v'), { title: 'trip.mp4', state: 'Ready', tone: 'success', action: 'show', detail: '148 MB → 41 MB · 2 min ago' });
  assert.deepEqual(row('t'), { title: 'Text from scan.png', state: 'Copied', tone: 'success', action: 'copy', detail: '1 word · 9 min ago' });
  assert.deepEqual(row('z'), { title: 'Compress 2 files', state: 'Stopped', tone: 'error', detail: 'Not enough space', action: 'retry' });
  assert.deepEqual(row('c'), { title: 'Compress a.pdf', state: 'Canceled', tone: 'text', detail: 'nothing was changed', action: 'retry' });
  assert.deepEqual(row('m'), { title: 'Convert 2 files', state: 'Ready', tone: 'success', action: 'show', detail: '2 files · 3 h ago' });
});

test('rows are translated through the given functions, names pass through', () => {
  const text = (source, args) => '[' + String(source).replace(/\{(\w+)\}/g, (match, key) => args && key in args ? args[key] : match) + ']';
  const plural = (count, one, other) => text(count === 1 ? one : other, { count });
  const jobs = add([], 'a', 'pdf.compress', ['a.pdf']);
  const row = jobPresentation(jobs[0], jobs, NOW, text, plural);
  assert.equal(row.title, '[[Compress] a.pdf]');
  assert.equal(row.state, '[Waiting]');
});

test('elapsed time reads as just now, minutes, hours, days', () => {
  assert.equal(agoText(20000), 'just now');
  assert.equal(agoText(5 * 60000), '5 min ago');
  assert.equal(agoText(3 * 3600000), '3 h ago');
  assert.equal(agoText(26 * 3600000), '1 day ago');
  assert.equal(agoText(72 * 3600000), '3 days ago');
});

test('a running row shows its percent, which never goes back or reads as finished', () => {
  const jobs = markRunning([createJob({ toolId: 'pentad.media', actionId: 'media.video', label: 'Compress',
    inputs: [{ uri: 'file:///v/clip.mp4', name: 'clip.mp4' }] }, 'a', 1000)], 'a', 2000);
  assert.equal(jobPresentation(jobs[0], jobs, 3000).detail, '');
  assert.equal(jobPresentation(jobs[0], jobs, 3000, undefined, undefined, 0.426).detail, '42%');
  assert.equal(jobPresentation(jobs[0], jobs, 3000, undefined, undefined, 1).detail, '99%');
  assert.equal(progressFraction(0.4, 0.6), 0.6);
  assert.equal(progressFraction(0.7, 0.6), 0.7);
  assert.equal(progressFraction(NaN, 0.6), 0.6);
  assert.equal(progressFraction(7), 1);
  assert.equal(progressFraction(-1, undefined), 0);
});

test('the island names the newest running job, and long jobs notify when they end', () => {
  const input = name => [{ uri: 'file:///v/' + name, name }];
  let jobs = [createJob({ toolId: 'pentad.media', actionId: 'media.video', label: 'Compress', inputs: input('a.mp4') }, 'a', 1000),
    createJob({ toolId: 'pentad.pdf', actionId: 'pdf.merge', label: 'Merge', inputs: input('b.pdf').concat(input('c.pdf')) }, 'b', 2000),
    createJob({ toolId: 'pentad.media', actionId: 'media.gif', label: 'Make GIF', inputs: input('d.mov') }, 'c', 3000)];
  assert.deepEqual(islandJobs(jobs), { count: 3, title: 'Compress a.mp4', detail: 'Waiting · +2 more', progress: null });
  jobs = markRunning(markRunning(jobs, 'a', 4000), 'b', 4000);
  assert.deepEqual(islandJobs(jobs, { a: 0.5 }), { count: 3, title: 'Merge 2 files', detail: '+2 more', progress: null });
  assert.deepEqual(islandJobs(jobs.slice(0, 1), { a: 0.5 }), { count: 1, title: 'Compress a.mp4', detail: '50%', progress: 0.5 });
  assert.equal(islandJobs(clearFinished([])), null);

  const done = finishJob(jobs, 'a', { ok: true, outputs: [{ uri: 'file:///v/a-compressed.mp4', name: 'a-compressed.mp4', sizeBytes: 300 }],
    inputBytes: 1000, outputBytes: 300 }, 4000 + NOTIFY_AFTER_MS)[0];
  assert.deepEqual(finishedNotice(done), { tone: 'success', title: 'a-compressed.mp4', detail: '1000 B → 300 B', body: '1000 B → 300 B' });
  assert.equal(shouldNotify(done), true);
  const quick = finishJob(jobs, 'b', { ok: false, reason: 'Wrong password' }, 5000)[1];
  assert.deepEqual(finishedNotice(quick), { tone: 'error', title: 'Merge 2 files', detail: 'Stopped', body: 'Wrong password' });
  assert.equal(shouldNotify(quick), false);
  assert.equal(finishedNotice(finishJob(jobs, 'b', { ok: false, cancelled: true }, 5000)[1]), null);
  assert.equal(shouldNotify(null), false);
});

test('an action comes back with the choices it ran with last time', () => {
  const action = { id: 'image.convert', options: [
    { id: 'format', type: 'choice', choices: [{ id: 'jpg' }, { id: 'webp' }] },
    { id: 'language', type: 'choice', source: 'ocr-languages', choices: [] },
    { id: 'pages', type: 'text' }, { id: 'password', type: 'password' }] };
  const run = (id, options, result) => finishJob(markRunning([createJob({ toolId: 'pentad.images', actionId: 'image.convert',
    label: 'Convert', options, inputs: [{ uri: 'file:///a.png', name: 'a.png' }] }, id, 1)], id, 2), id, result, 3)[0];
  const ok = { ok: true, outputs: [] };
  assert.deepEqual(rememberedOptions([], action), {});
  assert.deepEqual(rememberedOptions([run('a', { format: 'webp', language: 'ukr', pages: '1-3', password: 'x' }, ok)], action),
    { format: 'webp', language: 'ukr' });
  // The newest done run counts; failed runs and stale choices do not.
  const jobs = [run('a', { format: 'webp' }, ok), run('b', { format: 'jpg' }, ok), run('c', { format: 'webp' }, { ok: false, reason: 'x' })];
  assert.deepEqual(rememberedOptions(jobs, action), { format: 'jpg' });
  assert.deepEqual(rememberedOptions([run('d', { format: 'bmp' }, ok)], action), {});
  assert.deepEqual(rememberedOptions(jobs, null), {});
});

test('unseen results count jobs that ended after the Activity list was last open', async () => {
  const { unseenResults } = await import('../../quickshell/logic/jobs.mjs');
  const jobs = [
    { id: 'a', state: 'done', finishedAt: 100 }, { id: 'b', state: 'failed', finishedAt: 300 },
    { id: 'c', state: 'done', finishedAt: 400 }, { id: 'd', state: 'running', finishedAt: 0 },
  ];
  assert.deepEqual(unseenResults(jobs, 200), { count: 2, failed: 1 });
  assert.deepEqual(unseenResults(jobs, 500), { count: 0, failed: 0 });
  assert.deepEqual(unseenResults(null, 0), { count: 0, failed: 0 });
});

test('a helper error reads as words, not a Python errno', async () => {
  const { readableReason } = await import('../../quickshell/logic/jobs.mjs');
  assert.equal(readableReason("[Errno 2] No such file or directory: '/home/a/Replay.mp4'"), 'The file is no longer there');
  assert.equal(readableReason('[Errno 5] Input/output error: \'/dev/x\''), 'Input/output error');
  assert.equal(readableReason('Wrong password'), 'Wrong password');
});

test('transcribing speech takes every core like encoding, so it runs one at a time', async () => {
  const { isHeavy } = await import('../../quickshell/logic/jobs.mjs');
  for (const actionId of ['media.video', 'media.gif', 'media.subtitles', 'media.silence']) assert.equal(isHeavy({ actionId }), true, actionId);
  assert.equal(isHeavy({ actionId: 'media.audio' }), false);
});
