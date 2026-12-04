import { formatTimer } from './clock.mjs';
import { workingTitle } from './tool-feedback.mjs';
import { duration } from './focus-session.mjs';

// How long a passing event (a charger plugged in, a device connected) holds the island before the
// island goes back to what it showed.
export const TRANSIENT_MS = 3200;

const percentOf = value => Number.isFinite(value) ? Math.round(Math.max(0, Math.min(100, value))) : null;

// Plugging in a charger: the battery goes from discharging to charging. The first reading (no previous
// battery) is the state at start-up, not something the user just did, so it never counts.
export function chargingEvent(previous, next) {
  if (!previous || !next) return null;
  if (next.state !== 'charging' || previous.state !== 'discharging') return null;
  return { kind: 'charging', percent: percentOf(next.percent) };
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

// A result with a file to open (a saved clip or recording) stays longer, so there is time to press it.
export const FILE_RESULT_MS = 6000;

// A play time reminder holds a little longer, as the bar comes back over the game only for it.
export const REMINDER_MS = 8000;

export function transientMs(event) {
  if (event && event.kind === 'game-reminder') return REMINDER_MS;
  return event && event.kind === 'tool-result' && event.path ? FILE_RESULT_MS : TRANSIENT_MS;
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

// Pressing the island while it lists what waited during a game opens the notification center.
export function opensNotifications(activity) {
  return !!activity && activity.kind === 'game-missed';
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

// Pressing the island while it shows sidebar tool jobs, or a job's result, opens the Activity list.
export function opensActivity(activity) {
  return !!activity && (activity.kind === 'file-jobs' || (activity.kind === 'tool-result' && activity.source === 'jobs'));
}

// What the island shows besides music, most important first: a passing event for a moment, then a
// screen recording, a desktop tool at work (`tool` names it, such as 'ocr'), screen sharing, a focus
// session or its break, a game waiting in the background, what waited while a game had the screen
// (`missed`: { count, apps, played }), the timer (`timer`: { status, remainingSeconds }), and running file jobs. `null`
// leaves the island to the player or the idle logo. `jobs` (logic/jobs.mjs islandJobs) names the job
// and how far it is; without it the island only counts `fileJobs`.
export function islandActivity({ now = 0, transient = null, recording = false, recordingSince = 0, tool = '',
  screenShare = false, focus = null, game = null, missed = null, timerVisible = false, timer = null, fileJobs = 0, jobs = null } = {}) {
  if (transient && transient.until > now) return transient;
  if (recording) {
    const elapsed = recordingSince > 0 ? Math.max(0, Math.floor((now - recordingSince) / 1000)) : 0;
    return { kind: 'recording', elapsedSeconds: elapsed };
  }
  if (tool) return { kind: 'tool', tool: String(tool) };
  if (screenShare) return { kind: 'screen-share' };
  if (focus && (focus.phase === 'focus' || focus.phase === 'break'))
    return { kind: focus.phase === 'focus' ? 'focus' : 'focus-break', remainingSeconds: Math.max(0, Math.floor(focus.remainingSeconds || 0)) };
  // A game left in the background: its name, how long the session has run, and the way back.
  // With several games waiting, `position` of `count` says which one it shows; the wheel goes through them.
  if (game && game.title) {
    const count = Math.max(1, Math.floor(game.count || 1));
    const activity = { kind: 'game', title: String(game.title), elapsedSeconds: Math.max(0, Math.floor(game.elapsedSeconds || 0)),
      position: Math.max(1, Math.min(count, Math.floor(game.position || 1))), count };
    if (game.waiting > 0) activity.waiting = Math.floor(game.waiting);
    return activity;
  }
  if (missed && missed.count > 0)
    return { kind: 'game-missed', count: Math.floor(missed.count), apps: Array.isArray(missed.apps) ? missed.apps.slice(0, 3).map(String) : [],
      played: Math.max(0, Math.floor(missed.played || 0)) };
  if (timerVisible) {
    const status = timer && ['running', 'paused', 'finished'].indexOf(timer.status) >= 0 ? timer.status : 'running';
    return { kind: 'timer', status, remainingSeconds: Math.max(0, Math.floor((timer && timer.remainingSeconds) || 0)) };
  }
  if (jobs && jobs.count > 0)
    return { kind: 'file-jobs', count: Math.floor(jobs.count), title: String(jobs.title || ''), detail: String(jobs.detail || ''),
      progress: Number.isFinite(jobs.progress) ? Math.max(0, Math.min(1, jobs.progress)) : null };
  if (fileJobs > 0) return { kind: 'file-jobs', count: Math.floor(fileJobs) };
  return null;
}

// What makes two activities different for the island's shape: their kind and what they name, not the
// numbers that tick inside them (time, percent, count). While the pointer rests on the island a change
// of this key waits, so the island never moves under a click.
export function activityKey(activity) {
  if (!activity) return '';
  return [activity.kind, activity.title || '', activity.tool || '', activity.path || '', activity.status || '',
    activity.reminder || '', activity.label || '', activity.tone || ''].join('|');
}

const deviceIcons = Object.freeze({
  headphones: 'devices/headphones', headset: 'devices/headset-mic', speaker: 'volume-up',
  keyboard: 'devices/keyboard', mouse: 'devices/mouse', phone: 'devices/smartphone',
});

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

// The row the island draws for an activity: a Material icon path under assets/icons/material/, a tone
// for the icon (error, warning, success or plain text), a title and a quieter detail. `busy` swaps the
// icon for a turning progress ring; `pulse` swaps it for a breathing dot (a recording).
// In the bar the island shows only the icon and `value`, one short fact (a time, a percent, a count);
// title and detail are for the card that drops below it, with `action` naming its button.
export function activityPresentation(activity, text = english, plural = englishPlural) {
  const view = describe(activity, text, plural);
  if (!view) return null;
  return Object.assign(view, { value: compactValue(activity), action: view.hoverTitle || '' });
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
    case 'charging': return activity.percent === null || activity.percent === undefined ? '' : `${activity.percent}%`;
    case 'device': return activity.battery === null || activity.battery === undefined ? '' : `${activity.battery}%`;
    case 'file-jobs': return Number.isFinite(activity.progress) ? `${Math.round(activity.progress * 100)}%`
      : activity.count > 1 ? String(activity.count) : '';
    default: return '';
  }
}

function describe(activity, text, plural) {
  if (!activity) return null;
  switch (activity.kind) {
    case 'recording':
      return { icon: 'activity/radio-button-checked', tone: 'error', pulse: true, title: text('Recording'),
        detail: formatTimer(activity.elapsedSeconds), hoverIcon: 'activity/stop-circle', hoverTitle: text('Stop recording') };
    case 'screen-share':
      return { icon: 'activity/screen-share', tone: 'warning', title: text('Sharing screen'), detail: '' };
    case 'focus':
      return { icon: 'focus', tone: 'text', title: text('Focus'), detail: formatTimer(activity.remainingSeconds),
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
      return { icon: 'notifications', tone: 'text', title: text('While you played'), detail: parts.join(' · '),
        hoverIcon: 'notifications', hoverTitle: text('Show notifications') };
    }
    case 'game-reminder':
      return activity.reminder === 'late'
        ? { icon: 'controls/bedtime', tone: 'warning', title: text('It is getting late'),
          detail: text('Playing for {time}', { time: duration(activity.played, text) }) }
        : { icon: 'controls/coffee', tone: 'warning', title: text('Time for a break?'),
          detail: text('Playing for {time}', { time: duration(activity.played, text) }) };
    case 'game-played':
      return { icon: 'activity/sports-esports', tone: 'text', title: activity.title,
        detail: text('Played {time}', { time: duration(activity.played, text) }) };
    case 'timer':
      return activity.status === 'finished'
        ? { icon: 'activity/timer', tone: 'success', title: text('Finished'), detail: '' }
        : { icon: 'activity/timer', tone: 'text', title: text('Timer'),
          detail: formatTimer(activity.remainingSeconds) + (activity.status === 'paused' ? ' · ' + text('paused') : '') };
    case 'charging':
      return { icon: 'activity/bolt', tone: 'success', title: text('Charging'),
        detail: activity.percent === null ? '' : `${activity.percent}%` };
    case 'device':
      return { icon: deviceIcons[activity.deviceKind] || 'devices/bluetooth', tone: 'text',
        title: activity.label || text('Bluetooth device'),
        detail: activity.battery === null ? text('Connected') : `${activity.battery}%` };
    case 'tool':
      return { icon: 'activity/sync', tone: 'text', busy: true, title: workingTitle(activity.tool, text), detail: '' };
    case 'tool-result':
      return activity.path
        ? { icon: 'screenshot/check', tone: activity.tone, title: activity.title, detail: activity.detail,
          hoverIcon: activity.edit ? 'tools/content-cut' : 'media/play-arrow', hoverTitle: activity.edit ? text('Edit') : /\.(png|jpe?g|webp)$/i.test(activity.path) ? text('Open') : text('Play') }
        : { icon: activity.tone === 'error' ? 'screenshot/error' : 'screenshot/check', tone: activity.tone,
          title: activity.title, detail: activity.detail };
    case 'file-jobs':
      return { icon: 'activity/sync', tone: 'text', busy: true,
        progress: Number.isFinite(activity.progress) ? activity.progress : null,
        title: activity.title || plural(activity.count, 'Processing {count} file task', 'Processing {count} file tasks'),
        detail: activity.detail || '' };
    default:
      return null;
  }
}
