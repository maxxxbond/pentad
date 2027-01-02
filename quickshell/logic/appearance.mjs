// Light, dark or automatic, and the colour scheme apps are told to use.
//
// theme.appearance is "dark", "light" or "auto". "auto" is light from theme.lightFrom until
// theme.darkFrom (local "HH:MM") and dark for the rest of the day. Theme.qml resolves it to the
// appearance in effect and re-resolves at the next switch, so everything that reads
// Theme.config.appearance only ever sees "dark" or "light".
//
// theme.appThemes (on by default) also tells apps: org.gnome.desktop.interface color-scheme, which
// GTK 4, libadwaita, Qt 6 through the desktop portal, Firefox and Chromium follow, and gtk-theme
// for GTK 3 when the current theme has a light and a dark variant (tools/pentad_appearance.py).

export const appearances = Object.freeze(['dark', 'light', 'auto']);
export const appearanceDefaults = Object.freeze({ lightFrom: '07:00', darkFrom: '19:00', appThemes: true });
const timePattern = /^([01]\d|2[0-3]):([0-5]\d)$/;

function minutesOf(value) {
  const match = timePattern.exec(String(value));
  return match ? Number(match[1]) * 60 + Number(match[2]) : null;
}

export function isTime(value) {
  return typeof value === 'string' && timePattern.test(value);
}

function window(theme) {
  const value = theme && typeof theme === 'object' ? theme : {};
  return {
    from: minutesOf(isTime(value.lightFrom) ? value.lightFrom : appearanceDefaults.lightFrom),
    to: minutesOf(isTime(value.darkFrom) ? value.darkFrom : appearanceDefaults.darkFrom),
  };
}

// "dark" or "light" at `minutes` past local midnight.
export function effectiveAppearance(theme, minutes) {
  const mode = theme && theme.appearance;
  if (mode === 'light' || mode === 'dark') return mode;
  if (mode !== 'auto') return 'dark';
  const { from, to } = window(theme);
  if (from === to) return 'light';
  const light = from < to ? minutes >= from && minutes < to : minutes >= from || minutes < to;
  return light ? 'light' : 'dark';
}

// The theme document with its appearance resolved for `date`, ready for resolveTheme.
export function resolvedAt(theme, date) {
  const minutes = date.getHours() * 60 + date.getMinutes();
  return Object.assign({}, theme, { appearance: effectiveAppearance(theme, minutes) });
}

// Milliseconds from `date` until automatic mode switches next, or null when it never does.
export function nextSwitch(theme, date) {
  if (!theme || theme.appearance !== 'auto') return null;
  const { from, to } = window(theme);
  if (from === to) return null;
  const now = date.getHours() * 60 + date.getMinutes();
  const ahead = edge => ((edge - now + 1440) % 1440) || 1440;
  return Math.min(ahead(from), ahead(to)) * 60000 - date.getSeconds() * 1000 - date.getMilliseconds();
}

// The command that tells apps about the appearance, or null when the user keeps apps as they are.
export function appCommand(theme, appearance, helperPath, parentPid = null) {
  if (!theme || theme.appThemes === false || !helperPath) return null;
  const command = ['python3', '-I', helperPath, appearance === 'light' ? 'light' : 'dark'];
  if (parentPid !== null) {
    if (!Number.isSafeInteger(parentPid) || parentPid <= 1) return null;
    command.push('--parent-pid', String(parentPid));
  }
  return command;
}

// A single in-flight helper, tracking the latest desired value independently from the confirmed
// desktop setting. A stale completion can free the serial lane, but cannot confirm a new epoch.
export const appSyncAttempts = 3;
export const appSyncRetryDelays = Object.freeze([1500, 4000]);
const retryableAppSync = ['busy', 'failed', 'readback', 'transport'];
export function appSyncInitial() {
  return { desired: '', confirmed: '', epoch: 0, serial: 0, active: null, attempts: 0, status: 'idle', reason: '' };
}
export function appSyncDesired(state, desired) {
  desired = desired === 'dark' || desired === 'light' ? desired : '';
  if (desired === state.desired) return state;
  return Object.assign({}, state, { desired, confirmed: '', epoch: state.epoch + 1, attempts: 0,
    status: desired ? 'pending' : 'idle', reason: '' });
}
export function appSyncBegin(state) {
  if (!state.desired || state.active || state.status !== 'pending') return state;
  const serial = state.serial + 1;
  return Object.assign({}, state, { serial, attempts: state.attempts + 1, status: 'syncing', reason: '',
    active: { id: serial, epoch: state.epoch, appearance: state.desired } });
}
const appSyncReasons = ['busy', 'failed', 'readback', 'transport', 'no-schema', 'missing', 'refused', 'refused-gtk', 'unsafe-runtime', 'cancelled', 'legacy-default'];
export function appSyncReply(text, code, exitStatus, appearance) {
  try {
    const reply = typeof text === 'string' && text.length <= 2048 ? JSON.parse(text) : null;
    if (code !== 0 || exitStatus !== 0 || !reply || reply.appearance !== appearance || reply.scope !== 'gnome-interface'
        || typeof reply.ok !== 'boolean' || !Array.isArray(reply.changed)
        || reply.changed.some(key => key !== 'color-scheme' && key !== 'gtk-theme')
        || typeof reply.reason !== 'string') return { ok: false, reason: 'transport' };
    if (reply.ok && reply.verified === true && reply.reason === '') return { ok: true, reason: '' };
    if (!reply.ok && reply.verified === false && appSyncReasons.includes(reply.reason)) return { ok: false, reason: reply.reason };
  } catch (error) {}
  return { ok: false, reason: 'transport' };
}
export function appSyncFinish(state, id, result) {
  if (!state.active || state.active.id !== id) return state;
  const active = state.active;
  const next = Object.assign({}, state, { active: null });
  if (active.epoch !== state.epoch || active.appearance !== state.desired) return next;
  if (result.ok === true) return Object.assign(next, { confirmed: state.desired, status: 'confirmed', reason: '' });
  const reason = appSyncReasons.includes(result.reason) ? result.reason : 'transport';
  const retry = retryableAppSync.includes(reason) && state.attempts < appSyncAttempts;
  return Object.assign(next, { confirmed: '', status: retry ? 'waiting' : 'failed', reason });
}
export function appSyncRetry(state, epoch) {
  return state.desired && state.status === 'waiting' && state.epoch === epoch
    ? Object.assign({}, state, { status: 'pending', reason: '' }) : state;
}


// UI describes the verified system preference, not the colors of individual applications.
export function appSyncMessage(state) {
  if (state.status === 'confirmed') return 'GTK/GNOME appearance preference verified. Apps may keep their own colors.';
  if (state.status === 'pending' || state.status === 'syncing') return 'Synchronizing the system theme preference…';
  if (state.status === 'waiting') return 'Retrying the system theme preference…';
  if (state.status !== 'failed') return '';
  if (state.reason === 'missing' || state.reason === 'no-schema') return 'System theme settings are unavailable. Check the GTK settings backend.';
  if (state.reason === 'refused' || state.reason === 'refused-gtk') return 'The desktop refused the theme change.';
  if (state.reason === 'readback') return 'Could not verify the system theme preference.';
  if (state.reason === 'legacy-default') return 'This system has no explicit light preference. Apps may choose their own theme.';
  if (state.reason === 'unsafe-runtime') return 'System theme synchronization needs a private desktop session.';
  return 'Could not synchronize the system theme preference. Toggle this setting to try again.';
}
