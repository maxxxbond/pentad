// Game capture (services/InstantReplay.qml): gpu-screen-recorder keeps the last moments of a screen
// in memory, a hotkey writes them to a clip, another records the whole session, and a third takes a
// screenshot of the game. Replay is off until the person turns it on in Settings → Games; it then
// runs only while a game is open, or always. Qt-free.
//
// Performance: the recorder captures and encodes on the graphics card (VA-API, NVENC or Vulkan),
// with constant bitrate so the memory a buffer takes is known in advance. A session recording rides
// on the replay recorder (SIGRTMIN with -ro), so one encoder serves both.
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`.

export const RECORDER = 'gpu-screen-recorder';
export const LENGTHS = Object.freeze([15, 30, 60, 120, 300, 600, 1200]);
export const WHEN = Object.freeze(['games', 'always']);
export const QUALITIES = Object.freeze(['standard', 'high', 'ultra']);
export const FRAME_RATES = Object.freeze([30, 60, 120]);
export const CODECS = Object.freeze(['h264', 'hevc', 'av1']);
// The folder under the person's Videos folder that clips, recordings and game screenshots go to.
export const FOLDER = 'Clips';
// How long saving may take before the island gives up waiting for the clip.
export const SAVE_TIMEOUT_MS = 15000;
// A recorder that dies sooner than this after starting is not restarted again by itself.
export const MIN_UPTIME_MS = 10000;
// A buffer that would need more memory than this is kept on the disk instead (-replay-storage disk).
export const RAM_LIMIT_BYTES = 1536 * 1024 * 1024;
// Bits per pixel per frame for each quality, for H.264. HEVC and AV1 reach the same picture with less.
const BITS_PER_PIXEL = Object.freeze({ standard: 0.05, high: 0.08, ultra: 0.12 });
const EFFICIENT_CODEC = 0.65;
const MIN_KBPS = 4000;
const MAX_KBPS = 100000;
const AUDIO_KBPS = 128;
// Linux real-time signal numbers as glibc counts them: SIGRTMIN is 34 (the kernel's 32 and 33 are
// taken by the C library). gpu-screen-recorder toggles a regular recording on SIGRTMIN and saves a
// fixed stretch of the buffer on SIGRTMIN+1 to +6.
export const SIGINT = 2;
export const SIGUSR1 = 10;
export const SIGRTMIN = 34;
export const SAVE_WINDOWS = Object.freeze([
  Object.freeze({ seconds: 10, signal: SIGRTMIN + 1 }),
  Object.freeze({ seconds: 30, signal: SIGRTMIN + 2 }),
  Object.freeze({ seconds: 60, signal: SIGRTMIN + 3 }),
  Object.freeze({ seconds: 300, signal: SIGRTMIN + 4 }),
  Object.freeze({ seconds: 600, signal: SIGRTMIN + 5 }),
  Object.freeze({ seconds: 1800, signal: SIGRTMIN + 6 }),
]);

export const replayDefaults = Object.freeze({
  replayBuffer: false,
  replayWhen: 'games',
  replayLength: 30,
  replayAudio: true,
  replayMic: false,
  replayQuality: 'high',
  replayFps: 60,
  replayCodec: 'h264',
});

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// The interface document's replay keys, checked; throws on a wrong value (logic/config.mjs).
export function validateReplay(value) {
  if (typeof value.replayBuffer !== 'boolean') throw new Error('Invalid instant replay toggle');
  if (!WHEN.includes(value.replayWhen)) throw new Error('Invalid instant replay condition');
  if (!LENGTHS.includes(value.replayLength)) throw new Error('Invalid instant replay length');
  if (typeof value.replayAudio !== 'boolean') throw new Error('Invalid instant replay sound toggle');
  if (typeof value.replayMic !== 'boolean') throw new Error('Invalid instant replay microphone toggle');
  if (!QUALITIES.includes(value.replayQuality)) throw new Error('Invalid instant replay quality');
  if (!FRAME_RATES.includes(value.replayFps)) throw new Error('Invalid instant replay frame rate');
  if (!CODECS.includes(value.replayCodec)) throw new Error('Invalid instant replay codec');
}

function pick(value, list, fallback) { return list.includes(value) ? value : fallback; }
function flag(value, fallback) { return typeof value === 'boolean' ? value : fallback; }

export function replaySettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  return {
    enabled: flag(value.replayBuffer, replayDefaults.replayBuffer),
    when: pick(value.replayWhen, WHEN, replayDefaults.replayWhen),
    seconds: pick(value.replayLength, LENGTHS, replayDefaults.replayLength),
    audio: flag(value.replayAudio, replayDefaults.replayAudio),
    mic: flag(value.replayMic, replayDefaults.replayMic),
    quality: pick(value.replayQuality, QUALITIES, replayDefaults.replayQuality),
    fps: pick(value.replayFps, FRAME_RATES, replayDefaults.replayFps),
    codec: pick(value.replayCodec, CODECS, replayDefaults.replayCodec),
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

// The video bitrate in kbit/s for a screen of width × height pixels: constant, so a buffer's memory
// is known before it fills. Unknown sizes count as 1920 × 1080.
export function videoKbps({ width = 0, height = 0, fps = 60, quality = 'high', codec = 'h264' } = {}) {
  const w = Number.isFinite(width) && width > 0 ? width : 1920;
  const h = Number.isFinite(height) && height > 0 ? height : 1080;
  const rate = FRAME_RATES.includes(fps) ? fps : 60;
  const bits = BITS_PER_PIXEL[quality] || BITS_PER_PIXEL.high;
  const kbps = w * h * rate * bits * (codec === 'h264' ? 1 : EFFICIENT_CODEC) / 1000;
  return Math.round(Math.max(MIN_KBPS, Math.min(MAX_KBPS, kbps)) / 500) * 500;
}

function audioTracks(settings) {
  return (settings && settings.audio ? 1 : 0) + (settings && settings.mic ? 1 : 0);
}

// How many bytes the buffer holds when full.
export function bufferBytes(settings, width, height) {
  if (!settings) return 0;
  const kbps = videoKbps({ width, height, fps: settings.fps, quality: settings.quality, codec: settings.codec })
    + AUDIO_KBPS * audioTracks(settings);
  return Math.round(kbps * 1000 / 8 * settings.seconds);
}

// Where the buffer lives: memory, or the disk when it would take more than RAM_LIMIT_BYTES.
export function bufferStorage(settings, width, height) {
  return bufferBytes(settings, width, height) > RAM_LIMIT_BYTES ? 'disk' : 'ram';
}

// "450 MB" or "1.2 GB", in decimal units like file managers.
export function formatBytes(bytes) {
  const value = Number.isFinite(bytes) && bytes > 0 ? bytes : 0;
  if (value >= 1e9) return (Math.round(value / 1e8) / 10).toFixed(1) + ' GB';
  return Math.max(1, Math.round(value / 1e6)) + ' MB';
}

// "45 s", "2 min" or "20 min".
export function formatLength(seconds) {
  const value = Math.max(0, Math.round(seconds || 0));
  if (value < 60) return value + ' s';
  if (value % 60 === 0) return (value / 60) + ' min';
  return Math.floor(value / 60) + ':' + String(value % 60).padStart(2, '0') + ' min';
}

// The folder clips go to: Clips in the Videos folder that xdg-user-dir reported, else ~/Videos/Clips.
export function clipsDirectory(videos, home) {
  const reported = String(videos || '').trim().replace(/\/+$/, '');
  const base = reported && reported.startsWith('/') && reported !== String(home || '').replace(/\/+$/, '')
    ? reported : (home ? String(home).replace(/\/+$/, '') + '/Videos' : '');
  return base ? base + '/' + FOLDER : '';
}

function screenName(output) {
  const screen = String(output || '').trim();
  return screen && !/\s/.test(screen) ? screen : '';
}

// The capture and encoding arguments the buffer and a lone recording share.
function encodeArguments(settings, width, height) {
  const kbps = videoKbps({ width, height, fps: settings.fps, quality: settings.quality, codec: settings.codec });
  const command = ['-f', String(settings.fps), '-k', settings.codec, '-bm', 'cbr', '-q', String(kbps)];
  // Each source is its own track, so the microphone can be turned down or cut in an editor.
  if (settings.audio) command.push('-a', 'default_output');
  if (settings.mic) command.push('-a', 'default_input');
  return command;
}

function validSettings(settings) {
  return !!settings && LENGTHS.includes(settings.seconds) && FRAME_RATES.includes(settings.fps)
    && QUALITIES.includes(settings.quality) && CODECS.includes(settings.codec);
}

// The recorder's arguments for the replay buffer, or null when something is missing. `output` is the
// screen to keep (a connector name such as DP-1), `directory` where saved clips and recordings go,
// `width` × `height` its size in pixels for the bitrate.
export function replayCommand({ output = '', directory = '', settings = null, width = 0, height = 0 } = {}) {
  const screen = screenName(output);
  const folder = String(directory || '');
  if (!screen || !folder.startsWith('/') || !validSettings(settings)) return null;
  return [RECORDER, '-w', screen, '-c', 'mp4', '-r', String(settings.seconds),
    '-replay-storage', bufferStorage(settings, width, height)]
    .concat(encodeArguments(settings, width, height))
    .concat(['-ro', folder, '-o', folder]);
}

// A session recording while no buffer runs: the same encoder settings, written straight to `path`.
export function recordingCommand({ output = '', path = '', settings = null, width = 0, height = 0 } = {}) {
  const screen = screenName(output);
  const file = String(path || '');
  if (!screen || !file.startsWith('/') || !/\.mp4$/.test(file) || !validSettings(settings)) return null;
  return [RECORDER, '-w', screen, '-c', 'mp4'].concat(encodeArguments(settings, width, height)).concat(['-o', file]);
}

// A screenshot of one screen, as the compositor composes it (grim converts an HDR screen to the
// sRGB picture everyone else can open).
export function screenshotCommand({ output = '', path = '' } = {}) {
  const screen = screenName(output);
  const file = String(path || '');
  if (!screen || !file.startsWith('/') || !/\.png$/.test(file)) return null;
  return ['grim', '-t', 'png', '-o', screen, file];
}

// "Recording_2026-12-04_01-02-03.mp4" for a moment, local time.
export function stampedName(prefix, date, extension) {
  const when = date instanceof Date && !isNaN(date.getTime()) ? date : new Date(0);
  const two = number => String(number).padStart(2, '0');
  return prefix + '_' + when.getFullYear() + '-' + two(when.getMonth() + 1) + '-' + two(when.getDate())
    + '_' + two(when.getHours()) + '-' + two(when.getMinutes()) + '-' + two(when.getSeconds()) + '.' + extension;
}

const VIDEO = /\.(mp4|mkv|webm|flv|mov)$/i;
const IMAGE = /\.(png|jpe?g|webp)$/i;

// The recorder prints the path of each file it saves on its own line. Anything else it prints is
// not a file; only a video inside the clips folder counts.
export function savedClip(line, directory) {
  const path = String(line || '').trim();
  const folder = String(directory || '').replace(/\/+$/, '');
  if (!folder || !path.startsWith(folder + '/') || path.indexOf('/../') >= 0) return '';
  return VIDEO.test(path) ? path : '';
}

// What a file in the clips folder is: 'clip' (gpu-screen-recorder names replays Replay_…),
// 'recording' (Video_… or Recording_…), 'screenshot', or '' for anything else.
export function captureKind(path) {
  const name = String(path || '').split('/').pop();
  if (IMAGE.test(name)) return 'screenshot';
  if (!VIDEO.test(name)) return '';
  return /^(Video|Recording)_/.test(name) ? 'recording' : 'clip';
}

// How many seconds a clip saved now holds: the whole buffer, or less when it began filling recently.
export function clipSeconds(seconds, startedAt, now) {
  if (!Number.isFinite(startedAt) || !Number.isFinite(now) || startedAt <= 0) return seconds;
  return Math.max(1, Math.min(seconds, Math.floor((now - startedAt) / 1000)));
}

// The quick saves a buffer of `seconds` offers besides the whole buffer: up to three of the fixed
// stretches the recorder knows, shorter than the buffer, longest last.
export function quickSaves(seconds) {
  const shorter = SAVE_WINDOWS.filter(window => window.seconds < seconds);
  return shorter.slice(Math.max(0, shorter.length - 3));
}

export function saveSignal(seconds) {
  const window = SAVE_WINDOWS.find(item => item.seconds === seconds);
  return window ? window.signal : SIGUSR1;
}

// `find -printf '%T@\t%s\t%p\n'` over the clips folder → the newest captures first, at most `limit`:
// { path, kind, modified (ms), bytes }.
export function parseCaptures(text, directory, limit) {
  const folder = String(directory || '').replace(/\/+$/, '');
  const out = [];
  if (!folder) return out;
  for (const line of String(text || '').split('\n')) {
    const parts = line.split('\t');
    if (parts.length < 3) continue;
    const path = parts.slice(2).join('\t');
    const kind = captureKind(path);
    if (!kind || !path.startsWith(folder + '/') || path.slice(folder.length + 1).indexOf('/') >= 0) continue;
    if (path.split('/').pop().startsWith('.')) continue;
    const modified = Math.round(parseFloat(parts[0]) * 1000);
    const bytes = parseInt(parts[1], 10);
    if (!Number.isFinite(modified)) continue;
    out.push({ path, kind, modified, bytes: Number.isFinite(bytes) ? bytes : 0 });
  }
  out.sort((a, b) => b.modified - a.modified);
  return out.slice(0, Math.max(0, limit || 0));
}

// A small picture of a capture for the overlay, kept in the cache under a name that changes with
// the file. Images are shown as they are.
export function thumbnailPath(cacheDirectory, capture) {
  if (!capture || !cacheDirectory) return '';
  if (capture.kind === 'screenshot') return capture.path;
  let hash = 5381;
  const key = capture.path + ':' + capture.modified;
  for (let index = 0; index < key.length; index++) hash = ((hash * 33) ^ key.charCodeAt(index)) >>> 0;
  return String(cacheDirectory).replace(/\/+$/, '') + '/' + hash.toString(16) + '.jpg';
}

export function thumbnailCommand(source, target) {
  return ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-n', '-ss', '0.5', '-i', String(source),
    '-frames:v', '1', '-vf', 'scale=320:-2', '-q:v', '5', String(target)];
}

// ---- the clip editor ----

export const EXPORTS = Object.freeze(['trim', 'gif', 'vertical']);
const ACTIONS = Object.freeze({ trim: 'media.trim', gif: 'media.gif', vertical: 'media.vertical' });
const LABELS = Object.freeze({ trim: 'Trim', gif: 'To GIF', vertical: 'Vertical video' });
// A GIF of a whole long clip is tens of megabytes; past this the editor suggests trimming first.
export const GIF_MAX_SECONDS = 30;

// "75.5" as the file tools read times.
export function timeOption(seconds) {
  return (Math.round(Math.max(0, seconds) * 10) / 10).toFixed(1);
}

// The range [start, end] in seconds, kept inside [0, duration] and at least `minimum` long.
export function clampRange(start, end, duration, minimum) {
  const length = Number.isFinite(duration) && duration > 0 ? duration : 0;
  const gap = Math.min(length, Math.max(0, minimum || 0));
  let from = Math.max(0, Math.min(Number.isFinite(start) ? start : 0, length));
  let to = Math.max(0, Math.min(Number.isFinite(end) ? end : length, length));
  if (to - from < gap) {
    if (from + gap <= length) to = from + gap;
    else { to = length; from = Math.max(0, length - gap); }
  }
  return { start: from, end: to };
}

// The job the editor hands to the file tools (services/Jobs.qml start()), or null.
export function exportJob(kind, capture, range, duration) {
  if (!EXPORTS.includes(kind) || !capture || !capture.path || capture.kind === 'screenshot') return null;
  const name = String(capture.path).split('/').pop();
  const options = {};
  const whole = !range || !(duration > 0) || (range.start <= 0.05 && range.end >= duration - 0.05);
  if (!whole) {
    options.start = timeOption(range.start);
    options.end = timeOption(range.end);
  }
  if (kind === 'gif') { options.width = '480'; options.fps = '15'; }
  // A clip is cut to the frame the person chose, not to the nearest keyframe two seconds away.
  if (kind === 'trim') options.precise = 'yes';
  return {
    toolId: 'pentad.media', actionId: ACTIONS[kind], label: LABELS[kind], options: options, source: 'clip',
    inputs: [{ uri: 'file://' + encodeURI(String(capture.path)).replace(/#/g, '%23').replace(/\?/g, '%3F'), name: name,
      mimeType: 'video/mp4', sizeBytes: capture.bytes || 0, kind: 'file' }],
    timeoutMs: 30 * 60 * 1000,
  };
}

// "1:05" or "1:05.3" for a position in a clip.
export function formatClock(seconds, tenths) {
  const value = Math.max(0, Number.isFinite(seconds) ? seconds : 0);
  const whole = Math.floor(value);
  const text = Math.floor(whole / 60) + ':' + String(whole % 60).padStart(2, '0');
  return tenths ? text + '.' + Math.floor((value - whole) * 10) : text;
}

// The overlay's first line: what the buffer does now. `tone` is 'active', 'recording', 'off' or 'error'.
export function overlayStatus({ settings = null, enabled = false, gameOpen = false, available = true, active = false,
  failed = false, recording = false, recordingSeconds = 0, bytes = 0, storage = 'ram' } = {}, text) {
  const say = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g,
    (match, key) => args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
  if (recording) return { tone: 'recording', title: say('Recording the game'), detail: formatClock(recordingSeconds) };
  const state = saveState({ settings: enabled ? settings : null, gameOpen, available, running: active, failed });
  const length = settings ? formatLength(settings.seconds) : '';
  switch (state) {
    case 'save': return { tone: 'active', title: say('Instant replay is on'),
      detail: storage === 'disk' ? say('Last {length} · {size} on the disk', { length, size: formatBytes(bytes) })
        : say('Last {length} · {size} in memory', { length, size: formatBytes(bytes) }) };
    case 'waiting': return { tone: 'off', title: say('Instant replay waits for a game'), detail: say('It starts when a game opens') };
    case 'starting': return { tone: 'off', title: say('Instant replay is starting'), detail: '' };
    case 'missing': return { tone: 'error', title: say('Needs gpu-screen-recorder'), detail: say('Install it to keep the last moments') };
    case 'failed': return { tone: 'error', title: say('Instant replay stopped'), detail: say('See the notification') };
    default: return { tone: 'off', title: say('Instant replay is off'), detail: say('Recording and screenshots still work') };
  }
}
