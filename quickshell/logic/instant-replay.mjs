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

import { familyOf } from './game-care.mjs';

export const RECORDER = 'gpu-screen-recorder';
// 1 h and 2 h keep the whole session on the disk, to scrub through and cut later.
export const LENGTHS = Object.freeze([15, 30, 60, 120, 300, 600, 1200, 3600, 7200]);
// A buffer this long or longer always lives on the disk.
export const SESSION_SECONDS = 3600;
export const WHEN = Object.freeze(['games', 'always']);
export const QUALITIES = Object.freeze(['standard', 'high', 'ultra']);
export const FRAME_RATES = Object.freeze([30, 60, 120]);
export const CODECS = Object.freeze(['h264', 'hevc', 'av1']);
// Which sound goes into clips: everything you hear, or the game alone (no chat, music or browser).
export const AUDIO_SOURCES = Object.freeze(['everything', 'game']);
// The look of the marks on vertical exports before they could be moved: a maker's stamp, a line of film
// edge code, or none. Still read once, to start interface.videoMarks (logic/video-marks.mjs fromBrand).
export const BRANDS = Object.freeze(['hallmark', 'edge', 'off']);
// The clips folder's size limit in GB; 0 keeps everything.
export const FOLDER_LIMITS = Object.freeze([0, 10, 25, 50, 100, 200]);
// Discord's upload limit without Nitro, in MB.
export const SHARE_LIMIT_MB = 10;
// The folder under the person's Videos folder that clips, recordings and game screenshots go to.
export const FOLDER = 'Clips';
// How long saving may take before the island gives up waiting for the clip.
export const SAVE_TIMEOUT_MS = 15000;
// A long clip takes longer to write out of a buffer on the disk: 20 ms more per second of clip, so
// two hours may take close to three minutes.
export function saveTimeoutMs(seconds) {
  return SAVE_TIMEOUT_MS + Math.max(0, Math.round(Number(seconds) || 0)) * 20;
}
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
  replayAudioSource: 'everything',
  replayPerGame: true,
  replayFolderLimit: 0,
  replayCopy: false,
  replaySound: true,
  replayIndicator: true,
  replayBrand: 'hallmark',
  replayShoutMarks: false,
  replayMomentFrames: true,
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
  if (!AUDIO_SOURCES.includes(value.replayAudioSource)) throw new Error('Invalid instant replay sound source');
  if (!FOLDER_LIMITS.includes(value.replayFolderLimit)) throw new Error('Invalid clips folder limit');
  if (!BRANDS.includes(value.replayBrand)) throw new Error('Invalid mark on vertical clips');
  for (const key of ['replayPerGame', 'replayCopy', 'replaySound', 'replayIndicator', 'replayShoutMarks', 'replayMomentFrames']) {
    if (typeof value[key] !== 'boolean') throw new Error('Invalid instant replay toggle ' + key);
  }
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
    audioSource: pick(value.replayAudioSource, AUDIO_SOURCES, replayDefaults.replayAudioSource),
    perGame: flag(value.replayPerGame, replayDefaults.replayPerGame),
    folderLimit: pick(value.replayFolderLimit, FOLDER_LIMITS, replayDefaults.replayFolderLimit),
    copy: flag(value.replayCopy, replayDefaults.replayCopy),
    sound: flag(value.replaySound, replayDefaults.replaySound),
    indicator: flag(value.replayIndicator, replayDefaults.replayIndicator),
    brand: pick(value.replayBrand, BRANDS, replayDefaults.replayBrand),
    shoutMarks: flag(value.replayShoutMarks, replayDefaults.replayShoutMarks),
    momentFrames: flag(value.replayMomentFrames, replayDefaults.replayMomentFrames),
  };
}

// Whether the buffer should be filling now. `gameOpen`: a game is on screen or waiting in the background.
// The settings while a game is open, with its own length (seconds, 0 or less for the setting) and
// quality ('' for the setting) from its profile (logic/game-graphics.mjs shellProfile()).
export function gameSettings(settings, length, quality) {
  if (!settings) return settings;
  const own = {};
  if (LENGTHS.includes(length)) own.seconds = length;
  if (QUALITIES.includes(quality)) own.quality = quality;
  return Object.keys(own).length ? Object.assign({}, settings, own) : settings;
}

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
  if (settings && settings.seconds >= SESSION_SECONDS) return 'disk';
  return bufferBytes(settings, width, height) > RAM_LIMIT_BYTES ? 'disk' : 'ram';
}

// "450 MB" or "1.2 GB", in decimal units like file managers.
export function formatBytes(bytes) {
  const value = Number.isFinite(bytes) && bytes > 0 ? bytes : 0;
  if (value >= 1e9) return (Math.round(value / 1e8) / 10).toFixed(1) + ' GB';
  return Math.max(1, Math.round(value / 1e6)) + ' MB';
}

// "45 s", "2 min" or "20 min".
export function formatLength(seconds, text) {
  const say = typeof text === 'function' ? text : (source, args) => source.replace('{count}', args.count);
  const value = Math.max(0, Math.round(seconds || 0));
  if (value < 60) return say('{count} s', { count: value });
  if (value >= 3600 && value % 3600 === 0) return say('{count} h', { count: value / 3600 });
  if (value % 60 === 0) return say('{count} min', { count: value / 60 });
  return say('{count} min', { count: Math.floor(value / 60) + ':' + String(value % 60).padStart(2, '0') });
}

// The folder clips go to: Clips in the Videos folder that xdg-user-dir reported, else ~/Videos/Clips.
export function clipsDirectory(videos, home) {
  const reported = String(videos || '').trim().replace(/\/+$/, '');
  const base = reported && reported.startsWith('/') && reported !== String(home || '').replace(/\/+$/, '')
    ? reported : (home ? String(home).replace(/\/+$/, '') + '/Videos' : '');
  return base ? base + '/' + FOLDER : '';
}

// The folders to try for clips, best first. The Videos folder may be a link to a drive that is not
// connected; Clips in the home folder keeps the replay going until it is back.
export function clipsDirectories(videos, home) {
  const own = String(home || '').trim().replace(/\/+$/, '');
  return [clipsDirectory(videos, home), own ? own + '/' + FOLDER : '']
    .filter((folder, index, all) => folder && all.indexOf(folder) === index);
}

// Whether a problem is worth a notification: always when the person just pressed a key for it, else
// once until it is solved. `told`: the message shown last.
export function tellsFailure(message, told, asked) {
  return asked === true || String(message || '') !== String(told || '');
}

function screenName(output) {
  const screen = String(output || '').trim();
  return screen && !/\s/.test(screen) ? screen : '';
}

// The sound source for the recorder's first track. `apps`: undefined for everything you hear, a list
// of application names for those alone ('app:a|app:b' merges them into one track), [] for none.
export function soundSource(apps) {
  if (!Array.isArray(apps)) return 'default_output';
  const names = apps.map(name => String(name || '').trim()).filter(name => name && !/[|:]/.test(name));
  return names.length ? names.map(name => 'app:' + name).join('|') : '';
}

// What `gpu-screen-recorder --info` says about this computer: { vendor ('amd', 'nvidia', 'intel'
// or ''), codecs (the video codecs it can encode, or null when the output said nothing about them),
// appAudio (whether it can record one application's sound) }.
export function parseRecorderInfo(text) {
  const info = { vendor: '', codecs: null, appAudio: true };
  let section = '';
  for (const raw of String(text || '').split('\n')) {
    const line = raw.trim();
    if (!line) continue;
    if (line.startsWith('section=')) {
      section = line.slice(8);
      if (section === 'video_codecs' && !info.codecs) info.codecs = [];
      continue;
    }
    const parts = line.split('|');
    if (section === 'gpu_info' && parts[0] === 'vendor') info.vendor = String(parts[1] || '').toLowerCase();
    else if (section === 'system_info' && parts[0] === 'supports_app_audio') info.appAudio = parts[1] !== 'no';
    else if (section === 'video_codecs' && parts.length === 1 && /^[a-z0-9_]+$/.test(line)) info.codecs.push(line);
  }
  return info;
}

// The codec to record with: the chosen one when the card can encode it (or nobody said), else H.264,
// else the first of CODECS it can. An NVIDIA card before RTX 40 has no AV1 encoder, for one.
export function usableCodec(chosen, codecs) {
  if (!Array.isArray(codecs) || codecs.includes(chosen)) return chosen;
  if (codecs.includes('h264')) return 'h264';
  return CODECS.find(codec => codecs.includes(codec)) || chosen;
}

// The capture and encoding arguments the buffer and a lone recording share.
function encodeArguments(settings, width, height, apps) {
  const kbps = videoKbps({ width, height, fps: settings.fps, quality: settings.quality, codec: settings.codec });
  const command = ['-f', String(settings.fps), '-k', settings.codec, '-bm', 'cbr', '-q', String(kbps)];
  // Each source is its own track, so the microphone can be turned down or cut in an editor.
  const source = settings.audio ? soundSource(apps) : '';
  if (source) command.push('-a', source);
  if (settings.mic) command.push('-a', 'default_input');
  return command;
}

// Audio ordinals belong to this launch, not to today's preferences or a clip's filename. GSR
// creates one stream per -a, in argument order; app:a|app:b is a single application mix.
// An unrecognised capture argument must not acquire a guessed role.
export function captureAudioRoles(argv) {
  if (!Array.isArray(argv) || argv[0] !== RECORDER || argv.length % 2 !== 1) return [];
  const roles = [];
  for (let i = 1; i < argv.length; i += 2) {
    if (argv[i] !== '-a') continue;
    const source = argv[i + 1];
    if (source === 'default_input') roles.push('mic');
    else if (source === 'default_output') roles.push('system');
    else if (typeof source === 'string' && source.split('|').every(part => /^app:[^|:]+$/.test(part))) roles.push('game');
    else return [];
  }
  return roles;
}

function validSettings(settings) {
  return !!settings && LENGTHS.includes(settings.seconds) && FRAME_RATES.includes(settings.fps)
    && QUALITIES.includes(settings.quality) && CODECS.includes(settings.codec);
}

// The recorder's arguments for the replay buffer, or null when something is missing. `output` is the
// screen to keep (a connector name such as DP-1), `directory` where saved clips and recordings go,
// `width` × `height` its size in pixels for the bitrate.
export function replayCommand({ output = '', directory = '', settings = null, width = 0, height = 0, apps = undefined } = {}) {
  const screen = screenName(output);
  const folder = String(directory || '');
  if (!screen || !folder.startsWith('/') || !validSettings(settings)) return null;
  return [RECORDER, '-w', screen, '-c', 'mp4', '-r', String(settings.seconds),
    '-replay-storage', bufferStorage(settings, width, height)]
    .concat(encodeArguments(settings, width, height, apps))
    .concat(['-ro', folder, '-o', folder]);
}

// A session recording while no buffer runs: the same encoder settings, written straight to `path`.
export function recordingCommand({ output = '', path = '', settings = null, width = 0, height = 0, apps = undefined } = {}) {
  const screen = screenName(output);
  const file = String(path || '');
  if (!screen || !file.startsWith('/') || !/\.mp4$/.test(file) || !validSettings(settings)) return null;
  return [RECORDER, '-w', screen, '-c', 'mp4'].concat(encodeArguments(settings, width, height, apps)).concat(['-o', file]);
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
// 'recording' (Video_… or Recording_…), 'screenshot', 'gif' (made from a clip in the hub), or ''
// for anything else.
export function captureKind(path) {
  const name = String(path || '').split('/').pop();
  if (IMAGE.test(name)) return 'screenshot';
  if (/\.gif$/i.test(name)) return 'gif';
  if (!VIDEO.test(name)) return '';
  return /^(Video|Recording)_/.test(name) ? 'recording' : 'clip';
}

// How many seconds a clip saved now holds: the whole buffer, or less when it began filling recently.
export function clipSeconds(seconds, startedAt, now) {
  if (!Number.isFinite(startedAt) || !Number.isFinite(now) || startedAt <= 0) return seconds;
  return Math.max(1, Math.min(seconds, Math.floor((now - startedAt) / 1000)));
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
    if (!kind || !path.startsWith(folder + '/')) continue;
    // The clips folder itself and one folder per game inside it.
    const inside = path.slice(folder.length + 1).split('/');
    if (inside.length > 2 || inside.some(part => !part || part.startsWith('.'))) continue;
    const modified = Math.round(parseFloat(parts[0]) * 1000);
    const bytes = parseInt(parts[1], 10);
    if (!Number.isFinite(modified)) continue;
    out.push({ path, kind, modified, bytes: Number.isFinite(bytes) ? bytes : 0, game: inside.length === 2 ? inside[0] : '' });
  }
  out.sort((a, b) => b.modified - a.modified);
  return limit === Infinity ? out : out.slice(0, Math.max(0, limit || 0));
}

// The command that lists the clips folder for parseCaptures.
export function listCommand(directory) {
  return ['find', String(directory), '-mindepth', '1', '-maxdepth', '2', '-type', 'f', '-printf', '%T@\t%s\t%p\n'];
}

// Shows a capture in the file manager with the file selected (the FileManager1 D-Bus call that
// Files, Dolphin, Nemo, Thunar and others answer), or opens its folder when none answers. The paths
// are arguments of the inner shell, never part of its script.
export function revealCommand(path) {
  const file = String(path || '');
  if (!file.startsWith('/')) return [];
  const folder = file.replace(/\/[^/]*$/, '') || '/';
  const uri = 'file://' + file.split('/').map(encodeURIComponent).join('/');
  return ['sh', '-c', 'dbus-send --session --print-reply --dest=org.freedesktop.FileManager1 --type=method_call '
    + '/org/freedesktop/FileManager1 org.freedesktop.FileManager1.ShowItems "array:string:$1" string: >/dev/null 2>&1 '
    + '|| exec xdg-open "$2"', 'pentad-reveal', uri, folder];
}

// ---- after a save ----

// A game's folder name inside the clips folder: its title without slashes, control characters or a
// leading dot, at most 80 characters. '' when nothing usable is left.
export function gameFolderName(title) {
  const name = String(title || '').replace(/[\u0000-\u001f\u007f/\\]+/g, ' ').replace(/\s+/g, ' ').trim()
    .replace(/^\.+/, '').trim().slice(0, 80).trim();
  return name === '..' ? '' : name;
}

// Where a capture goes when it is sorted by game: { folder, path }, or null when it stays put.
export function sortedPlace(path, directory, title) {
  const name = gameFolderName(title);
  const folder = String(directory || '').replace(/\/+$/, '');
  const file = String(path || '');
  if (!name || !folder || !file.startsWith(folder + '/') || file.slice(folder.length + 1).indexOf('/') >= 0) return null;
  const target = folder + '/' + name;
  return { folder: target, path: target + '/' + file.split('/').pop() };
}

// mv -n can succeed without moving on a name collision. Only publish the new path if the
// source actually moved; an older namesake must never acquire this capture's audio roles.
export function moveCommand(path, folder) {
  return ['sh', '-c', 'mkdir -p -- "$1" && mv -n -- "$2" "$1"/ && [ ! -e "$2" ]', 'pentad-clips', String(folder), String(path)];
}

// Cuts a saved clip down to the stretch chosen on the game hub's strip (tools/pentad_clip_cut.py):
// `back` and `length` in seconds, `back` counted from the clip's end, `end` the stretch's end in ms.
export function cutCommand(helper, path, { back = 0, length = 0, end = 0 } = {}) {
  if (!helper || !path || !(length > 0) || !(back >= length) || !(end > 0)) return null;
  return ['python3', String(helper), String(path), '--back', back.toFixed(3), '--length', length.toFixed(3), '--end', String(Math.round(end))];
}
// The helper's answer: the cut clip's path inside the clips folder, or '' when the clip stayed whole.
export function cutPath(text, directory) {
  try {
    const answer = JSON.parse(String(text || ''));
    return answer && answer.ok === true ? savedClip(answer.path, directory) : '';
  } catch (error) {
    return '';
  }
}

// A capture exactly as Pentad or the recorder named it; an edit (…-trimmed.mp4) or a renamed file is not.
const OWN_NAME = /^(Replay|Video|Recording|Screenshot)_[0-9_-]+\.(mp4|mkv|webm|flv|mov|png)$/;

// The files to delete so the clips folder fits in `limitGb`: Pentad's own captures (Replay_,
// Video_, Recording_, Screenshot_ with a time stamp), oldest first. The newest capture always stays. `captures` from
// parseCaptures with every file.
export function pruneList(captures, limitGb) {
  if (!(limitGb > 0) || !Array.isArray(captures)) return [];
  const limit = limitGb * 1e9;
  let total = captures.reduce((sum, item) => sum + (item.bytes || 0), 0);
  const ours = captures.filter(item => OWN_NAME.test(String(item.path).split('/').pop()))
    .slice().sort((a, b) => a.modified - b.modified);
  const newest = captures.reduce((best, item) => !best || item.modified > best.modified ? item : best, null);
  const out = [];
  for (const item of ours) {
    if (total <= limit) break;
    if (item === newest) continue;
    out.push(item.path);
    total -= item.bytes || 0;
  }
  return out;
}

// A file as the clipboard offers it to chat apps and file managers: one file URI.
export function fileUri(path) {
  return 'file://' + encodeURI(String(path)).replace(/#/g, '%23').replace(/\?/g, '%3F');
}
export function copyCommand(path) {
  if (captureKind(path) === 'screenshot') {
    // A picture goes on the clipboard as the picture, so a chat pastes the image itself.
    const type = /\.jpe?g$/i.test(String(path)) ? 'image/jpeg' : /\.webp$/i.test(String(path)) ? 'image/webp' : 'image/png';
    return ['sh', '-c', 'exec wl-copy --type "$1" < "$2"', 'sh', type, String(path)];
  }
  return ['wl-copy', '--type', 'text/uri-list', fileUri(path) + '\r\n'];
}

// The application names of a game's sound streams, for 'app:' sources, from game-care's
// audioReadCommand output (pactl -f json list sink-inputs, then `ps -eo pid=,ppid=` after "--").
// `pids` are the games' processes; their children count too (Proton runs the game under wine).
export function gameAudioApps(text, pids) {
  const parts = String(text || '').split(/\n--\n/);
  let inputs;
  try {
    inputs = JSON.parse(String(parts[0] || '').trim());
  } catch (error) {
    return [];
  }
  if (!Array.isArray(inputs)) return [];
  const family = new Set();
  for (const pid of Array.isArray(pids) ? pids : []) {
    for (const member of familyOf(pid, parts[1])) family.add(member);
  }
  const names = [];
  for (const input of inputs) {
    const properties = isObject(input) && isObject(input.properties) ? input.properties : null;
    if (!properties || !family.has(String(properties['application.process.id'] || ''))) continue;
    for (const key of ['application.name', 'application.process.binary']) {
      const name = String(properties[key] || '').trim();
      if (name && !/[|:]/.test(name) && names.indexOf(name) < 0) names.push(name);
    }
  }
  return names;
}

// A clip's picture is shown up to a third of a 4K screen wide (the hub's clip cards, the editor before
// playing), so it is made that wide once and scaled down where it is smaller, never up.
export const THUMBNAIL_WIDTH = 1280;

// A small picture of a capture for the overlay, kept in the cache under a name that changes with
// the file. Images are shown as they are.
export function thumbnailPath(cacheDirectory, capture) {
  if (!capture || !cacheDirectory) return '';
  if (isPicture(capture.kind)) return capture.path;
  let hash = 5381;
  // The size goes into the name, so pictures made at an older, smaller size are made again.
  const key = capture.path + ':' + capture.modified + ':' + THUMBNAIL_WIDTH;
  for (let index = 0; index < key.length; index++) hash = ((hash * 33) ^ key.charCodeAt(index)) >>> 0;
  return String(cacheDirectory).replace(/\/+$/, '') + '/' + hash.toString(16) + '.jpg';
}

export function thumbnailCommand(source, target) {
  return ['ffmpeg', '-nostdin', '-hide_banner', '-loglevel', 'error', '-n', '-ss', '0.5', '-i', String(source),
    '-frames:v', '1', '-vf', 'scale=' + THUMBNAIL_WIDTH + ':-2:flags=lanczos', '-q:v', '2', String(target)];
}

// ffmpeg refuses to overwrite (-n) a thumbnail that is already in the cache. Older releases leave
// with 1 then, newer ones with the EEXIST error as the exit code, so the message decides as well.
export function thumbnailMade(code, errors) {
  if (code === 0 || code === 1) return true;
  return /already exists/i.test(String(errors || ''));
}

// ---- the clip editor ----

export const EXPORTS = Object.freeze(['trim', 'gif', 'vertical', 'verticalWhole', 'share']);
const ACTIONS = Object.freeze({ trim: 'media.trim', gif: 'media.gif', vertical: 'media.vertical', verticalWhole: 'media.vertical', share: 'media.fit' });
const LABELS = Object.freeze({ trim: 'Trim', gif: 'To GIF', vertical: 'Vertical video', verticalWhole: 'Vertical, whole picture', share: 'Fit in 10 MB' });
// A GIF of a whole long clip is tens of megabytes; past this the editor suggests trimming first.
export const GIF_MAX_SECONDS = 30;
// The longest title a vertical video takes (two lines under the picture).
export const TITLE_MAX = 90;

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

// A capture shown as a picture (the picture viewer), not played in the clip editor.
export function isPicture(kind) {
  return kind === 'screenshot' || kind === 'gif';
}

// Which export of the clip editor made the file at `path`, by the name the file tools give it
// (tools/pentad_tool_media.py): 'vertical', 'share', 'trim', 'gif', or '' for an original capture.
export function madeAs(path) {
  const name = String(path || '').split('/').pop();
  if (/\.gif$/i.test(name)) return 'gif';
  const stem = name.replace(/\.[^.]+$/, '').replace(/ \(\d+\)$/, '');
  if (/-vertical$/.test(stem)) return 'vertical';
  if (/-\d+mb$/.test(stem)) return 'share';
  if (/-trimmed$/.test(stem)) return 'trim';
  return '';
}

// The clip a file was made from in the hub, as a key shared by all its versions: its folder and the
// name without the marks the exports add (…-trimmed, …-vertical, …-10mb, a GIF's own extension, a
// " (2)" for a second copy), so a trimmed vertical cut of a clip still belongs to that clip.
export function versionKey(path) {
  const text = String(path || '');
  const slash = text.lastIndexOf('/');
  const folder = slash >= 0 ? text.slice(0, slash) : '';
  let stem = text.slice(slash + 1).replace(/\.[^.]+$/, '');
  for (let previous = ''; previous !== stem;) {
    previous = stem;
    stem = stem.replace(/ \(\d+\)$/, '').replace(/-(vertical|trimmed|\d+mb)$/, '');
  }
  return folder + '/' + stem;
}

// The versions of one clip among `captures`: the original first, then the newest.
export function versionsOf(captures, path) {
  return versionsForKey(captures, versionKey(path));
}

export function versionsForKey(captures, key) {
  return (Array.isArray(captures) ? captures : [])
    .filter(item => item && item.path && !Rules_isScreenshot(item) && versionKey(item.path) === key)
    .sort((a, b) => (madeAs(a.path) === '' ? 0 : 1) - (madeAs(b.path) === '' ? 0 : 1) || b.modified - a.modified);
}

// The captures with the versions of a clip folded into one entry: `lead` is the original (or the
// newest version when the original is gone), `versions` all of them; screenshots stand alone. The
// entries keep the newest-first order of their newest member, so a fresh export brings its clip up.
export function groupVersions(captures) {
  const groups = new Map();
  const out = [];
  for (const item of Array.isArray(captures) ? captures : []) {
    if (!item || !item.path) continue;
    if (Rules_isScreenshot(item)) {
      out.push({ lead: item, versions: [item] });
      continue;
    }
    const key = versionKey(item.path);
    let group = groups.get(key);
    if (!group) {
      group = { lead: item, versions: [] };
      groups.set(key, group);
      out.push(group);
    }
    group.versions.push(item);
  }
  for (const group of groups.values()) {
    group.versions.sort((a, b) => (madeAs(a.path) === '' ? 0 : 1) - (madeAs(b.path) === '' ? 0 : 1) || b.modified - a.modified);
    group.lead = group.versions[0];
  }
  return out;
}
function Rules_isScreenshot(item) {
  return item.kind === 'screenshot';
}

// Extra visible clues for entries with the same label. The first clue that distinguishes an
// entry wins; a stable ordinal within this group is the last fallback, never its filename.
export function replayLabelNotes(items, labelOf, cluesOf, ordinalLabel) {
  const groups = new Map();
  const notes = Object.create(null);
  for (const item of items) {
    const label = labelOf(item);
    const group = groups.get(label);
    if (group) group.push(item);
    else groups.set(label, [item]);
  }
  for (const group of groups.values()) {
    if (group.length < 2) continue;
    let pending = group.map((item, index) => ({ path: item.path, index, clues: cluesOf(item) }));
    const used = new Set();
    const levels = Math.max(...pending.map(item => item.clues.length));
    for (let level = 0; level < levels && pending.length; level++) {
      const counts = new Map();
      for (const item of pending) {
        const clue = item.clues[level];
        if (clue) counts.set(clue, (counts.get(clue) || 0) + 1);
      }
      pending = pending.filter(item => {
        const clue = item.clues[level];
        if (!clue || counts.get(clue) !== 1 || used.has(clue)) return true;
        notes[item.path] = clue;
        used.add(clue);
        return false;
      });
    }
    for (const item of pending)
      notes[item.path] = [item.clues.find(Boolean), ordinalLabel(item.index + 1)].filter(Boolean).join('  ·  ');
  }
  return notes;
}

// Moves a capture to the desktop's trash (GIO, which Qt's GLib brings along), so a deletion can be
// undone from the file manager.
export function trashCommand(path) {
  const file = String(path || '');
  return file.startsWith('/') ? ['gio', 'trash', '--', file] : [];
}

// How long a finished export of a clip stays under it in the hub, so the result can be watched.
export const EXPORT_SHOWN_MS = 15 * 60 * 1000;

// Which export of the editor (EXPORTS) a clip job is, or ''.
export function exportKind(job) {
  if (!job || job.source !== 'clip') return '';
  const options = job.options || {};
  if (job.actionId === 'media.vertical') return options.fit === 'blur' ? 'verticalWhole' : 'vertical';
  if (job.actionId === 'media.fit') return 'share';
  if (job.actionId === 'media.gif') return 'gif';
  if (job.actionId === 'media.trim') return 'trim';
  return '';
}

// The exports of the clip at `path` (services/Jobs.qml jobs), newest first, for the hub to show while
// they are made instead of closing: { id, kind, state: 'waiting'|'working'|'done'|'failed', progress
// (0..1, or -1 while unknown), output (the made file's path, or ''), reason }. Finished ones stay for
// EXPORT_SHOWN_MS; cancelled and interrupted ones go. At most `limit` (3).
export function clipExports(jobs, path, progress, now, limit) {
  if (!path) return [];
  const uri = fileUri(path);
  const shown = [];
  const list = Array.isArray(jobs) ? jobs : [];
  for (let index = list.length - 1; index >= 0; index--) {
    const job = list[index];
    const kind = exportKind(job);
    if (!kind || !job.inputs || !job.inputs.length || job.inputs[0].uri !== uri) continue;
    const state = job.state === 'queued' ? 'waiting' : job.state === 'running' ? 'working'
      : job.state === 'done' || job.state === 'failed' ? job.state : '';
    if (!state) continue;
    if ((state === 'done' || state === 'failed') && !(now - (job.finishedAt || 0) <= EXPORT_SHOWN_MS)) continue;
    const fraction = state === 'working' && progress && Number.isFinite(progress[job.id]) ? Math.max(0, Math.min(1, progress[job.id])) : -1;
    const output = state === 'done' && job.outputs && job.outputs.length ? fileFromUri(job.outputs[0].uri) : '';
    shown.push({ id: job.id, kind: kind, state: state, progress: fraction, output: output, reason: state === 'failed' ? String(job.reason || '') : '' });
    if (shown.length >= (limit > 0 ? limit : 3)) break;
  }
  return shown;
}

// The export of `kind` of the clip at `path` that is still being made, or null (the hub's Games tab
// shows it on its button).
export function activeExport(jobs, path, kind, progress) {
  const found = clipExports(jobs, path, progress, 0, 50).filter(item => item.kind === kind && (item.state === 'waiting' || item.state === 'working'));
  return found.length ? found[0] : null;
}

function fileFromUri(uri) {
  const text = String(uri || '');
  if (!text.startsWith('file://')) return '';
  try { return decodeURIComponent(text.slice(7)); } catch (error) { return ''; }
}

// The job the editor hands to the file tools (services/Jobs.qml start()), or null. Vertical exports
// carry the person's marks (interface.videoMarks, logic/video-marks.mjs) unless `marked` is false; the
// capture's game names whose logo goes on them, and `title` (the person's own words, up to TITLE_MAX
// characters) is the caption.
export function exportJob(kind, capture, range, duration, marked, title, audioMix, audioSourceId) {
  if (!EXPORTS.includes(kind) || !capture || !capture.path || isPicture(capture.kind)) return null;
  const name = String(capture.path).split('/').pop();
  const options = {};
  // Capture an independent snapshot for queued/retried exports; changing the editor next must
  // not change which tracks the already-requested copy contains. GIF intentionally has no audio.
  if (kind !== 'gif' && audioMix != null) {
    if (!Array.isArray(audioMix) || audioMix.length > 64) return null;
    const seen = new Set();
    for (const track of audioMix) {
      if (!track || !Number.isInteger(track.index) || track.index < 0 || seen.has(track.index)
          || !Number.isFinite(track.gain) || track.gain < 0 || track.gain > 1) return null;
      seen.add(track.index);
    }
    // The job queue sanitizes options to primitives before running or persisting them.
    options.audioMix = JSON.stringify(audioMix.map(({ index, gain }) => ({ index, gain })));
    if (audioSourceId) options.audioSourceId = String(audioSourceId);
  }
  const whole = !range || !(duration > 0) || (range.start <= 0.05 && range.end >= duration - 0.05);
  if (!whole) {
    options.start = timeOption(range.start);
    options.end = timeOption(range.end);
  }
  if (kind === 'gif') { options.width = '480'; options.fps = '15'; }
  // A clip is cut to the frame the person chose, not to the nearest keyframe two seconds away.
  if (kind === 'trim') options.precise = 'yes';
  if (kind === 'share') options.size = String(SHARE_LIMIT_MB);
  // The whole picture over a blurred copy of itself instead of its middle cut out.
  if (kind === 'verticalWhole') options.fit = 'blur';
  if (kind === 'vertical' || kind === 'verticalWhole') {
    options.marks = marked === false ? 'off' : 'on';
    if (options.marks === 'on' && capture.game) options.game = String(capture.game);
    const words = String(title || '').replace(/\s+/g, ' ').trim().slice(0, TITLE_MAX);
    if (words) options.title = words;
  }
  return {
    toolId: 'pentad.media', actionId: ACTIONS[kind], label: LABELS[kind], options: options, source: 'clip',
    inputs: [{ uri: fileUri(capture.path), name: name,
      mimeType: 'video/mp4', sizeBytes: capture.bytes || 0, kind: 'file' }],
    timeoutMs: 30 * 60 * 1000,
  };
}

// How far one press of a gamepad arrow moves in the clip editor, in seconds: a trim handle (`fine`)
// by a tenth, the play position by a second; held down (`streak` repeats in a row) it speeds up.
export function nudgeSeconds(streak, fine) {
  const base = fine ? 0.1 : 1;
  const count = Number.isFinite(streak) ? streak : 0;
  return base * (count >= 15 ? 20 : count >= 5 ? 5 : 1);
}

// The capture before (-1) or after (+1) `path` among `captures` of the same kind group (pictures
// with pictures, videos with videos), or null at either end.
export function neighbourCapture(captures, path, step) {
  const list = Array.isArray(captures) ? captures : [];
  const here = list.findIndex(item => item && item.path === path);
  if (here < 0) return null;
  const picture = isPicture(list[here].kind);
  for (let index = here + (step < 0 ? -1 : 1); index >= 0 && index < list.length; index += step < 0 ? -1 : 1)
    if (list[index] && isPicture(list[index].kind) === picture) return list[index];
  return null;
}

// "1:05" or "1:05.3" for a position in a clip.
export function formatClock(seconds, tenths) {
  const value = Math.max(0, Number.isFinite(seconds) ? seconds : 0);
  const whole = Math.floor(value);
  const text = Math.floor(whole / 60) + ':' + String(whole % 60).padStart(2, '0');
  return tenths ? text + '.' + Math.floor((value - whole) * 10) : text;
}

// The overlay's first line: what the buffer does now. `tone` is 'active', 'recording', 'off' or 'error'.
// `skipped` is a game whose profile says "Don't record" (logic/game-graphics.mjs).
export function overlayStatus({ settings = null, enabled = false, gameOpen = false, available = true, active = false,
  failed = false, recording = false, recordingSeconds = 0, bytes = 0, storage = 'ram', skipped = false } = {}, text) {
  const say = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g,
    (match, key) => args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
  if (recording) return { tone: 'recording', title: say('Recording the game'), detail: formatClock(recordingSeconds) };
  if (skipped && enabled) return { tone: 'off', title: say('Not recorded for this game'), detail: say('Settings → Games → Each game') };
  const state = saveState({ settings: enabled ? settings : null, gameOpen, available, running: active, failed });
  const length = settings ? formatLength(settings.seconds, say) : '';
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
