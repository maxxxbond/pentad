// Instant replay (services/InstantReplay.qml): gpu-screen-recorder keeps the last moments of a screen
// in memory, and a hotkey writes them to a clip. Off until the person turns it on in Settings → Games;
// it then runs only while a game is open, or always. Qt-free.
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`.

export const RECORDER = 'gpu-screen-recorder';
export const LENGTHS = Object.freeze([15, 30, 60, 120]);
export const WHEN = Object.freeze(['games', 'always']);
export const FPS = 60;
// The folder under the person's Videos folder that clips go to.
export const FOLDER = 'Clips';
// How long saving may take before the island gives up waiting for the clip.
export const SAVE_TIMEOUT_MS = 15000;
// A recorder that dies sooner than this after starting is not restarted again by itself.
export const MIN_UPTIME_MS = 10000;

export const replayDefaults = Object.freeze({
  replayBuffer: false,
  replayWhen: 'games',
  replayLength: 30,
  replayAudio: true,
});

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// The interface document's replay keys, checked; throws on a wrong value (logic/config.mjs).
export function validateReplay(value) {
  if (typeof value.replayBuffer !== 'boolean') throw new Error('Invalid instant replay toggle');
  if (!WHEN.includes(value.replayWhen)) throw new Error('Invalid instant replay condition');
  if (!LENGTHS.includes(value.replayLength)) throw new Error('Invalid instant replay length');
  if (typeof value.replayAudio !== 'boolean') throw new Error('Invalid instant replay sound toggle');
}

export function replaySettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  return {
    enabled: typeof value.replayBuffer === 'boolean' ? value.replayBuffer : replayDefaults.replayBuffer,
    when: WHEN.includes(value.replayWhen) ? value.replayWhen : replayDefaults.replayWhen,
    seconds: LENGTHS.includes(value.replayLength) ? value.replayLength : replayDefaults.replayLength,
    audio: typeof value.replayAudio === 'boolean' ? value.replayAudio : replayDefaults.replayAudio,
  };
}

// Whether the buffer should be filling now. `gameOpen`: a game is on screen or waiting in the background.
export function shouldRecord(settings, gameOpen) {
  if (!settings || !settings.enabled) return false;
  return settings.when === 'always' || gameOpen === true;
}

// What the hotkey can do now: 'save', or why it cannot ('off', 'waiting', 'missing', 'starting', 'failed').
export function saveState({ settings = null, gameOpen = false, available = true, running = false, failed = false } = {}) {
  if (!settings || !settings.enabled) return 'off';
  if (!shouldRecord(settings, gameOpen)) return 'waiting';
  if (!available) return 'missing';
  if (running) return 'save';
  return failed ? 'failed' : 'starting';
}

// The folder clips go to: Clips in the Videos folder that xdg-user-dir reported, else ~/Videos/Clips.
export function clipsDirectory(videos, home) {
  const reported = String(videos || '').trim().replace(/\/+$/, '');
  const base = reported && reported.startsWith('/') && reported !== String(home || '').replace(/\/+$/, '')
    ? reported : (home ? String(home).replace(/\/+$/, '') + '/Videos' : '');
  return base ? base + '/' + FOLDER : '';
}

// The recorder's arguments, or null when something is missing. `output` is the screen to keep
// (a connector name such as DP-1), `directory` where saved clips go.
export function replayCommand({ output = '', directory = '', seconds = 30, audio = true } = {}) {
  const screen = String(output || '').trim();
  const folder = String(directory || '');
  if (!screen || /\s/.test(screen) || !folder.startsWith('/') || !LENGTHS.includes(seconds)) return null;
  const command = [RECORDER, '-w', screen, '-c', 'mp4', '-f', String(FPS), '-r', String(seconds)];
  if (audio) command.push('-a', 'default_output');
  command.push('-o', folder);
  return command;
}

// The recorder prints the path of each clip it saves on its own line. Anything else it prints is
// not a clip; only a video inside the clips folder counts.
export function savedClip(line, directory) {
  const path = String(line || '').trim();
  const folder = String(directory || '').replace(/\/+$/, '');
  if (!folder || !path.startsWith(folder + '/') || path.indexOf('/../') >= 0) return '';
  return /\.(mp4|mkv|webm|flv|mov)$/i.test(path) ? path : '';
}

// How many seconds a clip saved now holds: the whole buffer, or less when it began filling recently.
export function clipSeconds(seconds, startedAt, now) {
  if (!Number.isFinite(startedAt) || !Number.isFinite(now) || startedAt <= 0) return seconds;
  return Math.max(1, Math.min(seconds, Math.floor((now - startedAt) / 1000)));
}
