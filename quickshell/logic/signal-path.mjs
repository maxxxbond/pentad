// The way a sound takes from its player to the device, in words for people who are not audio
// experts, and the two settings about it: following the track's sample rate, and an output kept for
// music. The facts come from tools/pentad_sound.py `path`; services/SoundPath.qml reads them.
import { streamRole } from './sound-mix.mjs';

// ---- Settings, saved in the sound document ----

// `before`: PipeWire's allowed rates before Pentad changed them. `output`: the node name of the
// device kept for music ('' for none); `returns`: it was the default output when it was chosen.
export const qualityDefaults = Object.freeze({ follow: false, before: Object.freeze([]), output: '', outputLabel: '', returns: false });

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const line = (value, length) => (typeof value === 'string' && value.length <= length && !/[\u0000-\u001f]/.test(value) ? value : '');

export function parseQuality(input) {
  const source = object(input) ? input : {};
  const output = line(source.output, 300);
  return {
    follow: source.follow === true,
    before: (Array.isArray(source.before) ? source.before : []).filter(rate => Number.isInteger(rate) && rate >= 8000 && rate <= 768000).slice(0, 32),
    output, outputLabel: output ? line(source.outputLabel, 200) : '', returns: output !== '' && source.returns === true,
  };
}

// ---- What plays now ----

const triple = value => (Array.isArray(value) && value.length === 3 && value.every(Number.isFinite) ? value : [0, 0, 0]);

// The helper's reply as [{ app, binary, role, rate, bits, filtered, volume, device: { … } }].
export function parsePaths(reply) {
  if (!object(reply) || !reply.ok || !Array.isArray(reply.paths)) return [];
  return reply.paths.filter(item => object(item) && object(item.device)).map(item => {
    const own = triple(item.format), device = triple(item.device.format);
    return { app: line(item.app, 200), binary: line(item.binary, 200), role: line(item.role, 40), rate: own[0], bits: own[1],
      filtered: item.filtered === true, volume: item.volume === true,
      device: { name: line(item.device.name, 300), label: line(item.device.label, 200), rate: device[0], bits: device[1],
        codec: line(item.device.codec, 40), bluetooth: item.device.bluetooth === true, virtual: item.device.virtual === true } };
  });
}

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => (args && args[key] !== undefined ? args[key] : match));
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

export const rateText = rate => (rate > 0 ? `${Math.round(rate / 100) / 10} kHz` : '');
// 32-bit samples are mostly 24 or 16 bits in a larger box, so only the certain sizes are said.
export const formatText = (rate, bits) => [rateText(rate), bits === 16 || bits === 24 ? `${bits} bit` : ''].filter(Boolean).join(' · ');

const codecs = Object.freeze({ sbc: 'SBC', sbc_xq: 'SBC XQ', aac: 'AAC', aac_eld: 'AAC', aptx: 'aptX', aptx_hd: 'aptX HD', aptx_ll: 'aptX LL', ldac: 'LDAC',
  lc3: 'LC3', lc3plus_h3: 'LC3plus', lc3plus_hr: 'LC3plus', msbc: 'mSBC', cvsd: 'CVSD', opus_05: 'Opus', opus_g: 'Opus' });

// The steps of one path: { icon, title, detail, note, warn }. A note says what happens; `warn` marks
// the step where quality drops. `others` counts the other sounds on the same device.
export function pathSteps(path, others, follow, text = english, plural = englishPlural) {
  if (!path) return [];
  const steps = [{ icon: 'media/music-note', title: path.app || text('Unknown app'), detail: formatText(path.rate, path.bits), note: '', warn: false }];
  if (path.filtered) steps.push({ icon: 'media/graphic-eq', title: text('Sound filters'), detail: '', note: text('Your equalizer and filters change the sound on purpose.'), warn: false });
  const device = path.device;
  if (path.rate > 0 && device.rate > 0 && path.rate !== device.rate)
    steps.push({ icon: 'activity/sync', title: text('Converted to {rate}', { rate: rateText(device.rate) }), detail: '', warn: true,
      note: follow ? text('The rate changes when a sound starts, not while it plays. If this stays, something else keeps the device busy, or it does not know {rate}.', { rate: rateText(path.rate) })
        : text('The player sends {rate}. Settings, Sound can let the device follow it.', { rate: rateText(path.rate) }) });
  if (path.volume) steps.push({ icon: 'volume-up', title: text('Volume'), detail: '', note: text('The computer turns the sound down, not the device.'), warn: false });
  if (others > 0) steps.push({ icon: 'media/queue-music', title: text('Mixed'), detail: '',
    note: plural(others, 'Together with {count} other sound.', 'Together with {count} other sounds.'), warn: false });
  const shorter = !device.bluetooth && path.bits > 16 && device.bits === 16;
  steps.push({ icon: device.bluetooth ? 'devices/bluetooth' : 'devices/speaker', title: device.label || text('Output device'),
    detail: device.bluetooth ? codecs[device.codec] || '' : formatText(device.rate, device.bits), warn: device.bluetooth || shorter,
    note: device.bluetooth ? text('Bluetooth compresses the sound.') : shorter ? text('The device takes 16 bit, less than the player sends.') : '' });
  return steps;
}

// One line about the whole path. Without both ends it claims nothing.
export function pathVerdict(path, others, text = english) {
  if (!path) return { text: text('Nothing is playing.'), warn: false };
  const device = path.device;
  if (device.virtual || !path.rate || (!device.rate && !device.bluetooth)) return { text: text('What reaches the device is unknown.'), warn: false };
  if (pathSteps(path, others, false).some(step => step.warn)) return { text: text('Quality drops on the way.'), warn: true };
  if (path.filtered || path.volume || others > 0) return { text: text('Filters, volume and mixing can change what you hear.'), warn: false };
  if (path.bits === device.bits && [16, 24].includes(path.bits)) return { text: text('The sample rate and bit depth match.'), warn: false };
  return { text: text('What reaches the device is unknown.'), warn: false };
}

const plain = value => String(value || '').trim().toLowerCase();
// Match the full app or program name. A partial match can describe another player's stream.
export function pathOfPlayer(paths, player) {
  const name = plain(player);
  const named = name ? paths.filter(path => plain(path.app) === name || plain(path.binary) === name) : [];
  return named.length === 1 ? named[0] : null;
}

// The island's words for what reaches the device, '' when that is not certain.
export function deviceText(path) {
  if (!path || path.device.virtual) return '';
  return path.device.bluetooth ? codecs[path.device.codec] || '' : formatText(path.device.rate, path.device.bits);
}

// ---- The output kept for music ----

// What to move so that music has `device` (an output id) to itself: the new default output ('' to
// keep it) and the streams [{ id, to }]. null when the device or a second output is missing.
export function planMusicOutput(device, streams, current, outputs) {
  const other = outputs.find(id => id !== device);
  if (!device || !outputs.includes(device) || !other) return null;
  const rest = current === device ? other : current;
  const moves = [];
  for (const stream of streams) {
    const music = streamRole(stream) === 'music';
    if (!stream.outputId || stream.pendingOutput) continue;
    if (music && stream.outputId !== device) moves.push({ id: stream.id, to: device });
    if (!music && stream.outputId === device) moves.push({ id: stream.id, to: rest });
  }
  return { output: current === device ? other : '', moves };
}
