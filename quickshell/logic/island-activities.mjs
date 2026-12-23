import { deviceIcon } from './accessories.mjs';
import { formatTimer } from './clock.mjs';
import { workingTitle } from './tool-feedback.mjs';
import { duration } from './focus-session.mjs';
import { causeText } from './game-diagnostics.mjs';

// How long a passing event (a charger plugged in, a device connected) holds the island before the
// island goes back to what it showed: 6 s, or 8 s when its card has something to press. The pointer on
// the island or its card holds it longer (IslandActivityState).
export const TRANSIENT_MS = 6000;
export const ACTION_MS = 8000;

const percentOf = value => Number.isFinite(value) ? Math.round(Math.max(0, Math.min(100, value))) : null;

// Plugging in a charger: the battery goes from discharging to charging. The first reading (no previous
// battery) is the state at start-up, not something the user just did, so it never counts.
export function chargingEvent(previous, next) {
  if (!previous || !next) return null;
  if (next.state !== 'charging' || previous.state !== 'discharging') return null;
  return { kind: 'charging', percent: percentOf(next.percent) };
}

// The battery levels at which a discharging battery says so: once on the way down past each.
export const LOW_BATTERY_LEVELS = Object.freeze([20, 10]);

// A discharging battery that just fell to or below one of LOW_BATTERY_LEVELS. Like chargingEvent, the
// first reading is the state at start-up and never counts.
export function lowBatteryEvent(previous, next) {
  if (!previous || !next || next.state !== 'discharging') return null;
  const before = percentOf(previous.percent);
  const after = percentOf(next.percent);
  if (before === null || after === null) return null;
  return LOW_BATTERY_LEVELS.some(level => before > level && after <= level) ? { kind: 'battery-low', percent: after } : null;
}

// A Bluetooth device that was paired but not connected, or not listed, is connected now. `null` for the
// previous list means the adapter was just read for the first time, so devices already connected at
// start-up do not announce themselves.
export function deviceEvent(previousDevices, nextDevices) {
  if (!Array.isArray(previousDevices) || !Array.isArray(nextDevices)) return null;
  const before = new Map(previousDevices.map(device => [device.id, device]));
  const device = nextDevices.find(item => item && item.connected === true
    && !(before.has(item.id) && before.get(item.id).connected === true));
  if (!device) return null;
  return { kind: 'device', id: String(device.id || ''), label: String(device.label || ''),
    deviceKind: String(device.kind || 'other'), battery: percentOf(device.battery) };
}

// The gamepads the shell reads (services/Gamepad.qml `connected`, one name per pad) as devices for
// deviceEvent, so a pad plugged in over USB is announced like a Bluetooth one. A pad that is also a
// connected Bluetooth device is left to the Bluetooth list, so it is not announced twice. `null`
// while the helper has not listed the pads yet.
export function gamepadDevices(names, bluetoothDevices) {
  if (!Array.isArray(names)) return null;
  const paired = new Set((Array.isArray(bluetoothDevices) ? bluetoothDevices : [])
    .filter(device => device && device.connected === true).map(device => String(device.label || '').trim().toLowerCase()));
  const counts = new Map();
  const devices = [];
  for (const raw of names) {
    const label = String(raw || '').trim();
    if (!label || paired.has(label.toLowerCase())) continue;
    const index = (counts.get(label) || 0) + 1;
    counts.set(label, index);
    devices.push({ id: `gamepad:${label}:${index}`, label, kind: 'gamepad', connected: true, battery: null });
  }
  return devices;
}

// Older names for the two times: a result with a file to open, a play time reminder and the summary
// after a game all follow the card's rule now.
export const FILE_RESULT_MS = ACTION_MS;
export const REMINDER_MS = TRANSIENT_MS;
export const SUMMARY_MS = ACTION_MS;

export function transientMs(event) {
  const view = event ? activityPresentation(event) : null;
  return view && view.card && (view.card.primary || view.card.secondary) ? ACTION_MS : TRANSIENT_MS;
}

// Game mode's play time reminder ('break' or 'late') after `played` seconds of play.
export function gameReminderEvent(reminder, played) {
  return reminder === 'break' || reminder === 'late'
    ? { kind: 'game-reminder', reminder, played: Math.max(0, Math.floor(Number(played) || 0)) } : null;
}

// A game closed after `played` seconds with nothing waiting: the island names the time for a moment.
export function gamePlayedEvent(title, played) {
  return title ? { kind: 'game-played', title: String(title), played: Math.max(0, Math.floor(Number(played) || 0)) } : null;
}

// The summary after a game (logic/game-hub.mjs sessionSummary) as a passing event.
export function gameSummaryEvent(summary) {
  if (!summary || summary.kind !== 'game-summary' || !summary.title) return null;
  const event = { kind: 'game-summary', title: String(summary.title), played: Math.max(0, Math.floor(summary.played || 0)),
    captures: Math.max(0, Math.floor(summary.captures || 0)) };
  for (const key of ['fps', 'low1', 'temperature', 'peak', 'highlights', 'stutters'])
    if (Number.isFinite(summary[key]) && summary[key] > 0) event[key] = Math.floor(summary[key]);
  // Why it stuttered (logic/game-diagnostics.mjs summaryFacts).
  if (event.stutters > 0 && typeof summary.lagCause === 'string')
    Object.assign(event, { lagCause: summary.lagCause, lagName: String(summary.lagName || '') });
  return event;
}

// Last week in games (logic/game-library.mjs weekRecap) as a passing event; pressing it opens the card.
export function gameWeekEvent(recap) {
  if (!recap || !(recap.total > 0) || !recap.top) return null;
  return { kind: 'game-week', week: String(recap.week || ''), total: Math.floor(recap.total), top: String(recap.top.title || ''),
    captures: Math.max(0, Math.floor(recap.captures || 0)) };
}

// Pressing the summary of a game with captures opens the game overlay with them.
export function opensCaptures(activity) {
  return !!activity && activity.kind === 'game-summary' && activity.captures > 0;
}

// Pressing the island while it lists what waited during a game opens the notification center.
export function opensNotifications(activity) {
  return !!activity && (activity.kind === 'game-missed' || activity.kind === 'notices');
}

export function transientFrom(event, now) {
  return event ? Object.assign({}, event, { until: now + transientMs(event) }) : null;
}

// A desktop tool's result (logic/tool-feedback.mjs feedbackFor or exportFeedback) as a passing event.
// `source` says where it came from: 'jobs' for a sidebar tool job, whose result the island opens.
export function toolResultEvent(feedback, source = '') {
  if (!feedback || !feedback.title) return null;
  const event = { kind: 'tool-result', tone: feedback.tone === 'error' ? 'error' : 'success',
    title: String(feedback.title), detail: String(feedback.detail || '') };
  if (feedback.path && event.tone === 'success') {
    event.path = String(feedback.path);
    if (feedback.edit === true) event.edit = true;
  }
  return source ? Object.assign(event, { source: String(source) }) : event;
}

// A result the island opens when pressed: the saved file's path, or ''.
export function openablePath(activity) {
  return !!activity && activity.kind === 'tool-result' && typeof activity.path === 'string' ? activity.path : '';
}

// A saved clip or game recording, which the island opens in the clip editor rather than a player.
export function editablePath(activity) {
  return openablePath(activity) && activity.edit === true ? activity.path : '';
}

// Pressing the island while it shows sidebar tool jobs, or a job's result, opens the Activity feed.
export function opensActivity(activity) {
  return !!activity && (activity.kind === 'file-jobs' || (activity.kind === 'tool-result' && activity.source === 'jobs'));
}

// How many senders the island's card lists before it says how many more there are.
export const NOTICE_ROWS = 3;

// The popups that drop out of the island (logic/notifications.mjs noticePlace) as one activity: a
// single notification ('notice', with its key, sender, text and whether it takes a reply) or several
// ('notices', one row per app with its senders and newest text, newest app first). `records` are the
// controller's popup records for this output, newest first; null when there are none.
export function noticeActivity(records) {
  const list = (Array.isArray(records) ? records : []).filter(record => record && typeof record.key === 'string');
  if (!list.length) return null;
  const sorted = list.slice().sort((a, b) => (b.receivedAt || 0) - (a.receivedAt || 0));
  if (sorted.length === 1) {
    const record = sorted[0];
    return { kind: 'notice', key: record.key, keys: [record.key], app: String(record.app || ''),
      title: String(record.title || ''), body: String(record.body || ''), reply: !!record.reply,
      opens: Array.isArray(record.actions) && record.actions.some(action => action && action.key === 'default'),
      count: Math.max(1, record.repeat || 1) };
  }
  const groups = new Map();
  for (const record of sorted) {
    const app = String(record.app || '').trim() || 'Unknown app';
    const group = groups.get(app) || { app, names: [], body: String(record.body || ''), count: 0 };
    const name = String(record.title || '').trim();
    if (name && group.names.indexOf(name) < 0) group.names.push(name);
    group.count += Math.max(1, record.repeat || 1);
    groups.set(app, group);
  }
  const rows = Array.from(groups.values());
  return { kind: 'notices', keys: sorted.map(record => record.key), count: rows.reduce((sum, row) => sum + row.count, 0),
    groups: rows.map(row => ({ app: row.app, names: row.names.slice(0, 2), body: row.body, count: row.count })) };
}

// The steady activities, most important first: a screen recording, a desktop tool at work (`tool`
// names it, such as 'ocr'), new colours on their way after a theme change (`recoloring`), screen sharing, a meeting
// about to start or just started (`meeting`: logic/meetings.mjs nextMeeting in its 'live' phase), a focus
// session or its break, a game waiting in the background, what waited while a game had the screen
// (`missed`: { count, apps, played }), the timer (`timer`: { status, remainingSeconds }), Steam's
// downloads and running file jobs. `jobs` (logic/jobs.mjs islandJobs) names the job and how far it is;
// without it the island only counts `fileJobs`. Every contender is listed, in that order; an empty list
// leaves the island to the player or the idle logo.
export function islandProcesses({ now = 0, recording = false, recordingSince = 0, recordingSource = 'screen', recordingAudio = '', tool = '',
  recoloring = false, screenShare = false, meeting = null, focus = null, game = null, missed = null, timerVisible = false, timer = null, fileJobs = 0, jobs = null,
  downloads = null, reports = [] } = {}) {
  const list = [];
  // A game that crashed or stuttered (logic/game-diagnostics.mjs reportCards), until it is dismissed.
  for (const card of Array.isArray(reports) ? reports : [])
    if (card && (card.kind === 'game-crash' || card.kind === 'game-lag') && card.id) list.push(card);
  if (recording) {
    const elapsed = recordingSince > 0 ? Math.max(0, Math.floor((now - recordingSince) / 1000)) : 0;
    // What is recorded (the screen or a game) and its sound (capture.mjs recordingAudioModes), for the scene.
    list.push({ kind: 'recording', elapsedSeconds: elapsed, source: recordingSource === 'game' ? 'game' : 'screen',
      audio: ['system', 'microphone', 'both', 'none'].includes(recordingAudio) ? recordingAudio : '' });
  }
  if (tool) list.push({ kind: 'tool', tool: String(tool) });
  if (recoloring) list.push({ kind: 'recolor' });
  if (screenShare) list.push({ kind: 'screen-share' });
  if (meeting && meeting.phase === 'live' && typeof meeting.title === 'string')
    list.push({ kind: 'meeting', title: meeting.title, service: meeting.link ? String(meeting.link.service || '') : '',
      minutes: Math.max(0, Math.floor(meeting.minutes || 0)) });
  if (focus && (focus.phase === 'focus' || focus.phase === 'break'))
    list.push({ kind: focus.phase === 'focus' ? 'focus' : 'focus-break', remainingSeconds: Math.max(0, Math.floor(focus.remainingSeconds || 0)),
      totalSeconds: Math.max(0, Math.floor(focus.totalSeconds || 0)) });
  // A game left in the background: its name, how long the session has run, and the way back.
  // With several games waiting, `position` of `count` says which one it shows; the wheel goes through them.
  if (game && game.title) {
    const count = Math.max(1, Math.floor(game.count || 1));
    const activity = { kind: 'game', title: String(game.title), elapsedSeconds: Math.max(0, Math.floor(game.elapsedSeconds || 0)),
      position: Math.max(1, Math.min(count, Math.floor(game.position || 1))), count };
    if (game.waiting > 0) activity.waiting = Math.floor(game.waiting);
    list.push(activity);
  }
  if (missed && missed.count > 0)
    list.push({ kind: 'game-missed', count: Math.floor(missed.count), apps: Array.isArray(missed.apps) ? missed.apps.slice(0, 3).map(String) : [],
      played: Math.max(0, Math.floor(missed.played || 0)) });
  if (timerVisible) {
    const status = timer && ['running', 'paused', 'finished'].indexOf(timer.status) >= 0 ? timer.status : 'running';
    list.push({ kind: 'timer', status, remainingSeconds: Math.max(0, Math.floor((timer && timer.remainingSeconds) || 0)),
      totalSeconds: Math.max(0, Math.floor((timer && timer.durationSeconds) || 0)) });
  }
  // Steam downloading or processing shaders (logic/game-hub.mjs downloadActivity).
  if (downloads && downloads.title !== undefined && (downloads.count > 0))
    list.push({ kind: 'downloads', title: String(downloads.title || ''), count: Math.floor(downloads.count), shaders: downloads.shaders === true,
      progress: Number.isFinite(downloads.progress) ? Math.max(0, Math.min(1, downloads.progress)) : null,
      done: Math.max(0, Number(downloads.done) || 0), total: Math.max(0, Number(downloads.total) || 0),
      // Bytes a second over the last samples (game-hub.mjs downloadRate) and the game's art on disk.
      rate: Number.isFinite(downloads.rate) && downloads.rate > 0 ? downloads.rate : 0,
      art: typeof downloads.art === 'string' && downloads.art.startsWith('/') ? downloads.art : '' });
  if (jobs && jobs.count > 0)
    list.push({ kind: 'file-jobs', count: Math.floor(jobs.count), title: String(jobs.title || ''), detail: String(jobs.detail || ''),
      progress: Number.isFinite(jobs.progress) ? Math.max(0, Math.min(1, jobs.progress)) : null });
  else if (fileJobs > 0) list.push({ kind: 'file-jobs', count: Math.floor(fileJobs) });
  return list;
}

// The compact island reads the same process rows as the panel. Give it its own array: it can omit
// kinds shown by other widgets and put an unexpired notice first without changing the panel's list.
// Notifications for the island (`notice`, noticeActivity) come first, then a passing event. While the
// summary after a game shows, what waited during the game rides in it as its count (`missed`) instead
// of a card of its own.
export function compactIslandActivities(processes, transient, now = 0, elsewhere = [], notice = null) {
  const hidden = Array.isArray(elsewhere) && elsewhere.length ? elsewhere : null;
  let list = hidden ? processes.filter(item => !hidden.includes(item.kind)) : processes.slice();
  if (transient && transient.until > now && !(hidden && hidden.includes(transient.kind))) {
    let shown = transient;
    if (transient.kind === 'game-summary') {
      const missed = list.find(item => item.kind === 'game-missed');
      if (missed) {
        shown = Object.assign({}, transient, { missed: missed.count });
        list = list.filter(item => item !== missed);
      }
    }
    list.unshift(shown);
  }
  if (notice) list.unshift(notice);
  return list;
}

export function islandActivities(input = {}) {
  return compactIslandActivities(islandProcesses(input), input.transient, input.now, input.elsewhere, input.notice || null);
}

// Things that last get bar widgets of their own, which take them off the island while they are placed:
// the widget's module id and the activity kinds it shows.
export const widgetKinds = Object.freeze({
  'pentad.focus': Object.freeze(['focus', 'focus-break', 'timer']),
  'pentad.work': Object.freeze(['downloads', 'file-jobs']),
});

// The kinds the island leaves to placed, enabled widgets of `widgetKinds`.
export function kindsElsewhere(placements) {
  const kinds = [];
  for (const placement of Array.isArray(placements) ? placements : []) {
    const own = placement && placement.enabled !== false ? widgetKinds[placement.moduleId] : null;
    if (own) for (const kind of own) if (kinds.indexOf(kind) < 0) kinds.push(kind);
  }
  return kinds;
}

// What one of those widgets shows: the activities of its kinds, most important first.
export function widgetActivities(moduleId, input = {}) {
  const own = widgetKinds[moduleId] || [];
  return islandProcesses(input).filter(item => own.indexOf(item.kind) >= 0);
}

// The most important activity besides music, or `null`.
export function islandActivity(input = {}) {
  const list = islandActivities(input);
  return list.length ? list[0] : null;
}

// The two places the island has in the bar: the main island and a small bubble beside it. Music keeps
// the main island while it plays and the most important activity becomes the bubble, so neither hides
// the other. Without music the most important activity is the main island and the next one the bubble.
// Only one bubble ever shows, so the island stays narrow. `{ main, side }`, each an activity or null;
// `main` is null while the player has the main island.
// A device that just connected is said inside the main island itself, for its moment, even over music.
export function islandSlots(activities, hasPlayer = false) {
  const list = Array.isArray(activities) ? activities.filter(Boolean) : [];
  if (hasPlayer && !inlineActivity(list[0])) return { main: null, side: list[0] || null };
  return { main: list[0] || null, side: list[1] || null };
}

// An activity the compact island says in full (its name, not one short fact), so no card drops for it.
export function inlineActivity(activity) {
  return !!activity && activity.kind === 'device';
}

// The slots' shape, as activityKey says for one activity.
export function slotsKey(slots) {
  return slots ? activityKey(slots.main) + '#' + activityKey(slots.side) : '#';
}

// What makes two activities different for the island's shape: their kind and what they name, not the
// numbers that tick inside them (time, percent, count). While the pointer rests on the island a change
// of this key waits, so the island never moves under a click.
export function activityKey(activity) {
  if (!activity) return '';
  return [activity.kind, activity.title || '', activity.tool || '', activity.path || '', activity.status || '',
    activity.reminder || '', activity.label || '', activity.tone || ''].join('|');
}

// "1.2 GB" for a download's size.
function bytes(value) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let amount = Math.max(0, Number(value) || 0);
  let unit = 0;
  while (amount >= 1000 && unit < units.length - 1) { amount /= 1000; unit += 1; }
  return unit === 0 ? `${Math.round(amount)} B` : `${amount < 10 ? amount.toFixed(1) : Math.round(amount)} ${units[unit]}`;
}

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

// The row the island draws for an activity: a Material icon path under assets/icons/material/, a tone
// for the icon (error, warning, success, accent or plain text), a title and a quieter detail. `busy` turns
// the disc's rim into a progress ring around the icon; `pulse` swaps the icon for a breathing dot (a recording).
// In the bar the island shows only the icon and `value`, one short fact (a time, a count); work with a
// queue has no fact: its ring shows how far the running job is and, in turns, one segment per job
// (`segments`, the running one included);
// title and detail are for screen readers and the Activity feed.
// `more` and `action` are for the capsule that grows out of the bar under the island on hover: only what
// the island does not already say (a game's name, a file, the apps that wrote) and the one thing to do.
// With neither, nothing grows. `rim` is the state the disc's rim draws (activityRim).
export function activityPresentation(activity, text = english, plural = englishPlural) {
  const view = describe(activity, text, plural);
  if (!view) return null;
  Object.assign(view, { value: view.value !== undefined ? view.value : compactValue(activity), action: view.hoverTitle || '',
    rim: activityRim(activity, view) });
  view.more = capsuleText(activity, view, text);
  view.card = cardOf(activity, view, text, plural);
  view.drops = view.more !== '' || view.action !== '' || activity.kind === 'notice' || activity.kind === 'notices';
  return inlineActivity(activity) ? Object.assign(view, { inline: true }) : view;
}

// The share of a countdown still to go, 0..1, or null when its length is not known.
function remainingShare(activity) {
  return activity.totalSeconds > 0 ? Math.max(0, Math.min(1, activity.remainingSeconds / activity.totalSeconds)) : null;
}

// The state the rim of the island's disc draws, or null for a plain disc. The icon in the disc says what
// it is; the rim says how far it is, so the island never says the same thing twice:
//   level     { level 0..1 }   filled as far as a battery (the laptop's while it charges or runs low, a device's)
//   countdown { level 0..1 }   the time still to go, emptying as it runs out (focus, a break, the timer)
// Work in progress keeps its turning ring (`busy`, with `progress` and `segments`).
export function activityRim(activity) {
  if (!activity) return null;
  switch (activity.kind) {
    case 'charging':
    case 'battery-low':
      return Number.isFinite(activity.percent) ? { kind: 'level', level: activity.percent / 100 } : null;
    case 'device':
      return Number.isFinite(activity.battery) ? { kind: 'level', level: activity.battery / 100 } : null;
    case 'focus':
    case 'focus-break':
    case 'timer': {
      if (activity.kind === 'timer' && activity.status === 'finished') return null;
      const share = remainingShare(activity);
      return share === null ? null : { kind: 'countdown', level: share };
    }
    default: return null;
  }
}

// The one short fact the compact island shows beside its icon, or ''.
export function compactValue(activity) {
  if (!activity) return '';
  switch (activity.kind) {
    case 'recording': return formatTimer(activity.elapsedSeconds);
    case 'focus':
    case 'focus-break': return formatTimer(activity.remainingSeconds);
    case 'timer': return activity.status === 'finished' ? '' : formatTimer(activity.remainingSeconds);
    case 'game': return activity.count > 1 ? `${activity.position}/${activity.count}` : '';
    case 'game-missed': return String(activity.count);
    case 'charging':
    case 'battery-low': return activity.percent === null || activity.percent === undefined ? '' : `${activity.percent}%`;
    // The device's battery is the rim of its disc; the name is the fact.
    case 'device': return String(activity.label || '') || (activity.battery === null || activity.battery === undefined ? '' : `${activity.battery}%`);
    case 'game-summary': return activity.fps > 0 ? `${activity.fps} FPS` : '';
    case 'game-lag': return String(activity.count);
    case 'notice': return shortName(activity.title || activity.app);
    case 'notices': return String(activity.count);
    // The meeting's name is the fact; a long one is cut so the island stays narrow.
    case 'meeting': return activity.title.length > 20 ? activity.title.slice(0, 19).replace(/\s+$/, '') + '…' : activity.title;
    default: return '';
  }
}

const shortName = name => {
  const value = String(name || '').trim();
  return value.length > 20 ? value.slice(0, 19).replace(/\s+$/, '') + '…' : value;
};

// The card under the island (IslandCard), one layout for every activity: a header with the icon, a
// title and a quiet fact at its end (`meta`), at most two lines of text or, for several
// notifications, one row per app ({ title, text, count }), and at most two buttons: `secondary`
// ({ id, label }) and `primary` (the activity's own action, id 'primary', or 'reply' to open the reply
// field). `reply` says the card can take a typed reply.
function cardOf(activity, view, text, plural) {
  const card = { icon: view.icon, tone: view.tone, title: String(view.title || ''), meta: '', lines: [], rows: [],
    primary: view.action ? { id: 'primary', label: view.action } : null, secondary: null, reply: false };
  const line = value => { if (value && card.lines.length < 2) card.lines.push(String(value)); };
  const notifications = count => ({ id: 'notifications', label: text('Notifications {count}', { count }) });
  switch (activity.kind) {
    case 'game':
      card.meta = formatTimer(activity.elapsedSeconds);
      line(activity.waiting > 0 ? plural(activity.waiting, '{count} notification is waiting', '{count} notifications are waiting')
        : text('In the background'));
      if (activity.count > 1) line(text('Game {position} of {count}', { position: activity.position, count: activity.count }));
      if (activity.waiting > 0) card.secondary = notifications(activity.waiting);
      break;
    case 'game-missed':
      card.meta = activity.played >= 60 ? duration(activity.played, text) : '';
      line(activity.apps.slice(0, 3).join(', '));
      break;
    case 'meeting':
      card.meta = view.detail;
      line(activity.service ? text('On {service}', { service: activity.service }) : '');
      break;
    case 'game-summary': {
      card.title = activity.title + ' · ' + duration(activity.played, text);
      const speed = [];
      if (activity.fps > 0) speed.push(text('{fps} FPS', { fps: activity.fps }));
      if (activity.low1 > 0) speed.push(text('1% low {fps}', { fps: activity.low1 }));
      if (activity.temperature > 0) speed.push(text('GPU up to {degrees} °C', { degrees: activity.temperature }));
      line(speed.join(', '));
      if (activity.stutters > 0) line(causeText(activity.lagCause, activity.lagName, text));
      if (activity.missed > 0) card.secondary = notifications(activity.missed);
      card.primary = activity.captures > 0 ? { id: 'primary', label: text('Clips {count}', { count: activity.captures }) } : null;
      break;
    }
    case 'notice':
      card.title = activity.title && activity.app ? activity.title + ' · ' + activity.app : activity.title || activity.app;
      line(activity.body);
      card.secondary = { id: 'dismiss', label: text('Close') };
      card.reply = activity.reply === true;
      if (card.reply) Object.assign(card, { replyHint: text('Reply…'), sendLabel: text('Send') });
      card.primary = card.reply ? { id: 'reply', label: text('Reply') } : activity.opens ? { id: 'primary', label: text('Open') } : null;
      break;
    case 'notices':
      card.rows = activity.groups.slice(0, NOTICE_ROWS).map(group => ({ title: group.names.length ? group.names.join(', ') : group.app,
        text: group.body, count: group.count }));
      if (activity.groups.length > NOTICE_ROWS)
        line(plural(activity.groups.length - NOTICE_ROWS, '{count} more app', '{count} more apps'));
      card.secondary = { id: 'dismiss', label: text('Clear') };
      card.primary = { id: 'primary', label: text('Show all') };
      break;
    case 'timer':
      card.meta = activity.status === 'finished' ? '' : formatTimer(activity.remainingSeconds);
      line(activity.status === 'paused' ? text('Paused') : '');
      break;
    case 'tool':
    case 'recolor':
      break;
    default:
      // Only what the capsule had to say: a charger's percent is the island's own fact already.
      if (view.more && view.detail && view.detail !== card.title) line(view.detail);
  }
  return card;
}

// What the capsule under the island says: only what the island does not, or ''.
function capsuleText(activity, view, text) {
  const join = parts => parts.filter(Boolean).join(' · ');
  switch (activity.kind) {
    case 'game': {
      const parts = [activity.title, formatTimer(activity.elapsedSeconds)];
      if (activity.waiting > 0) parts.push(text('{count} waiting', { count: activity.waiting }));
      return join(parts);
    }
    case 'game-missed': return activity.apps.slice(0, 3).join(', ');
    case 'meeting': return [activity.minutes > 0 ? text('In {count} min', { count: activity.minutes }) : '',
      activity.service ? text('On {service}', { service: activity.service }) : ''].filter(Boolean).join(' · ');
    case 'game-summary': {
      const parts = [activity.title, text('Played {time}', { time: duration(activity.played, text) })];
      if (activity.low1 > 0) parts.push(text('1% low {fps}', { fps: activity.low1 }));
      if (activity.temperature > 0) parts.push(text('GPU {degrees} °C', { degrees: activity.temperature }));
      if (activity.stutters > 0) parts.push(causeText(activity.lagCause, activity.lagName, text));
      return join(parts);
    }
    case 'game-crash':
    case 'game-lag': return join([view.title, view.detail]);
    case 'timer': return activity.status === 'paused' ? text('Paused') : activity.status === 'finished' ? text('Timer finished') : '';
    case 'game-reminder':
    case 'game-played':
    case 'game-week':
    case 'game-friends':
    case 'downloads':
    case 'file-jobs':
    case 'tool-result': return join([view.title, view.detail]);
    case 'tool':
    case 'recolor': return view.title;
    case 'notice': return view.detail;
    case 'notices': return view.detail;
    default: return '';
  }
}

function describe(activity, text, plural) {
  if (!activity) return null;
  switch (activity.kind) {
    case 'notice': {
      const view = { icon: 'activity/notifications-active', tone: 'accent', title: activity.title || activity.app,
        detail: activity.body };
      return activity.reply ? Object.assign(view, { hoverIcon: 'notifications/reply', hoverTitle: text('Reply') })
        : activity.opens ? Object.assign(view, { hoverIcon: 'activity/notifications-active', hoverTitle: text('Open') }) : view;
    }
    case 'notices':
      return { icon: 'activity/notifications-active', tone: 'accent',
        title: plural(activity.count, '{count} new notification', '{count} new notifications'),
        detail: activity.groups.map(group => group.app).join(', '),
        hoverIcon: 'activity/notifications-active', hoverTitle: text('Show all') };
    case 'recording':
      return { icon: 'activity/radio-button-checked', tone: 'error', pulse: true, title: text('Recording'),
        detail: formatTimer(activity.elapsedSeconds), hoverIcon: 'activity/stop-circle', hoverTitle: text('Stop recording') };
    case 'screen-share':
      return { icon: 'activity/cast', tone: 'warning', title: text('Sharing screen'), detail: '', value: text('Live') };
    case 'meeting': {
      const view = { icon: 'videocam', tone: 'accent', title: activity.title,
        detail: activity.minutes > 0 ? text('In {count} min', { count: activity.minutes }) : text('Started') };
      return activity.service ? Object.assign(view, { hoverIcon: 'videocam', hoverTitle: text('Join') }) : view;
    }
    case 'focus':
      return { icon: 'activity/target', tone: 'accent', title: text('Focus'), detail: formatTimer(activity.remainingSeconds),
        hoverIcon: 'activity/stop-circle', hoverTitle: text('End focus session') };
    case 'focus-break':
      return { icon: 'controls/coffee', tone: 'success', title: text('Break'), detail: formatTimer(activity.remainingSeconds),
        hoverIcon: 'activity/stop-circle', hoverTitle: text('End break') };
    case 'game': {
      const parts = [formatTimer(activity.elapsedSeconds)];
      if (activity.count > 1) parts.push(`${activity.position}/${activity.count}`);
      if (activity.waiting > 0) parts.push(plural(activity.waiting, '{count} waiting', '{count} waiting'));
      return { icon: 'activity/sports-esports', tone: 'text', title: activity.title, detail: parts.join(' · '),
        hoverIcon: 'activity/sports-esports', hoverTitle: text('Resume') };
    }
    case 'game-missed': {
      const parts = [];
      if (activity.played >= 60) parts.push(duration(activity.played, text));
      parts.push(plural(activity.count, '{count} notification', '{count} notifications'));
      if (activity.apps.length) parts.push(activity.apps.slice(0, 2).join(', '));
      return { icon: 'activity/notifications-active', tone: 'text', title: text('While you played'), detail: parts.join(' · '),
        hoverIcon: 'notifications', hoverTitle: text('Show notifications') };
    }
    case 'game-reminder':
      return activity.reminder === 'late'
        ? { icon: 'controls/bedtime', tone: 'warning', title: text('It is getting late'),
          detail: text('Playing for {time}', { time: duration(activity.played, text) }) }
        : { icon: 'controls/coffee', tone: 'warning', title: text('Time for a break?'),
          detail: text('Playing for {time}', { time: duration(activity.played, text) }) };
    case 'game-crash':
      return { icon: 'activity/error', tone: 'error',
        title: activity.title ? text(activity.early ? '{game} did not start' : '{game} crashed', { game: activity.title })
          : text(activity.early ? 'The game did not start' : 'The game crashed'),
        detail: causeText(activity.cause, activity.name, text), hoverIcon: 'activity/error', hoverTitle: text('Show what happened') };
    case 'game-lag':
      return { icon: 'controls/speed', tone: 'warning',
        title: plural(activity.count, '{count} stutter', '{count} stutters') + (activity.title ? ` · ${activity.title}` : ''),
        detail: causeText(activity.cause, activity.name, text), hoverIcon: 'controls/speed', hoverTitle: text('Show why') };
    case 'game-week': {
      const parts = [duration(activity.total, text)];
      if (activity.top) parts.push(text('Mostly {game}', { game: activity.top }));
      if (activity.captures > 0) parts.push(plural(activity.captures, '{count} capture', '{count} captures'));
      return { icon: 'activity/leaderboard', tone: 'accent', title: text('Your week in games'), detail: parts.join(' · '),
        hoverIcon: 'activity/leaderboard', hoverTitle: text('Show the card') };
    }
    case 'game-friends': {
      const names = activity.names.slice(0, 2).join(', ') + (activity.count > 2 ? ' +' + (activity.count - 2) : '');
      return { icon: 'activity/sports-esports', tone: 'accent',
        title: activity.count === 1 ? text('{name} is playing', { name: names }) : text('{names} are playing', { names }),
        detail: activity.game || text('Different games'),
        hoverIcon: 'tools/chat-bubble', hoverTitle: activity.id ? text('Message') : text('Open friends') };
    }
    case 'game-played':
      return { icon: 'activity/sports-esports', tone: 'text', title: activity.title,
        detail: text('Played {time}', { time: duration(activity.played, text) }) };
    case 'game-summary': {
      const parts = [text('Played {time}', { time: duration(activity.played, text) })];
      if (activity.fps > 0) parts.push(text('{fps} FPS', { fps: activity.fps }));
      if (activity.low1 > 0) parts.push(text('1% low {fps}', { fps: activity.low1 }));
      if (activity.temperature > 0) parts.push(text('GPU {degrees} °C', { degrees: activity.temperature }));
      if (activity.stutters > 0) parts.push(plural(activity.stutters, '{count} stutter', '{count} stutters'));
      if (activity.captures > 0) parts.push(plural(activity.captures, '{count} capture', '{count} captures'));
      const view = { icon: 'activity/trophy', tone: 'warning', title: activity.title, detail: parts.join(' · ') };
      return activity.captures > 0 ? Object.assign(view, { hoverIcon: 'activity/replay', hoverTitle: text('Show captures') }) : view;
    }
    case 'downloads': {
      const title = activity.shaders ? text('Processing shaders')
        : activity.count > 1 ? plural(activity.count, '{count} download', '{count} downloads') : text('Downloading');
      const parts = [];
      if (activity.title) parts.push(activity.title);
      if (!activity.shaders && activity.total > 0) parts.push(text('{done} of {total}', { done: bytes(activity.done), total: bytes(activity.total) }));
      if (Number.isFinite(activity.progress)) parts.push(`${Math.round(activity.progress * 100)}%`);
      if (!activity.shaders && activity.rate > 0) {
        parts.push(text('{rate}/s', { rate: bytes(activity.rate) }));
        if (activity.total > activity.done)
          parts.push(text('{time} left', { time: duration(Math.ceil((activity.total - activity.done) / activity.rate), text) }));
      }
      return { icon: 'activity/download', tone: 'text', busy: true, title, detail: parts.join(' · '), segments: activity.count,
        progress: Number.isFinite(activity.progress) ? activity.progress : null };
    }
    case 'timer':
      return activity.status === 'finished'
        ? { icon: 'activity/timer', tone: 'success', title: text('Finished'), detail: '' }
        : { icon: 'activity/timer', tone: 'text', title: text('Timer'),
          detail: formatTimer(activity.remainingSeconds) + (activity.status === 'paused' ? ' · ' + text('paused') : '') };
    case 'charging':
      return { icon: 'activity/bolt', tone: 'success', title: text('Charging'),
        detail: activity.percent === null ? '' : `${activity.percent}%` };
    case 'battery-low':
      return { icon: 'activity/battery-android-alert', tone: 'error', title: text('Low battery'),
        detail: text('{percent}% left', { percent: activity.percent }) };
    case 'device':
      return { icon: deviceIcon(activity.deviceKind, activity.label), tone: 'text',
        title: activity.label || text('Bluetooth device'),
        detail: activity.battery === null ? text('Connected') : `${activity.battery}%` };
    case 'tool':
      return { icon: 'activity/sync', tone: 'text', busy: true, title: workingTitle(activity.tool, text), detail: '' };
    case 'recolor':
      return { icon: 'tools/palette', tone: 'text', busy: true, title: text('Applying colors'), detail: '' };
    case 'tool-result':
      return activity.path
        ? { icon: 'activity/check-circle', tone: activity.tone, title: activity.title, detail: activity.detail,
          hoverIcon: activity.edit ? 'tools/content-cut' : 'media/play-arrow', hoverTitle: activity.edit ? text('Edit') : /\.(png|jpe?g|webp)$/i.test(activity.path) ? text('Open') : text('Play') }
        : { icon: activity.tone === 'error' ? 'activity/error' : 'activity/check-circle', tone: activity.tone,
          title: activity.title, detail: activity.detail };
    case 'file-jobs':
      return { icon: 'activity/sync', tone: 'text', busy: true, segments: activity.count,
        progress: Number.isFinite(activity.progress) ? activity.progress : null,
        title: activity.title || plural(activity.count, 'Processing {count} file task', 'Processing {count} file tasks'),
        detail: activity.detail || '' };
    default:
      return null;
  }
}

// What a screen reader says for one place of the island (the main island or the bubble): the activity's
// title and detail, the playing track when the island is the player, else the island's own name.
export function spokenName(view, player, text = english) {
  if (view) {
    const parts = [view.title, view.detail].filter(part => typeof part === 'string' && part.trim() !== '');
    if (parts.length) return parts.join(', ');
  }
  if (player) {
    const title = String(player.title || player.name || '').trim();
    const artist = String(player.artist || '').trim();
    if (title && artist) return text('{title} by {artist}', { title, artist });
    if (title) return title;
  }
  return text('Activity');
}
