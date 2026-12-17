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

// The glyph a mark wears on the bar (a Material symbol under assets/icons/material, without
// "-symbolic.svg"). An adapter's highlight keeps its event kind in detail.event, so a death reads
// as a death and an ace as an ace.
const ICONS = Object.freeze({ player: 'activity/bookmark', shout: 'media/graphic-eq', note: 'media/mic', shot: 'media/photo-camera',
  stutter: 'speed', error: 'activity/error', crash: 'activity/error', state: 'activity/flag' });
const EVENT_ICONS = Object.freeze({ death: 'activity/skull', multikill: 'activity/target', ace: 'activity/target', boss: 'activity/target',
  mvp: 'activity/trophy', win: 'activity/trophy', achievement: 'activity/trophy', clutch: 'activity/bolt', round: 'activity/flag' });

export function tone(kind) { return TONES[kind] || 'muted'; }
// A mark's tone on the bar: its kind's, except that a death reads in the error colour, like the
// stretch of the state band it starts.
export function markTone(mark) {
  if (mark && mark.kind === 'highlight' && mark.detail && mark.detail.event === 'death') return 'error';
  return tone(mark && mark.kind);
}
export function markIcon(mark) {
  if (!mark || typeof mark !== 'object') return 'activity/star';
  if (mark.kind === 'highlight') {
    const event = mark.detail && typeof mark.detail.event === 'string' ? mark.detail.event : '';
    return EVENT_ICONS[event] || 'activity/star';
  }
  return ICONS[mark.kind] || 'activity/star';
}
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

// The marks of a clip: [{ at (seconds into the clip), kind, label, tone, icon, text, detail, t }].
export function marksInClip(marks, window, seconds, text) {
  if (!window || !Array.isArray(marks)) return [];
  return marks.filter(mark => mark.t >= window.from && mark.t <= window.to)
    .map(mark => ({ at: Math.max(0, Math.min(seconds, (mark.t - window.from) / 1000)), kind: mark.kind, label: mark.label,
      tone: markTone(mark), icon: markIcon(mark), text: markText(mark, text), detail: mark.detail, t: mark.t }));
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

// --- The game-state band -----------------------------------------------------------------------------

// A game adapter's state marks (kind 'state', detail.state 'round' when a round ended, 'dead' when the
// player died) as a band under the clip: [{ from, to (seconds), state: 'round' | 'dead', round }].
// Each round is a stretch from one round's end to the next, numbered from 1 within the clip, the
// first starting at the clip's start; a death dims the rest of its round. Without round marks there
// are no round stretches, only the dead ones up to the clip's end.
export function stateBand(marks, seconds) {
  const list = (Array.isArray(marks) ? marks : [])
    .filter(mark => mark && mark.kind === 'state' && mark.detail && Number.isFinite(mark.at))
    .slice().sort((a, b) => a.at - b.at);
  const ends = list.filter(mark => mark.detail.state === 'round').map(mark => Math.max(0, Math.min(seconds, mark.at)));
  const band = [];
  if (ends.length) {
    let from = 0;
    for (const end of ends.concat([seconds])) {
      if (end - from >= 1) band.push({ from, to: end, state: 'round', round: band.length + 1 });
      from = end;
    }
  }
  for (const mark of list) {
    if (mark.detail.state !== 'dead') continue;
    const from = Math.max(0, Math.min(seconds, mark.at));
    const next = ends.find(end => end > from);
    const to = next === undefined ? seconds : next;
    if (to - from >= 0.5) band.push({ from, to, state: 'dead', round: 0 });
  }
  return band;
}

// --- Two angles ---------------------------------------------------------------------------------------

// Friends' clips go in this folder inside the clips folder; the editor offers one that covers the same
// moments as the clip open as a second angle.
export const FRIENDS_FOLDER = 'Friends';
// The longest clip Pentad saves (a two-hour buffer), in seconds.
const LONGEST_CLIP = 7200;

// When a clip ended, in ms, from the time Pentad and gpu-screen-recorder put in its name
// (Replay_2026-12-17_21-40-12.mp4), read as local time; else `fallback` (the file's time). The name
// survives sending the file to a friend, its time does not.
export function clipEnd(path, fallback) {
  const name = String(path || '').split('/').pop();
  const match = /_(\d{4})-(\d\d)-(\d\d)_(\d\d)-(\d\d)-(\d\d)\.[A-Za-z0-9]+$/.exec(name);
  if (!match) return Number.isFinite(fallback) ? fallback : 0;
  const [, year, month, day, hour, minute, second] = match.map(Number);
  return new Date(year, month - 1, day, hour, minute, second).getTime();
}

// Friends' clips that may hold the same moments as `capture` (a clip `seconds` long): video captures
// in the Friends folder whose end lies between the clip's start and two hours after its end, the
// nearest end first.
export function angleCandidates(capture, seconds, captures) {
  if (!capture || !capture.path || !(seconds > 0)) return [];
  const end = clipEnd(capture.path, capture.modified);
  const start = end - seconds * 1000;
  return (Array.isArray(captures) ? captures : [])
    .filter(item => item && item.path !== capture.path && item.game === FRIENDS_FOLDER
      && (item.kind === 'clip' || item.kind === 'recording'))
    .map(item => ({ capture: item, end: clipEnd(item.path, item.modified) }))
    .filter(item => item.end > start && item.end <= end + LONGEST_CLIP * 1000)
    .sort((a, b) => Math.abs(a.end - end) - Math.abs(b.end - end))
    .map(item => item.capture);
}

// Where the other angle should be when the clip open plays at `position`: seconds into the other
// clip, or -1 when the other clip has not reached that moment or is past it. `shift` (seconds) is the
// person's correction for clocks that are not quite the same on both computers.
export function anglePosition(position, main, other, shift) {
  if (!main || !other || !(main.seconds > 0) || !(other.seconds > 0)) return -1;
  const at = (main.end - main.seconds * 1000) / 1000 + position + (Number(shift) || 0);
  const there = at - (other.end - other.seconds * 1000) / 1000;
  return there >= 0 && there <= other.seconds ? there : -1;
}
