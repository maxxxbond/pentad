// Per-app notification rules and automatic Do not disturb. Both live in the interface document:
//
//   notificationRules   { "<app key>": "quiet" | "off" | "through" }. An app that is not listed shows
//                       popups. "quiet" keeps its notifications in the center without a popup; "off"
//                       drops them, so they never reach the center either; "through" shows its popups
//                       also while Do not disturb is on by itself (a game, fullscreen, a schedule).
//   focusFullscreen     Do not disturb while the focused window is fullscreen (a game, a film, slides).
//   focusScreenShare    Do not disturb while the screen or a window is being shared.
//   focusSchedule       Do not disturb every day between focusFrom and focusTo ("HH:MM", local time;
//                       a range that passes midnight runs overnight).
//   focusSummary        When automatic Do not disturb ends, one card counts the notifications it kept
//                       off the screen (logic/notifications.mjs heldSummary).
// A running focus session (services.focusSessions) is one more automatic reason, "focus-session", and
// a game that has the screen (services.gameMode) is another, "game".
//
// Automatic Do not disturb is separate from the switch the user flips: it is never saved, it ends by
// itself, and a critical notification (a low battery, a failed backup) still shows its popup.

export const maxRules = 200;
const maxKeyLength = 128;
const timePattern = /^([01]\d|2[0-3]):([0-5]\d)$/;
const ruleValues = ['quiet', 'off', 'through'];

export const focusDefaults = Object.freeze({
  focusFullscreen: true,
  focusScreenShare: true,
  focusSchedule: false,
  focusFrom: '22:00',
  focusTo: '07:00',
  focusSummary: true,
});

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

export function isTime(value) {
  return typeof value === 'string' && timePattern.test(value);
}

export function minutesOf(value) {
  const match = timePattern.exec(String(value));
  return match ? Number(match[1]) * 60 + Number(match[2]) : null;
}

// The key an app's rule is stored under: its desktop entry when it sends one, else its name.
export function appKey(record) {
  if (!record) return '';
  const entry = String(record.desktopEntry || '').trim().toLowerCase();
  const name = String(record.app || '').trim().toLowerCase();
  return (entry || name).slice(0, maxKeyLength);
}

// A valid rules object: known values, bounded keys, "show" left out because it is the default.
export function validRules(value) {
  if (!isObject(value)) return false;
  const entries = Object.entries(value);
  return entries.length <= maxRules && entries.every(([key, rule]) =>
    key !== '' && key.length <= maxKeyLength && ruleValues.includes(rule));
}

export function ruleFor(rules, record) {
  if (!isObject(rules)) return 'show';
  const rule = rules[appKey(record)];
  return ruleValues.includes(rule) ? rule : 'show';
}

// The rules after one change; "show" removes the entry.
export function withRule(rules, key, rule) {
  const next = Object.assign({}, isObject(rules) ? rules : {});
  if (!key) return next;
  if (ruleValues.includes(rule)) next[key] = rule;
  else delete next[key];
  return next;
}

// Rows for the settings list: every app with a rule, then every app seen in the history, by name.
export function knownApps(history, rules) {
  const rows = new Map();
  for (const record of Array.isArray(history) ? history : []) {
    const key = appKey(record);
    if (!key || rows.has(key)) continue;
    rows.set(key, { key, name: String(record.app || key), icon: String(record.icon || ''), rule: ruleFor(rules, record) });
  }
  if (isObject(rules)) {
    for (const [key, rule] of Object.entries(rules)) {
      if (!rows.has(key) && ruleValues.includes(rule))
        rows.set(key, { key, name: key, icon: '', rule });
    }
  }
  return Array.from(rows.values()).sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
    || a.key.localeCompare(b.key));
}

// Calls ring through automatic Do not disturb when `calls` is on: a notification whose category is a
// call ("call", "call.incoming", "x-gnome.call"…). An app rule of its own always wins.
export function effectiveRule(rules, record, calls) {
  const rule = ruleFor(rules, record);
  if (rule !== 'show' || !calls || !record) return rule;
  return /(^|[.-])call([.-]|$)/i.test(String(record.category || '')) ? 'through' : rule;
}

// Whether a window from `hyprctl clients` covers the screen. Hyprland's fullscreen state is 0 for none,
// 1 for maximised, 2 for fullscreen and 3 for both; a maximised window still shows the bar and is
// ordinary work, so it never starts Do not disturb. Older Hyprland reports a boolean with a separate
// fullscreenMode, where 1 is maximised.
export function coversScreen(details) {
  if (!isObject(details)) return false;
  if (typeof details.fullscreen === 'boolean') return details.fullscreen && details.fullscreenMode !== 1;
  return Number.isFinite(details.fullscreen) && details.fullscreen >= 2;
}

// The outputs whose shown workspace has a window covering the screen. `monitors` holds
// { name, workspace } and `windows` holds { workspace, details } with Hyprland's client record as
// details; a workspace is compared by identity, so any object or id works. A maximised window does
// not count: the bar still shows and Hyprland does not scan it out.
export function fullscreenOutputs(monitors, windows) {
  const list = Array.isArray(windows) ? windows : [];
  const names = [];
  for (const monitor of Array.isArray(monitors) ? monitors : []) {
    if (!isObject(monitor) || !monitor.name || monitor.workspace === null || monitor.workspace === undefined) continue;
    if (list.some(window => isObject(window) && window.workspace === monitor.workspace && coversScreen(window.details)))
      names.push(String(monitor.name));
  }
  return names;
}

export function focusSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const flag = (key) => typeof value[key] === 'boolean' ? value[key] : focusDefaults[key];
  return {
    fullscreen: flag('focusFullscreen'),
    screenShare: flag('focusScreenShare'),
    schedule: flag('focusSchedule'),
    from: isTime(value.focusFrom) ? value.focusFrom : focusDefaults.focusFrom,
    to: isTime(value.focusTo) ? value.focusTo : focusDefaults.focusTo,
    summary: flag('focusSummary'),
  };
}

// Whether a local time (minutes since midnight) falls in [from, to). Equal ends mean the whole day.
export function inWindow(minutes, from, to) {
  const start = minutesOf(from), end = minutesOf(to);
  if (start === null || end === null) return false;
  if (start === end) return true;
  return start < end ? minutes >= start && minutes < end : minutes >= start || minutes < end;
}

// Milliseconds from `date` to the next edge of the scheduled window, so a timer can wake up then.
export function nextScheduleChange(date, from, to) {
  const start = minutesOf(from), end = minutesOf(to);
  if (start === null || end === null || start === end) return null;
  const now = date.getHours() * 60 + date.getMinutes();
  const ahead = edge => ((edge - now + 1440) % 1440 || 1440);
  const minutes = Math.min(ahead(start), ahead(end));
  return minutes * 60000 - date.getSeconds() * 1000 - date.getMilliseconds();
}

// The automatic state now. `snoozed` is the reason the user switched off for this time; it holds
// until that reason ends, so the next fullscreen game or the next evening starts it again.
export function focusState({ settings, minutes = 0, fullscreen = false, screenShare = false, session = false, game = false, snoozed = '' } = {}) {
  const options = settings || focusSettings({});
  const reasons = [];
  // A focus session the person started always counts; it ends with the session.
  if (session) reasons.push('focus-session');
  // Game mode holds popups while a game has the screen (services.gameMode); its own switch decides.
  if (game) reasons.push('game');
  if (options.screenShare && screenShare) reasons.push('screen-share');
  if (options.fullscreen && fullscreen) reasons.push('fullscreen');
  if (options.schedule && inWindow(minutes, options.from, options.to)) reasons.push('schedule');
  const reason = reasons.find(item => item !== snoozed) || '';
  return { active: reason !== '', reason, reasons };
}

// The snooze that is still meaningful: it drops once its reason has ended.
export function keepSnooze(snoozed, reasons) {
  return snoozed && Array.isArray(reasons) && reasons.includes(snoozed) ? snoozed : '';
}
