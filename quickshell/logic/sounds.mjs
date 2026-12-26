// Interface sounds: which short sound goes with which moment, whether it may play now, and the
// command that plays it. Qt-free; services/Sounds.qml watches the shell and asks this module.
//
// The sounds are Pentad's own (quickshell/assets/sounds/*.oga, made by scripts/generate-sounds.py and generate-ratchet.py),
// played through PipeWire's pw-play. Without pw-play the shell is silent and nothing else changes.

// Every sound, by file name. Each belongs to one group, and each group has one switch in Settings.
export const SOUNDS = Object.freeze({
  'screenshot': 'capture',
  'copied': 'capture',
  'clip-saved': 'capture',
  'record-start': 'recording',
  'record-stop': 'recording',
  'notification': 'notifications',
  'notification-urgent': 'notifications',
  'volume': 'volume',
  'ratchet': 'ratchet',
  'device-connected': 'devices',
  'device-disconnected': 'devices',
  'error': 'errors',
});

// The interface document keys: the main switch, the level, and one switch per group.
export const GROUP_KEYS = Object.freeze({
  capture: 'soundCapture',
  recording: 'soundRecording',
  notifications: 'soundNotifications',
  volume: 'soundVolumeKeys',
  ratchet: 'soundRatchet',
  devices: 'soundDevices',
  errors: 'soundErrors',
});

// The sound a group plays when its switch is turned on in Settings, so people hear what they chose.
export const GROUP_SAMPLES = Object.freeze({
  capture: 'screenshot',
  recording: 'record-start',
  notifications: 'notification',
  volume: 'volume',
  devices: 'device-connected',
  errors: 'error',
});

export const VOLUMES = Object.freeze([10, 20, 30, 40, 50, 60, 70, 80, 90, 100]);

// The volume tick is off by default: a key held down repeats it, and most people only want the level.
export const soundDefaults = Object.freeze({
  sounds: true,
  soundVolume: 60,
  soundCapture: true,
  soundRecording: true,
  soundNotifications: true,
  soundVolumeKeys: false,
  soundRatchet: true,
  soundDevices: true,
  soundErrors: true,
});

const isObject = (value) => !!value && typeof value === 'object' && !Array.isArray(value);
const flag = (value, fallback) => typeof value === 'boolean' ? value : fallback;

export function validateSounds(value) {
  if (typeof value.sounds !== 'boolean') throw new Error('Invalid interface sounds switch');
  if (!VOLUMES.includes(value.soundVolume)) throw new Error('Invalid interface sounds volume');
  for (const key of Object.values(GROUP_KEYS)) {
    if (typeof value[key] !== 'boolean') throw new Error('Invalid interface sounds toggle ' + key);
  }
}

// The interface document as { enabled, volume (0..1), groups: { capture: bool, ... } }; anything
// missing or malformed reads as its default.
export function soundSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const groups = {};
  for (const [group, key] of Object.entries(GROUP_KEYS)) groups[group] = flag(value[key], soundDefaults[key]);
  return {
    enabled: flag(value.sounds, soundDefaults.sounds),
    volume: (VOLUMES.includes(value.soundVolume) ? value.soundVolume : soundDefaults.soundVolume) / 100,
    groups,
  };
}

// The shortest time between two plays of one sound, in ms. A held volume key repeats every ~30 ms;
// one tick per ~90 ms still follows the level without turning into a buzz.
export const MIN_GAP_MS = Object.freeze({ 'volume': 90 });
const DEFAULT_GAP_MS = 250;

// Whether `name` may play now. context: { playing: a game is in front, lastPlayed: { name: ms }, now: ms }.
// Devices stay quiet while a game plays (a gamepad waking up is not news there); everything else is
// either something the player just did, or already held back by its own feature (notifications in
// a game or with Do not disturb never pop up, so they never get here).
export function shouldPlay(name, settings, context = {}) {
  const group = SOUNDS[name];
  if (!group || !settings || !settings.enabled || settings.groups[group] !== true) return false;
  if (group === 'devices' && context.playing === true) return false;
  const last = context.lastPlayed && context.lastPlayed[name];
  const gap = MIN_GAP_MS[name] || DEFAULT_GAP_MS;
  if (Number.isFinite(last) && Number.isFinite(context.now) && context.now - last < gap) return false;
  return true;
}

// A mechanical sound belongs to a visible gesture, not a settings preview or a volume event.
export function canPlayRatchet(settings, audioState) {
  const sink = audioState && audioState.kind === 'ready' && audioState.value && audioState.value.output;
  return !!sink && sink.muted === false && Number.isFinite(sink.volume) && sink.volume > 0
    && shouldPlay('ratchet', settings);
}

export function soundPath(directory, name) {
  return String(directory || '').replace(/\/+$/, '') + '/' + name + '.oga';
}

// pw-play with the stream marked as an event sound, at the chosen level (0..1).
export function playCommand(path, volume) {
  const level = Math.max(0, Math.min(1, Number(volume) || 0));
  return ['pw-play', '--media-role', 'Notification', '--volume', level.toFixed(2), String(path)];
}

// A capture tool's answer (Desktop.toolFinished) as a sound name, or ''. Game captures are left to
// services/InstantReplay.qml, which has its own switch for them; a recording's start is heard when it begins.
const COPYING_TOOLS = ['ocr', 'translate', 'text-translate', 'qr-scan', 'ruler', 'instant-text'];
const GAME_KINDS = ['replay', 'game-record', 'game-shot'];
export function soundForTool(kind, result) {
  if (!isObject(result)) return '';
  if (result.ok === true) {
    if (result.reason === 'choose') return '';
    if (COPYING_TOOLS.includes(kind)) return 'copied';
    if (kind === 'record' && result.message === 'Recording stopped') return 'record-stop';
    return '';
  }
  if (result.reason === 'cancelled' || result.reason === 'denied') return '';
  return 'error';
}
export function isGameCapture(kind) { return GAME_KINDS.includes(kind); }

// A game capture saved by services/InstantReplay.qml as a sound name.
export function soundForGameCapture(kind) {
  return kind === 'game-shot' ? 'screenshot' : kind === 'game-record' ? 'record-stop' : kind === 'replay' ? 'clip-saved' : '';
}

// A notification that just arrived: { replaced: it updates one already known, shown: it popped up,
// urgency: 0 low, 1 normal, 2 critical, suppress: the app asked for no sound (it plays its own) }.
// Updates (a download's progress, a player's track) and notifications kept off screen stay quiet;
// a low-urgency one is quiet too, as the specification asks.
export function soundForNotification(notice) {
  if (!isObject(notice) || notice.replaced || !notice.shown || notice.suppress) return '';
  if (notice.urgency === 2) return 'notification-urgent';
  return notice.urgency === 0 ? '' : 'notification';
}

// A finished copy or save from the capture overlay (Screenshot service `lastExport`).
export function soundForExport(lastExport) {
  if (!isObject(lastExport)) return '';
  return (lastExport.saved && lastExport.path) || lastExport.copied ? 'screenshot' : '';
}

// A tool job's end (Jobs.jobFinished): text goes to the clipboard, a failure is an error.
export function soundForJob(result) {
  if (!isObject(result)) return '';
  if (result.ok === true) return result.text ? 'copied' : '';
  return result.cancelled ? '' : 'error';
}

// The output level moved by a key or the wheel (Audio state before and after), not a switch of
// device, a mute, or the first reading.
export function volumeStep(previous, next) {
  if (!previous || previous.kind !== 'ready' || !next || next.kind !== 'ready') return false;
  const before = previous.value && previous.value.output;
  const after = next.value && next.value.output;
  if (!before || !after || before.id !== after.id || after.muted) return false;
  // A pending write's target wins over the last readback, as in logic/level-feedback.mjs.
  const level = (device) => Math.round(Number(Number.isFinite(device.requestedVolume) ? device.requestedVolume : device.volume) * 100);
  return Number.isFinite(level(before)) && Number.isFinite(level(after)) && level(before) !== level(after);
}

// The devices that count as plugged in: connected Bluetooth devices and gamepads, as stable keys.
// A Bluetooth pad is both a Bluetooth device and a gamepad the helper reads: it counts once, as the
// Bluetooth device, so it is heard once.
export function deviceKeys(bluetoothDevices, gamepads) {
  const keys = [];
  const labels = new Set();
  for (const device of Array.isArray(bluetoothDevices) ? bluetoothDevices : []) {
    if (device && device.connected === true && device.id) {
      keys.push('bluetooth:' + device.id);
      labels.add(String(device.label || '').trim().toLowerCase());
    }
  }
  for (const name of Array.isArray(gamepads) ? gamepads : []) {
    if (name && !labels.has(String(name).trim().toLowerCase())) keys.push('gamepad:' + name);
  }
  return keys.sort();
}

// What changed between two device lists: 'device-connected' when one appeared (that wins, it is the
// news people wait for), 'device-disconnected' when one left, '' otherwise.
// The same device sound again this soon is the same device seen a second way (its Bluetooth link and
// its gamepad node arrive a moment apart): it is not played twice.
export const DEVICE_SOUND_GAP_MS = 4000;

export function deviceChange(before, after) {
  const previous = new Set(Array.isArray(before) ? before : []);
  const next = new Set(Array.isArray(after) ? after : []);
  for (const key of next) if (!previous.has(key)) return 'device-connected';
  for (const key of previous) if (!next.has(key)) return 'device-disconnected';
  return '';
}

// The group a settings change just turned on, for its sample ('' when none): before/after are
// interface documents.
export function groupTurnedOn(before, after) {
  const a = soundSettings(before), b = soundSettings(after);
  if (!b.enabled) return '';
  if (!a.enabled) return 'notifications';
  for (const group of Object.keys(GROUP_KEYS)) if (group !== 'ratchet' && !a.groups[group] && b.groups[group]) return group;
  return '';
}
