import { formatTimer } from './clock.mjs';
import { workingTitle } from './tool-feedback.mjs';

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

export function transientFrom(event, now) {
  return event ? Object.assign({}, event, { until: now + TRANSIENT_MS }) : null;
}

// A desktop tool's result (logic/tool-feedback.mjs feedbackFor or exportFeedback) as a passing event.
// `source` says where it came from: 'jobs' for a sidebar tool job, whose result the island opens.
export function toolResultEvent(feedback, source = '') {
  if (!feedback || !feedback.title) return null;
  const event = { kind: 'tool-result', tone: feedback.tone === 'error' ? 'error' : 'success',
    title: String(feedback.title), detail: String(feedback.detail || '') };
  return source ? Object.assign(event, { source: String(source) }) : event;
}

// Pressing the island while it shows sidebar tool jobs, or a job's result, opens the Activity list.
export function opensActivity(activity) {
  return !!activity && (activity.kind === 'file-jobs' || (activity.kind === 'tool-result' && activity.source === 'jobs'));
}

// What the island shows besides music, most important first: a passing event for a moment, then a
// screen recording, a desktop tool at work (`tool` names it, such as 'ocr'), screen sharing, a voice
// call (`voice`, logic/discord-voice.mjs voiceActivity), a focus
// session or its break, a game waiting in the background, the timer, and running file jobs. `null`
// leaves the island to the player or the idle logo. `jobs` (logic/jobs.mjs islandJobs) names the job
// and how far it is; without it the island only counts `fileJobs`.
export function islandActivity({ now = 0, transient = null, recording = false, recordingSince = 0, tool = '',
  screenShare = false, voice = null, focus = null, game = null, timerVisible = false, fileJobs = 0, jobs = null } = {}) {
  if (transient && transient.until > now) return transient;
  if (recording) {
    const elapsed = recordingSince > 0 ? Math.max(0, Math.floor((now - recordingSince) / 1000)) : 0;
    return { kind: 'recording', elapsedSeconds: elapsed };
  }
  if (tool) return { kind: 'tool', tool: String(tool) };
  if (screenShare) return { kind: 'screen-share' };
  if (voice && voice.kind === 'voice') return voice;
  if (focus && (focus.phase === 'focus' || focus.phase === 'break'))
    return { kind: focus.phase === 'focus' ? 'focus' : 'focus-break', remainingSeconds: Math.max(0, Math.floor(focus.remainingSeconds || 0)) };
  // A game left in the background: its name, how long the session has run, and the way back.
  // With several games waiting, `position` of `count` says which one it shows; the wheel goes through them.
  if (game && game.title) {
    const count = Math.max(1, Math.floor(game.count || 1));
    return { kind: 'game', title: String(game.title), elapsedSeconds: Math.max(0, Math.floor(game.elapsedSeconds || 0)),
      position: Math.max(1, Math.min(count, Math.floor(game.position || 1))), count };
  }
  if (timerVisible) return { kind: 'timer' };
  if (jobs && jobs.count > 0)
    return { kind: 'file-jobs', count: Math.floor(jobs.count), title: String(jobs.title || ''), detail: String(jobs.detail || ''),
      progress: Number.isFinite(jobs.progress) ? Math.max(0, Math.min(1, jobs.progress)) : null };
  if (fileJobs > 0) return { kind: 'file-jobs', count: Math.floor(fileJobs) };
  return null;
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
// icon for a turning progress ring.
export function activityPresentation(activity, text = english, plural = englishPlural) {
  if (!activity) return null;
  switch (activity.kind) {
    case 'recording':
      return { icon: 'activity/radio-button-checked', tone: 'error', title: text('Recording'),
        detail: formatTimer(activity.elapsedSeconds), hoverIcon: 'activity/stop-circle', hoverTitle: text('Stop recording') };
    case 'screen-share':
      return { icon: 'activity/screen-share', tone: 'warning', title: text('Sharing screen'), detail: '' };
    case 'voice':
      return voicePresentation(activity, text, plural);
    case 'focus':
      return { icon: 'focus', tone: 'text', title: text('Focus'), detail: formatTimer(activity.remainingSeconds),
        hoverIcon: 'activity/stop-circle', hoverTitle: text('End focus session') };
    case 'focus-break':
      return { icon: 'controls/coffee', tone: 'success', title: text('Break'), detail: formatTimer(activity.remainingSeconds),
        hoverIcon: 'activity/stop-circle', hoverTitle: text('End break') };
    case 'game':
      return { icon: 'activity/sports-esports', tone: 'text', title: activity.title,
        detail: activity.count > 1 ? `${formatTimer(activity.elapsedSeconds)} · ${activity.position}/${activity.count}` : formatTimer(activity.elapsedSeconds),
        hoverIcon: 'activity/sports-esports', hoverTitle: text('Resume') };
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
      return { icon: activity.tone === 'error' ? 'screenshot/error' : 'screenshot/check', tone: activity.tone,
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

// A voice call: who is speaking when someone is, else the channel and how many are in it. Muted or
// deafened turns the icon red. On a Discord call the island is the mute switch, as its hover says.
function voicePresentation(activity, text, plural) {
  const speakers = Array.isArray(activity.speakers) ? activity.speakers.filter(Boolean) : [];
  const muted = activity.mute === true || activity.deaf === true;
  const icon = activity.deaf ? 'volume-off' : activity.mute ? 'media/mic-off' : speakers.length > 0 ? 'media/graphic-eq' : 'devices/headset-mic';
  const tone = muted ? 'error' : speakers.length > 0 ? 'success' : 'text';
  if (activity.source !== 'discord')
    return { icon, tone, title: activity.label || 'Discord', detail: muted ? text('Muted') : text('In a call') };
  const view = speakers.length > 0
    ? { icon, tone, title: speakers[0], detail: speakers.length > 1 ? `+${speakers.length - 1}` : '' }
    : { icon, tone, title: activity.channel || text('Voice call'),
      detail: activity.deaf ? text('Deafened') : plural(activity.count, '{count} person', '{count} people') };
  if (activity.deaf) return Object.assign(view, { hoverIcon: 'devices/headphones', hoverTitle: text('Undeafen') });
  return Object.assign(view, activity.mute ? { hoverIcon: 'media/mic', hoverTitle: text('Unmute') }
    : { hoverIcon: 'media/mic-off', hoverTitle: text('Mute') });
}
