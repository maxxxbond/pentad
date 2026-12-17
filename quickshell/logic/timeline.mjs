// Marks on the replay timeline (tools/pentad_timeline.py writes and reads them; the clip editor's
// TrimBar draws them, the game hub's Now tab lists the ones still in the replay buffer).
//
// A mark is { t (unix ms), kind, label, source, detail? }. Marks are kept by time, not by clip: a
// clip's own stretch of time is [modified − length, modified] (the file is last written when it is
// saved), so every mark between those times lands in it. Exports made from a clip (trimmed,
// vertical, GIF) have their own times and show no marks.
import { SAVE_WINDOWS, madeAs, isPicture } from './instant-replay.mjs';

export const KINDS = Object.freeze(['highlight', 'player', 'shout', 'note', 'shot', 'stutter', 'error', 'crash', 'state']);
// How a kind reads on the bar: 'accent' (what the player marked), 'strong' (what the game caught),
// 'muted' (side facts), 'warning' and 'error' (problems from the game diagnostics).
const TONES = Object.freeze({ highlight: 'strong', player: 'accent', note: 'accent', shout: 'strong', shot: 'muted',
  stutter: 'warning', error: 'warning', crash: 'error', state: 'muted' });
// English names for a kind, used when a mark has no label of its own.
const NAMES = Object.freeze({ highlight: 'Highlight', player: 'Marked', shout: 'Loud moment', note: 'Voice note',
  shot: 'Screenshot', stutter: 'Stutter', error: 'Game error', crash: 'Crash', state: 'Game state' });
// Seconds kept before and after a mark when the clip is cut around it.
export const LEAD_SECONDS = 10;
export const TAIL_SECONDS = 5;
// The longest voice note, in seconds.
export const NOTE_MAX_SECONDS = 30;
// Two marks closer than this on a clip count as one place for "next" and "previous".
const SAME_PLACE = 0.4;

export function tone(kind) { return TONES[kind] || 'muted'; }
export function kindName(kind) { return NAMES[kind] || 'Mark'; }

function cleanText(value, limit) {
  return String(value == null ? '' : value).replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, limit);
}

// The helper's `read` output → valid marks, oldest first.
export function parseMarks(text) {
  let list = [];
  try {
    list = JSON.parse(String(text || '[]'));
  } catch (error) {
    return [];
  }
  if (!Array.isArray(list)) return [];
  return list.filter(mark => mark && typeof mark === 'object' && Number.isFinite(mark.t) && KINDS.includes(mark.kind))
    .map(mark => ({ t: Math.round(mark.t), kind: mark.kind, label: cleanText(mark.label, 80) || kindName(mark.kind),
      source: cleanText(mark.source, 40), detail: mark.detail && typeof mark.detail === 'object' && !Array.isArray(mark.detail) ? mark.detail : null }))
    .sort((a, b) => a.t - b.t);
}

// A capture's stretch of time in ms, { from, to }, or null when it has no marks of its own.
export function clipWindow(capture, seconds) {
  if (!capture || typeof capture !== 'object' || !Number.isFinite(capture.modified) || !(seconds > 0)) return null;
  if (isPicture(capture.kind) || madeAs(capture.path) !== '') return null;
  return { from: Math.round(capture.modified - seconds * 1000), to: Math.round(capture.modified) };
}

// The text a mark shows on hover: its label, and the diagnostics' sentence or the voice note's length.
export function markText(mark, text = value => value) {
  const label = mark.label && mark.label !== kindName(mark.kind) ? mark.label : text(kindName(mark.kind));
  const detail = mark.detail || {};
  if (typeof detail.text === 'string' && detail.text) return label + '  ·  ' + cleanText(detail.text, 160);
  if (mark.kind === 'note' && Number.isFinite(detail.seconds)) return label + '  ·  ' + text('{count} s', { count: Math.round(detail.seconds) });
  return label;
}

// The marks of a clip: [{ at (seconds into the clip), kind, label, tone, text, detail, t }].
export function marksInClip(marks, window, seconds, text) {
  if (!window || !Array.isArray(marks)) return [];
  return marks.filter(mark => mark.t >= window.from && mark.t <= window.to)
    .map(mark => ({ at: Math.max(0, Math.min(seconds, (mark.t - window.from) / 1000)), kind: mark.kind, label: mark.label,
      tone: tone(mark.kind), text: markText(mark, text), detail: mark.detail, t: mark.t }));
}

// The next (direction 1) or previous (−1) mark from `position`, or null.
export function stepMark(marks, position, direction) {
  const list = Array.isArray(marks) ? marks : [];
  if (direction > 0) return list.find(mark => mark.at > position + SAME_PLACE) || null;
  for (let index = list.length - 1; index >= 0; index--)
    if (list[index].at < position - SAME_PLACE) return list[index];
  return null;
}

// Where playing a mark starts: a little before it, so the moment is seen coming.
export function playFrom(mark) { return Math.max(0, mark.at - 3); }

// The kept stretch around a mark: LEAD_SECONDS before, TAIL_SECONDS after, inside the clip.
export function rangeAround(at, seconds) {
  const start = Math.max(0, at - LEAD_SECONDS);
  const end = Math.min(seconds, at + TAIL_SECONDS);
  return { start, end: Math.max(end, Math.min(seconds, start + 1)) };
}

// The marks still in the replay buffer, newest first: { …mark, ago (seconds), save (seconds to save,
// 0 = the whole buffer) }. `buffer` is the buffer's length, `filledSince` when it began filling (ms).
export function bufferMoments(marks, now, buffer, filledSince, limit = 4) {
  if (!Array.isArray(marks) || !(buffer > 0)) return [];
  const oldest = Math.max(now - buffer * 1000, Number.isFinite(filledSince) && filledSince > 0 ? filledSince : 0);
  return marks.filter(mark => mark.t >= oldest && mark.t <= now)
    .sort((a, b) => b.t - a.t).slice(0, limit)
    .map(mark => {
      const ago = (now - mark.t) / 1000;
      return Object.assign({}, mark, { ago, save: saveWindowFor(ago, buffer) });
    });
}

// The shortest stretch the recorder saves that still holds a moment `ago` seconds back, with
// LEAD_SECONDS before it; 0 (the whole buffer) when none of the fixed stretches is long enough.
export function saveWindowFor(ago, buffer) {
  const wanted = ago + LEAD_SECONDS;
  const window = SAVE_WINDOWS.find(item => item.seconds >= wanted && item.seconds < buffer);
  return window ? window.seconds : 0;
}

// The killcam after a death a game adapter reported (kind 'death', services/GameHub.qml lastDeath):
// how long ago it was, the save window that reaches 10 s before it, and where to start watching
// (3 s before) in a clip of that length. null when it is too old (KILLCAM_SECONDS) or no longer in
// the buffer.
export const KILLCAM_SECONDS = 90;
export function killcam(death, now, buffer, filledSince) {
  if (!death || !Number.isFinite(death.t) || !(buffer > 0)) return null;
  const ago = (now - death.t) / 1000;
  if (ago < 0 || ago > KILLCAM_SECONDS) return null;
  if (Number.isFinite(filledSince) && filledSince > 0 && death.t - LEAD_SECONDS * 1000 < filledSince) return null;
  const save = saveWindowFor(ago, buffer);
  const length = save > 0 ? save : buffer;
  if (ago + 1 > length) return null;
  return { ago, save, from: Math.max(0, length - ago - 3), label: typeof death.label === 'string' ? death.label : '' };
}

export function markCommand(helper, kind, label, options = {}) {
  if (!helper || !KINDS.includes(kind)) return null;
  const command = ['python3', helper, 'mark', kind, cleanText(label, 80) || kindName(kind)];
  if (options.detail && typeof options.detail === 'object') command.push('--detail', JSON.stringify(options.detail));
  if (Number.isFinite(options.at)) command.push('--at', String(Math.round(options.at)));
  if (options.source) command.push('--source', cleanText(options.source, 40));
  return command;
}

export function readCommand(helper, window) {
  if (!helper || !window) return null;
  return ['python3', helper, 'read', '--from', String(window.from), '--to', String(window.to)];
}

export function shoutCommand(helper) {
  return helper ? ['python3', helper, 'shout'] : null;
}

// A voice note: the default microphone into an Ogg file (the helper makes its folder and becomes
// pw-record), until stopped with SIGINT; the service stops it at NOTE_MAX_SECONDS at the latest.
export function noteCommand(helper, path) {
  if (!helper || !path) return null;
  return ['python3', helper, 'note', path];
}

// "note-2026-12-17_05-10-11.ogg" in the timeline folder's notes/.
export function notePath(folder, date) {
  const pad = value => String(value).padStart(2, '0');
  const stamp = date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) + '_'
    + pad(date.getHours()) + '-' + pad(date.getMinutes()) + '-' + pad(date.getSeconds());
  return String(folder || '').replace(/\/+$/, '') + '/notes/note-' + stamp + '.ogg';
}
