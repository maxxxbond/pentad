import { formatBytes } from './file-tools.mjs';
import { JOB_TEXT_LIMIT, archiveText, completeArchivedText } from './result-text.mjs';

// Tool jobs: one run of a tool action over a set of inputs. A job lives apart from the tool view
// that started it, so the view is free for the next input while the Activity feed shows what is
// working, what waits and what is ready. Jobs are kept oldest first.
export const JOBS_VERSION = 1;
export const MAX_FINISHED = 50;
export const KEEP_MS = 7 * 24 * 60 * 60 * 1000;
export const MAX_RUNNING = 3;
export const MAX_TEXT_LENGTH = JOB_TEXT_LIMIT;

// Encoding video and transcribing speech take every core, so only one of these runs at a time.
const HEAVY = ['media.video', 'media.gif', 'media.subtitles', 'media.silence'];
const STATES = ['queued', 'running', 'done', 'failed', 'cancelled', 'interrupted'];
const SIZE_CHANGE = /^(pdf\.compress|image\.compress|image\.resize|image\.convert|media\.video|image\.strip)$/;
const MINUTE = 60000;
// A job that took at least this long also sends a notification when it ends: by then people have
// usually turned to something else.
export const NOTIFY_AFTER_MS = 30000;

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const string = (value, limit = 4096) => typeof value === 'string' ? value.slice(0, limit) : '';
const time = value => Number.isFinite(Number(value)) && Number(value) > 0 ? Math.round(Number(value)) : 0;
const bytes = value => Number.isFinite(value) && value >= 0 ? value : -1;

function cleanFile(input) {
  if (!isObject(input)) return null;
  const uri = string(input.uri);
  if (!uri.startsWith('file://') || uri.includes('\0')) return null;
  return { uri, name: string(input.name, 512), mimeType: string(input.mimeType, 128) || 'application/octet-stream',
    sizeBytes: bytes(input.sizeBytes), kind: input.kind === 'folder' ? 'folder' : 'file' };
}

function cleanOptions(input) {
  const options = {};
  if (!isObject(input)) return options;
  for (const key of Object.keys(input).slice(0, 32)) {
    const value = input[key];
    if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') options[key] = value;
  }
  return options;
}

export function isActive(job) { return !!job && (job.state === 'queued' || job.state === 'running'); }
export function isHeavy(job) { return !!job && HEAVY.includes(job.actionId); }

// spec: { toolId, actionId, label, options, inputs, timeoutMs, source }. `label` is the action's
// English name ("Compress"); it is translated where the job is shown.
export function createJob(spec, id, now) {
  const input = spec || {};
  return {
    id: String(id), toolId: string(input.toolId, 128), actionId: string(input.actionId, 128), label: string(input.label, 128),
    options: cleanOptions(input.options), inputs: (input.inputs || []).map(cleanFile).filter(Boolean),
    timeoutMs: time(input.timeoutMs), source: string(input.source, 32) || 'panel',
    state: 'queued', createdAt: time(now), startedAt: 0, finishedAt: 0,
    outputs: [], text: '', textComplete: true, summary: '', inputBytes: -1, outputBytes: -1, reason: '',
  };
}

const replace = (jobs, id, change) => (jobs || []).map(job => job.id === id ? Object.assign({}, job, change(job)) : job);

// The queued jobs that may start now, oldest first: at most MAX_RUNNING at once and one heavy job.
// A heavy job that has to wait does not hold back the lighter ones behind it.
export function startable(jobs) {
  const list = jobs || [];
  let running = list.filter(job => job.state === 'running').length;
  let heavy = list.some(job => job.state === 'running' && isHeavy(job));
  const ids = [];
  for (const job of list) {
    if (running >= MAX_RUNNING) break;
    if (job.state !== 'queued' || isHeavy(job) && heavy) continue;
    ids.push(job.id);
    running++;
    heavy = heavy || isHeavy(job);
  }
  return ids;
}

export function markRunning(jobs, id, now) {
  return replace(jobs, id, job => job.state === 'queued' ? { state: 'running', startedAt: time(now) } : {});
}

// `result` has the file helper's shape: the success object, or { ok: false, reason, cancelled? }.
export function finishJob(jobs, id, result, now) {
  return replace(jobs, id, job => {
    if (!isActive(job)) return {};
    const value = isObject(result) ? result : { ok: false };
    const finishedAt = time(now);
    if (value.ok !== true) {
      return { state: value.cancelled ? 'cancelled' : 'failed', finishedAt,
        reason: value.cancelled ? '' : string(value.reason, 512) || 'The action failed.' };
    }
    return Object.assign({ state: 'done', finishedAt, outputs: Array.prototype.slice.call(value.outputs || []).map(cleanFile).filter(Boolean),
      summary: string(value.summary, 512), inputBytes: bytes(value.inputBytes), outputBytes: bytes(value.outputBytes) }, archiveText(value));
  });
}

// The outcome of an ended job in the file helper's shape, for a tool view that was closed when
// its job finished.
export function jobResult(job) {
  if (!job || isActive(job)) return null;
  if (job.state === 'done') {
    const result = { ok: true, outputs: job.outputs.slice(), text: job.text, summary: job.summary, inputBytes: job.inputBytes, outputBytes: job.outputBytes };
    if (job.text) result.textComplete = completeArchivedText(job);
    return result;
  }
  if (job.state === 'failed') return { ok: false, reason: job.reason };
  return { ok: false, cancelled: true, reason: job.state === 'interrupted' ? 'Interrupted' : 'Canceled' };
}

// The next progress of a running job, 0..1: it never goes back and never reads as finished
// before the result is in.
export function progressFraction(value, previous = 0) {
  const before = Number.isFinite(previous) ? previous : 0;
  if (!Number.isFinite(value)) return before;
  return Math.max(before, Math.min(1, Math.max(0, value)));
}

// Finished jobs older than a week go, and only the newest MAX_FINISHED stay. Active jobs always stay.
export function prune(jobs, now) {
  const list = jobs || [];
  const finished = list.filter(job => !isActive(job) && now - (job.finishedAt || job.createdAt) <= KEEP_MS);
  const kept = new Set(finished.slice(-MAX_FINISHED).map(job => job.id));
  return list.filter(job => isActive(job) || kept.has(job.id));
}

export function removeJob(jobs, id) { return (jobs || []).filter(job => job.id !== id || isActive(job)); }
export function clearFinished(jobs) { return (jobs || []).filter(isActive); }

// What starting the same job again needs. A job read back from disk has no password.
export function rerunSpec(job) {
  return { toolId: job.toolId, actionId: job.actionId, label: job.label, options: Object.assign({}, job.options),
    inputs: job.inputs.slice(), timeoutMs: job.timeoutMs, source: 'retry' };
}

// Working (running), Waiting (queued) and Done (everything that ended), each newest first.
export function activityGroups(jobs) {
  const newest = (jobs || []).slice().reverse();
  return {
    working: newest.filter(job => job.state === 'running'),
    waiting: newest.filter(job => job.state === 'queued'),
    done: newest.filter(job => !isActive(job)),
  };
}

// The choices this action ran with last time, for a tool view that selects it again: only `choice`
// options (format, quality, size), never text typed for particular files (pages, times, a hash) and
// never a password. A value that is no longer a choice is dropped.
export function rememberedOptions(jobs, action) {
  if (!action) return {};
  const last = (jobs || []).slice().reverse().find(job => job.actionId === action.id && job.state === 'done');
  if (!last) return {};
  const remembered = {};
  for (const option of action.options || []) {
    if (option.type !== 'choice' || !Object.prototype.hasOwnProperty.call(last.options, option.id)) continue;
    const value = String(last.options[option.id]);
    // Choices filled at run time (installed OCR languages) are checked by the view when they load.
    if (option.source || (option.choices || []).some(item => item.id === value)) remembered[option.id] = value;
  }
  return remembered;
}

// --- The island and notifications --------------------------------------------

const percentText = progress => Number.isFinite(progress) ? `${Math.min(99, Math.floor(progressFraction(progress) * 100))}%` : '';

// What the island shows while jobs are active: the newest running job (or, when all wait, the
// oldest waiting one), how far it is, and how many others there are. null when nothing is active.
export function islandJobs(jobs, progress = {}, text = english, plural = englishPlural) {
  const groups = activityGroups(jobs);
  const count = groups.working.length + groups.waiting.length;
  if (!count) return null;
  const job = groups.working[0] || groups.waiting[groups.waiting.length - 1];
  const fraction = job.state === 'running' && progress && Number.isFinite(progress[job.id]) ? progressFraction(progress[job.id]) : null;
  const parts = [job.state === 'queued' ? text('Waiting') : percentText(fraction)];
  if (count > 1) parts.push(plural(count - 1, '+{count} more', '+{count} more'));
  return { count, title: text('{action} {name}', { action: text(job.label), name: inputName(job, text, plural) }),
    detail: parts.filter(Boolean).join(' · '), progress: fraction };
}

// Results nobody has looked at yet: jobs that ended after `seenAt` (the last time the Activity feed
// was open). The island marks them on its logo, with "!" while one of them failed.
export function unseenResults(jobs, seenAt) {
  const since = Number.isFinite(seenAt) ? seenAt : 0;
  let count = 0;
  let failed = 0;
  for (const job of Array.isArray(jobs) ? jobs : []) {
    if ((job.state !== 'done' && job.state !== 'failed') || !(job.finishedAt > since)) continue;
    count++;
    if (job.state === 'failed') failed++;
  }
  return { count, failed };
}

// What to say when a job ends, as { tone, title, detail, body }, or null when there is nothing to
// say: people cancel their own jobs, and an interrupted job is found in the Activity feed. `detail`
// is short enough for the island; `body` is the notification's text, with the whole reason.
export function finishedNotice(job, text = english, plural = englishPlural) {
  if (!job || (job.state !== 'done' && job.state !== 'failed')) return null;
  const view = jobPresentation(job, [job], job.finishedAt, text, plural);
  if (job.state === 'failed') return { tone: 'error', title: view.title, detail: view.state, body: view.detail };
  const detail = (job.text ? view.state : doneDetail(job, plural)) || view.state;
  return { tone: 'success', title: view.title, detail, body: detail };
}

export function shouldNotify(job) {
  return !!job && (job.state === 'done' || job.state === 'failed') && job.startedAt > 0
    && job.finishedAt - job.startedAt >= NOTIFY_AFTER_MS;
}

// --- Saved history -----------------------------------------------------------

function cleanJob(input) {
  if (!isObject(input) || !string(input.id, 128) || !STATES.includes(input.state)) return null;
  const job = createJob(input, string(input.id, 128), input.createdAt);
  if (!job.toolId || !job.actionId || !job.createdAt) return null;
  job.startedAt = time(input.startedAt);
  job.finishedAt = time(input.finishedAt);
  job.outputs = Array.isArray(input.outputs) ? input.outputs.map(cleanFile).filter(Boolean) : [];
  const storedText = archiveText(input, true);
  job.text = storedText.text;
  job.textComplete = storedText.textComplete;
  job.summary = string(input.summary, 512);
  job.inputBytes = bytes(input.inputBytes);
  job.outputBytes = bytes(input.outputBytes);
  job.reason = string(input.reason, 512);
  // A job that was still going when the shell stopped did not finish: its process went with the shell.
  job.state = isActive(input) ? 'interrupted' : input.state;
  if (!job.finishedAt) job.finishedAt = job.startedAt || job.createdAt;
  return job;
}

// Anything unreadable becomes an empty list; bad jobs and repeated ids are dropped.
export function parseJobs(input, now) {
  if (!isObject(input) || input.version !== JOBS_VERSION || !Array.isArray(input.jobs)) return [];
  const seen = new Set();
  const jobs = [];
  for (const item of input.jobs) {
    const job = cleanJob(item);
    if (!job || seen.has(job.id)) continue;
    seen.add(job.id);
    jobs.push(job);
  }
  jobs.sort((a, b) => a.createdAt - b.createdAt);
  return prune(jobs, now);
}

// Every job is written, so one that is cut off by a restart comes back as interrupted. Passwords
// never reach the disk.
export function serializeJobs(jobs) {
  return { version: JOBS_VERSION, jobs: (jobs || []).map(job => {
    const options = {};
    for (const key of Object.keys(job.options || {})) if (!/password/i.test(key)) options[key] = job.options[key];
    return Object.assign({}, job, { options });
  }) };
}

// --- What a row says ---------------------------------------------------------


function inputName(job, text, plural) {
  const inputs = job.inputs || [];
  if (inputs.length === 1) return inputs[0].name;
  return plural(inputs.length, '{count} file', '{count} files');
}

export function agoText(elapsedMs, text = english, plural = englishPlural) {
  const minutes = Math.floor(Math.max(0, elapsedMs) / MINUTE);
  if (minutes < 1) return text('just now');
  if (minutes < 60) return text('{count} min ago', { count: minutes });
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return text('{count} h ago', { count: hours });
  const days = Math.floor(hours / 24);
  return plural(days, '{count} day ago', '{count} days ago');
}

function doneDetail(job, plural) {
  if (job.text) return job.summary;
  if (SIZE_CHANGE.test(job.actionId) && job.inputBytes > 0 && job.outputBytes > 0 && job.outputBytes < job.inputBytes)
    return `${formatBytes(job.inputBytes)} → ${formatBytes(job.outputBytes)}`;
  if (job.outputs.length > 1) return plural(job.outputs.length, '{count} file', '{count} files');
  if (job.outputs.length === 1 && job.outputs[0].kind !== 'folder') return formatBytes(job.outputs[0].sizeBytes);
  return job.summary;
}

// What a finished job made, without when: "12 MB → 4 MB", "3 files". For rows that show the time apart.
export function jobFacts(job, plural = englishPlural) {
  return job && job.state === 'done' ? doneDetail(job, plural) || '' : '';
}

// The row the Activity feed draws for a job: its title, the state word with its tone (success,
// error or plain), the quieter detail after it, and the one action at the trailing edge
// (cancel, show, copy or retry). `text` and `plural` translate; names and sizes pass through.
// `progress` is how far a running job is (0..1), when its helper can tell.
export function jobPresentation(job, jobs, now, text = english, plural = englishPlural, progress) {
  if (!job) return null;
  const name = inputName(job, text, plural);
  const doing = text('{action} {name}', { action: text(job.label), name });
  const join = parts => parts.filter(Boolean).join(' · ');
  switch (job.state) {
    case 'queued': {
      const ahead = isHeavy(job) ? (jobs || []).find(item => item.state === 'running' && isHeavy(item)) : null;
      return { title: doing, state: text('Waiting'), tone: 'text', action: 'cancel',
        detail: ahead ? text('starts after {name}', { name: inputName(ahead, text, plural) }) : '' };
    }
    case 'running':
      // 100% would read as finished while the result is still being published.
      return { title: doing, state: text('Working…'), tone: 'text', action: 'cancel',
        detail: Number.isFinite(progress) ? `${Math.min(99, Math.floor(progressFraction(progress) * 100))}%` : '' };
    case 'done': {
      const ago = agoText(now - job.finishedAt, text, plural);
      if (job.text) {
        const complete = completeArchivedText(job);
        return { title: text('Text from {name}', { name }), state: text(complete ? 'Ready' : 'Saved text preview only'),
          tone: 'success', action: !complete && job.outputs.length ? 'show' : 'copy',
          detail: join([doneDetail(job, plural), ago]) };
      }
      const title = job.outputs.length === 1 ? job.outputs[0].name : doing;
      return { title, state: text('Ready'), tone: 'success', action: job.outputs.length ? 'show' : '',
        detail: join([doneDetail(job, plural), ago]) };
    }
    case 'cancelled':
      return { title: doing, state: text('Canceled'), tone: 'text', detail: text('nothing was changed'), action: 'retry' };
    case 'interrupted':
      return { title: doing, state: text('Interrupted'), tone: 'text', detail: text('the shell restarted'), action: 'retry' };
    default:
      return { title: doing, state: text('Stopped'), tone: 'error', detail: readableReason(job.reason, text), action: 'retry' };
  }
}

// A helper's error in words a person reads: Python's "[Errno 2] No such file or directory: '/…'" becomes
// "The file is no longer there"; other reasons lose only the errno prefix.
export function readableReason(reason, text = english) {
  const words = String(reason || '');
  const errno = /^\[Errno (\d+)\]\s*/.exec(words);
  if (!errno) return text(words);
  const known = { 2: 'The file is no longer there', 13: 'No permission for this file', 28: 'Not enough space' };
  return known[errno[1]] ? text(known[errno[1]]) : text(words.slice(errno[0].length).replace(/:\s*'[^']*'$/, ''));
}
