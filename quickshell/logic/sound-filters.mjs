// Sound filters: chains of modules (noise suppression, gate, compressor, equalizer...) that work on
// the microphone and on each output device, for every app. This file holds the module types, the
// `sound` config document and the PipeWire filter graph a chain turns into. services/SoundFilters.qml
// runs the chains through tools/pentad_sound.py. Qt-free.

import { parseProfiles, profileDefaults } from './sound-profiles.mjs';
import { parseQuality, qualityDefaults } from './signal-path.mjs';

export const NODE_PREFIX = 'pentad.fx.';
export const MIC_CHAIN = 'mic';
// The microphone's filters once more, for playing a recorded sample through them.
export const SAMPLE_CHAIN = 'sample';
export const MAX_MODULES = 12;
const MAX_OUTPUTS = 64;
// A chain counts as up after START_MS; one that keeps stopping is given up after MAX_RESTARTS, and
// one that ran for STABLE_MS starts counting afresh.
export const START_MS = 700;
export const STABLE_MS = 60000;
export const MAX_RESTARTS = 4;

export const EQ_FREQUENCIES = Object.freeze([31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]);
const EQ_WIDTH = 1.41;
export const EQ_RANGE = 12;

const param = (key, label, unit, min, max, step, value) => Object.freeze({ key, label, unit, min, max, step, default: value });
const decibels = (key, label, min, max, value) => param(key, label, 'dB', min, max, 1, value);
const milliseconds = (key, label, min, max, step, value) => param(key, label, 'ms', min, max, step, value);

// `sides`: where a module makes sense. `needs`: the LADSPA plugins it runs on, a key of `packages`.
export const moduleTypes = Object.freeze({
  noise: { label: 'Noise suppression', icon: 'tools/filter-list', sides: ['mic'], needs: 'rnnoise',
    help: 'Removes fans, keyboards and street noise and keeps your voice.',
    params: [param('strictness', 'Voice detection', '%', 0, 95, 5, 50), milliseconds('hold', 'Keep open after speech', 0, 1000, 50, 200)] },
  deep: { label: 'DeepFilterNet', icon: 'tools/filter-list', sides: ['mic'], needs: 'deepfilter', once: true,
    help: 'A neural network that removes noise and keeps the voice cleaner. It takes much more processor time.',
    params: [param('limit', 'Strength', '%', 5, 100, 5, 60)] },
  gate: { label: 'Noise gate', icon: 'tools/input', sides: ['mic', 'output'], needs: 'dynamics',
    help: 'Silence until you are loud enough, so quiet sounds between words disappear.',
    params: [decibels('open', 'Opens at', -60, 0, -36),
      milliseconds('attack', 'Attack', 1, 100, 1, 10), milliseconds('hold', 'Hold', 10, 1000, 10, 200),
      milliseconds('release', 'Release', 10, 1000, 10, 150)] },
  autogain: { label: 'Automatic loudness', icon: 'volume-up', sides: ['mic'], needs: 'studio', once: true,
    help: 'Raises a quiet voice and lowers a loud one until it is as loud as you set.',
    params: [param('target', 'Loudness', 'LUFS', -36, -10, 1, -20), decibels('boost', 'Raise by at most', 0, 40, 18),
      param('floor', 'Leave alone below', 'LUFS', -72, -36, 1, -55)] },
  deesser: { label: 'De-esser', icon: 'media/graphic-eq', sides: ['mic'], needs: 'studio', once: true,
    help: 'Softens sharp “s” and “sh” sounds and leaves the rest of the voice alone.',
    params: [decibels('threshold', 'Starts at', -50, -10, -29), param('ratio', 'Ratio', ':1', 1, 20, 1, 6)] },
  compressor: { label: 'Compressor', icon: 'tools/compress', sides: ['mic', 'output'], needs: 'dynamics',
    help: 'Evens out loud and quiet parts.',
    params: [decibels('threshold', 'Starts at', -30, 0, -18), param('ratio', 'Ratio', ':1', 1, 20, 1, 4),
      milliseconds('attack', 'Attack', 2, 200, 1, 6), milliseconds('release', 'Release', 10, 800, 10, 120),
      decibels('makeup', 'Make louder', 0, 24, 4)] },
  limiter: { label: 'Limiter', icon: 'screenshot/horizontal-rule', sides: ['mic', 'output'], needs: 'dynamics',
    help: 'Nothing gets louder than this, so shouts and explosions do not hurt.',
    params: [decibels('ceiling', 'Loudest', -24, 0, -3), milliseconds('release', 'Release', 10, 800, 10, 60)] },
  gain: { label: 'Gain', icon: 'volume-up', sides: ['mic', 'output'], help: 'Louder or quieter by a fixed amount.',
    params: [decibels('gain', 'Gain', -24, 24, 6)] },
  eq: { label: 'Equalizer', icon: 'media/graphic-eq', sides: ['mic', 'output'], help: 'Ten bands from bass to treble.', params: [] },
  headphones: { label: 'Headphone correction', icon: 'headphones', sides: ['output'], once: true,
    help: 'Evens out what your headphone model adds, from AutoEq measurements.',
    params: [param('strength', 'Strength', '%', 0, 100, 5, 100)] },
  plugin: { label: 'LADSPA effect', icon: 'extension', sides: ['mic', 'output'],
    help: 'Any LADSPA effect installed on this computer.', params: [] },
});
// `icon` is a path under assets/icons/material, without `-symbolic.svg`.
export const moduleOrder = Object.freeze(['noise', 'deep', 'gate', 'eq', 'headphones', 'autogain', 'compressor', 'deesser', 'limiter', 'gain', 'plugin']);

export const modulesFor = side => moduleOrder.filter(type => moduleTypes[type].sides.includes(side));

export const packages = Object.freeze({ rnnoise: 'noise-suppression-for-voice', dynamics: 'swh-plugins', deepfilter: 'deepfilternet-ladspa', studio: 'lsp-plugins-ladspa' });

// Ten gains in dB, one per EQ_FREQUENCIES.
export const eqPresets = Object.freeze([
  { id: 'flat', label: 'Flat', gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  { id: 'bass', label: 'More bass', gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0] },
  { id: 'treble', label: 'More treble', gains: [0, 0, 0, 0, 0, 0, 1, 3, 4, 5] },
  { id: 'voice', label: 'Clear voice', gains: [-10, -8, -3, -2, 0, 1, 3, 3, 1, 0] },
  { id: 'steps', label: 'Footsteps', gains: [-6, -5, -3, 0, 1, 2, 4, 5, 2, 0] },
  { id: 'night', label: 'Quiet evening', gains: [-8, -6, -3, 0, 1, 2, 1, 0, -1, -2] },
]);

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
const number = (value, min, max, fallback) => (typeof value === 'number' && Number.isFinite(value) ? clamp(value, min, max) : fallback);
const line = (value, length = 200) => (typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, length) : '');
const round = (value, digits = 4) => Number(value.toFixed(digits));
export const toLinear = db => Math.pow(10, db / 20);

// ---- The document ----

export const filterDefaults = Object.freeze({ schemaVersion: 1, mic: Object.freeze({ on: false, modules: Object.freeze([]) }), outputs: Object.freeze({}), profiles: profileDefaults, quality: qualityDefaults });

function parseBands(value) {
  if (!Array.isArray(value)) return [];
  return value.slice(0, 16).filter(band => object(band) && ['PK', 'LSC', 'HSC'].includes(band.type)
    && [band.freq, band.gain, band.q].every(Number.isFinite) && band.freq > 0 && band.q > 0)
    .map(band => ({ type: band.type, freq: clamp(band.freq, 10, 22000), gain: clamp(band.gain, -30, 30), q: clamp(band.q, 0.05, 20) }));
}

function parsePreset(value) {
  if (!object(value)) return null;
  const bands = parseBands(value.bands);
  const name = line(value.name);
  return name && bands.length ? { name, kind: line(value.kind, 20), source: line(value.source, 60), preamp: number(value.preamp, -40, 0, 0), bands } : null;
}

function parseControl(value) {
  if (!object(value) || !line(value.name) || !Number.isFinite(value.min) || !Number.isFinite(value.max) || value.max <= value.min) return null;
  const middle = number(value.default, value.min, value.max, value.min);
  return { name: String(value.name).slice(0, 200), min: value.min, max: value.max, default: middle,
    value: number(value.value, value.min, value.max, middle), toggle: value.toggle === true, integer: value.integer === true };
}

function parseEffect(value) {
  const names = list => (Array.isArray(list) ? list.filter(name => line(name)).map(name => String(name).slice(0, 200)) : []);
  if (!object(value) || !/^[A-Za-z0-9_.+-]{1,120}$/.test(value.library || '') || !line(value.label)) return null;
  const inputs = names(value.inputs), outputs = names(value.outputs);
  if (inputs.length !== outputs.length || inputs.length < 1 || inputs.length > 2) return null;
  return { library: value.library, label: line(value.label), name: line(value.name) || line(value.label), maker: line(value.maker), inputs, outputs,
    controls: (Array.isArray(value.controls) ? value.controls : []).slice(0, 24).map(parseControl).filter(Boolean) };
}

function parseModule(value, side, id) {
  if (!object(value) || !own(moduleTypes, value.type) || !moduleTypes[value.type].sides.includes(side)) return null;
  const type = moduleTypes[value.type];
  const given = object(value.values) ? value.values : {};
  const values = {};
  for (const item of type.params) values[item.key] = number(given[item.key], item.min, item.max, item.default);
  const module = { id, type: value.type, on: value.on !== false, values };
  if (value.type === 'eq') module.gains = EQ_FREQUENCIES.map((_, index) => number(Array.isArray(value.gains) ? value.gains[index] : 0, -EQ_RANGE, EQ_RANGE, 0));
  if (value.type === 'headphones') module.preset = parsePreset(value.preset);
  if (value.type === 'plugin') {
    module.effect = parseEffect(value.effect);
    if (!module.effect) return null;
  }
  return module;
}

function parseChain(value, side) {
  const source = object(value) ? value : {};
  const modules = [];
  const ids = new Set();
  for (const item of Array.isArray(source.modules) ? source.modules : []) {
    if (modules.length >= MAX_MODULES) break;
    let id = object(item) && /^m[0-9]{1,6}$/.test(item.id || '') && !ids.has(item.id) ? item.id : '';
    for (let next = 1; !id; next++) if (!ids.has(`m${next}`)) id = `m${next}`;
    const module = parseModule(item, side, id);
    if (!module || (moduleTypes[module.type].once && modules.some(other => other.type === module.type))) continue;
    ids.add(id);
    modules.push(module);
  }
  return { on: source.on === true, modules };
}

// Anything unreadable falls back to its default instead of failing: a chain a person tuned must not
// disappear because of one bad number.
export function parseSound(input) {
  const source = object(input) ? input : {};
  const outputs = {};
  for (const name of Object.keys(object(source.outputs) ? source.outputs : {}).slice(0, MAX_OUTPUTS)) {
    if (!validDevice(name)) continue;
    outputs[name] = Object.assign(parseChain(source.outputs[name], 'output'), { label: line(source.outputs[name] && source.outputs[name].label) });
  }
  return Object.assign({}, source, { schemaVersion: 1, mic: parseChain(source.mic, 'mic'), outputs,
    profiles: parseProfiles(source.profiles, eqPresets.map(preset => preset.id)), quality: parseQuality(source.quality) });
}

export function validDevice(name) {
  return typeof name === 'string' && name.length > 0 && name.length <= 300 && !/[\u0000-\u001f]/.test(name)
    && !name.startsWith(NODE_PREFIX) && !['__proto__', 'constructor', 'prototype'].includes(name);
}

export function anyOn(document) {
  return !!document && ((!!document.mic && document.mic.on) || Object.keys(document.outputs || {}).some(name => document.outputs[name].on));
}

// `target` is 'mic' or an output device's PipeWire node name.
export const sideOf = target => (target === MIC_CHAIN ? 'mic' : 'output');
export function chainOf(document, target) {
  const chain = target === MIC_CHAIN ? document && document.mic
    : document && document.outputs && own(document.outputs, target) ? document.outputs[target] : null;
  return chain || { on: false, modules: [] };
}
export function withChain(document, target, chain, label = '') {
  if (target === MIC_CHAIN) return parseSound(Object.assign({}, document, { mic: chain }));
  if (!validDevice(target)) return parseSound(document);
  const before = chainOf(document, target);
  return parseSound(Object.assign({}, document, { outputs: Object.assign({}, document && document.outputs, {
    [target]: Object.assign({}, chain, { label: label || before.label || '' }) }) }));
}

// A change to the profiles (logic/sound-profiles.mjs): `kind` '' changes the switch above them.
export function withProfile(document, kind, change) {
  const profiles = (document && document.profiles) || profileDefaults;
  return parseSound(Object.assign({}, document, { profiles: Object.assign({}, profiles,
    kind ? { [kind]: Object.assign({}, profiles[kind], change) } : change) }));
}

// A change to the sample rate setting or the music output (logic/signal-path.mjs).
export function withQuality(document, change) {
  return parseSound(Object.assign({}, document, { quality: Object.assign({}, (document && document.quality) || qualityDefaults, change) }));
}

// The document as it plays while a profile brings its own equalizer to one output: the saved chain
// stays as it is. An output whose filters are off plays the equalizer alone.
export function withEqualizer(document, target, presetId) {
  const preset = eqPresets.find(item => item.id === presetId);
  if (!preset || !validDevice(target)) return document;
  const saved = chainOf(document, target);
  let chain = saved.on ? saved : Object.assign({}, saved, { on: true, modules: saved.modules.filter(module => module.type === 'eq') });
  if (!chain.modules.some(module => module.type === 'eq')) {
    if (preset.id === 'flat') return document;
    chain = addModule(chain, 'eq');
  }
  const first = chain.modules.find(module => module.type === 'eq');
  if (!first) return document;
  return withChain(document, target, Object.assign({}, chain, { modules: chain.modules.filter(module => module.type !== 'eq' || module === first)
    .map(module => (module === first ? Object.assign({}, module, { on: true, gains: preset.gains.slice() }) : module)) }));
}

// ---- Editing a chain ----

export function newModule(chain, type, extra = {}) {
  const used = chain.modules.map(module => Number(module.id.slice(1)));
  const values = {};
  for (const item of moduleTypes[type].params) values[item.key] = item.default;
  return Object.assign({ id: `m${Math.max(0, ...used) + 1}`, type, on: true, values }, type === 'eq' ? { gains: eqPresets[0].gains.slice() } : {}, extra);
}
export function canAdd(chain, type) {
  return own(moduleTypes, type) && chain.modules.length < MAX_MODULES
    && !(moduleTypes[type].once && chain.modules.some(module => module.type === type));
}
export function addModule(chain, type, extra) {
  if (!canAdd(chain, type)) return chain;
  const module = newModule(chain, type, extra);
  // A limiter protects what comes after everything else, so the others go in front of it.
  const last = chain.modules.length - 1;
  const at = type !== 'limiter' && last >= 0 && chain.modules[last].type === 'limiter' ? last : last + 1;
  const modules = chain.modules.slice();
  modules.splice(at, 0, module);
  return Object.assign({}, chain, { on: true, modules });
}
export function changeModule(chain, id, change) {
  return Object.assign({}, chain, { modules: chain.modules.map(module => (module.id === id ? Object.assign({}, module, change) : module)) });
}
export function setValue(chain, id, key, value) {
  const module = chain.modules.find(item => item.id === id);
  if (!module) return chain;
  const values = Object.assign({}, module.values, { [key]: value });
  return changeModule(chain, id, { values });
}
// One control of a LADSPA effect.
export function setControl(chain, id, name, value) {
  const module = chain.modules.find(item => item.id === id);
  if (!module || !module.effect) return chain;
  return changeModule(chain, id, { effect: Object.assign({}, module.effect, {
    controls: module.effect.controls.map(item => (item.name === name ? Object.assign({}, item, { value: clamp(value, item.min, item.max) }) : item)) }) });
}
export function removeModule(chain, id) {
  const modules = chain.modules.filter(module => module.id !== id);
  return Object.assign({}, chain, { on: chain.on && modules.length > 0, modules });
}
export function moveModule(chain, id, index) {
  const from = chain.modules.findIndex(module => module.id === id);
  if (from < 0) return chain;
  const modules = chain.modules.slice();
  const [module] = modules.splice(from, 1);
  modules.splice(clamp(index, 0, modules.length), 0, module);
  return Object.assign({}, chain, { modules });
}
export function eqPresetOf(gains) {
  const match = eqPresets.find(preset => preset.gains.every((gain, index) => Math.abs(gain - gains[index]) < 0.01));
  return match ? match.id : '';
}

// ---- What this computer can run ----

export function parseProbe(reply) {
  if (!object(reply) || reply.ok !== true) return { known: false, pipewire: false, version: [0, 0], live: false, listen: false, sample: false, pacman: false,
    rnnoise: false, dynamics: false, deepfilter: false, studio: false };
  const libraries = object(reply.libraries) ? reply.libraries : {};
  const version = Array.isArray(reply.version) && reply.version.every(Number.isInteger) ? reply.version.slice(0, 2) : [0, 0];
  return { known: true, pipewire: reply.pipewire === true, version, live: reply.live === true, listen: reply.listen === true, sample: reply.sample === true, pacman: reply.pacman === true,
    rnnoise: libraries.rnnoise === true, dynamics: libraries.sc4 === true && libraries.sc4m === true && libraries.gate === true,
    deepfilter: libraries.deepfilter === true, studio: libraries.lsp === true };
}
export const sampleCapabilities = Object.freeze({ known: true, pipewire: true, version: [1, 6], live: true, listen: true, sample: true, pacman: true, rnnoise: true, dynamics: true, deepfilter: true, studio: true });
// The package a module still needs, or '' when it can run.
export function missing(type, capabilities) {
  const rule = moduleTypes[type];
  if (!rule || !capabilities || !capabilities.known) return '';
  return rule.needs && !capabilities[rule.needs] ? packages[rule.needs] : '';
}

// [{ name, types }]: the packages this side's filters still need, with the filters that need them.
export function missingPackages(side, capabilities) {
  const found = [];
  for (const type of modulesFor(side)) {
    const name = missing(type, capabilities);
    if (!name) continue;
    const known = found.find(item => item.name === name);
    if (known) known.types.push(type);
    else found.push({ name, types: [type] });
  }
  return found;
}
// Installed effects whose name or maker holds every word, for a side: a microphone has one channel.
export function matchEffects(effects, query, side, limit = 8) {
  const words = String(query || '').toLowerCase().split(/\s+/).filter(Boolean);
  return (effects || []).filter(effect => (side === 'output' || effect.inputs.length === 1)
    && words.every(word => `${effect.name} ${effect.maker} ${effect.label}`.toLowerCase().includes(word))).slice(0, limit);
}

// The effect's maker without the mail address libraries like to add.
export const makerName = maker => String(maker || '').replace(/\s*<[^>]*>/g, '').trim();

// ---- The PipeWire graph ----

const labels = { PK: 'bq_peaking', LSC: 'bq_lowshelf', HSC: 'bq_highshelf' };

// The bands a module applies, or null when it is not an equalizer.
export function bandsOf(module) {
  if (module.type === 'eq') return module.gains.map((gain, index) => ({ type: 'PK', freq: EQ_FREQUENCIES[index], gain, q: EQ_WIDTH }));
  if (module.type === 'headphones') {
    const share = module.values.strength / 100;
    return module.preset ? module.preset.bands.map(band => ({ type: band.type, freq: band.freq, q: band.q, gain: band.gain * share })) : [];
  }
  return null;
}

// The gain in dB of the bands at a frequency (the Audio EQ Cookbook biquads PipeWire uses).
export function responseAt(bands, frequency, rate = 48000) {
  let total = 0;
  const w = 2 * Math.PI * Math.min(frequency, rate * 0.499) / rate;
  for (const band of bands) {
    if (!band.gain) continue;
    const a = Math.pow(10, band.gain / 40), w0 = 2 * Math.PI * Math.min(band.freq, rate * 0.499) / rate;
    const cos = Math.cos(w0), alpha = Math.sin(w0) / (2 * band.q);
    let b0, b1, b2, a0, a1, a2;
    if (band.type === 'PK') {
      b0 = 1 + alpha * a; b1 = -2 * cos; b2 = 1 - alpha * a;
      a0 = 1 + alpha / a; a1 = -2 * cos; a2 = 1 - alpha / a;
    } else {
      const s = band.type === 'LSC' ? 1 : -1, root = 2 * Math.sqrt(a) * alpha;
      b0 = a * ((a + 1) - s * (a - 1) * cos + root); b1 = s * 2 * a * ((a - 1) - s * (a + 1) * cos); b2 = a * ((a + 1) - s * (a - 1) * cos - root);
      a0 = (a + 1) + s * (a - 1) * cos + root; a1 = -s * 2 * ((a - 1) + s * (a + 1) * cos); a2 = (a + 1) + s * (a - 1) * cos - root;
    }
    const power = (x0, x1, x2) => {
      const real = x0 + x1 * Math.cos(w) + x2 * Math.cos(2 * w), imaginary = x1 * Math.sin(w) + x2 * Math.sin(2 * w);
      return real * real + imaginary * imaginary;
    };
    total += 10 * Math.log10(power(b0, b1, b2) / power(a0, a1, a2));
  }
  return total;
}
// The frequency at a share (0–1) of an equalizer's width: one octave per band, each band in the
// middle of its own column.
export const frequencyAt = share => 31.25 * Math.pow(2, share * EQ_FREQUENCIES.length - 0.5);
// `count` points from 20 Hz to 20 kHz, evenly spaced by ear: [{ freq, gain }].
export function responseCurve(bands, count = 96) {
  const points = [];
  for (let index = 0; index < count; index++) {
    const freq = 20 * Math.pow(1000, index / (count - 1));
    points.push({ freq, gain: responseAt(bands, freq) });
  }
  return points;
}
// Boosting a band can push music past full scale, so an output's equalizer turns everything down by
// its own highest point first.
export function headroom(bands) {
  return 0 - Math.max(0, ...responseCurve(bands, 192).map(point => point.gain));
}

const builtin = (label, control) => ({ type: 'builtin', label, control, inputs: ['In'], outputs: ['Out'] });
const ladspa = (plugin, label, control, inputs, outputs) => ({ type: 'ladspa', plugin, label, control, inputs, outputs });
function dynamics(channels, control) {
  return channels === 1 ? ladspa('sc4m_1916', 'sc4m', control, ['Input'], ['Output'])
    : ladspa('sc4_1882', 'sc4', control, ['Left input', 'Right input'], ['Left output', 'Right output']);
}
const compress = (channels, attack, release, threshold, ratio, knee, makeup, detector) => dynamics(channels, {
  'RMS/peak': detector, 'Attack time (ms)': attack, 'Release time (ms)': release, 'Threshold level (dB)': threshold,
  'Ratio (1:n)': ratio, 'Knee radius (dB)': knee, 'Makeup gain (dB)': makeup });
// LSP Plugins names an effect by its address. Every control without a default is set here.
const studio = (name, control) => ladspa('lsp-plugins-ladspa', `http://lsp-plug.in/plugins/ladspa/${name}`, control, ['Input'], ['Output']);
const level = db => builtin('linear', { Mult: round(toLinear(db), 6), Add: 0 });

// The filters one module becomes, in order.
function stages(module, channels) {
  const v = module.values;
  switch (module.type) {
    case 'noise': return [ladspa('librnnoise_ladspa', 'noise_suppressor_mono', { 'VAD Threshold (%)': v.strictness,
      'VAD Grace Period (ms)': v.hold, 'Retroactive VAD Grace (ms)': 0 }, ['Input'], ['Output'])];
    // 100 dB is DeepFilterNet's own "no limit"; from 60 dB on nothing of the noise is left to hear.
    case 'deep': return [ladspa('libdeep_filter_ladspa', 'deep_filter_mono', { 'Attenuation Limit (dB)': v.limit >= 100 ? 100 : round(v.limit * 0.6) },
      ['Audio In'], ['Audio Out'])];
    case 'autogain': return [studio('autogain_mono', { 'Desired loudness level (LUFS)': v.target, 'Level drift (dB)': 6,
      'The level of silence (LUFS)': v.floor, 'Enable maximum amplification gain limitation': 1, 'The maximum amplification gain (dB)': v.boost,
      'Enable quick amplifier': 0, 'Long gain grow amount': 6, 'Long gain grow time (ms)': 1000, 'Long gain fall amount': 6,
      'Long gain fall time (ms)': 500, 'Short gain grow amount': 3, 'Short gain grow time (ms)': 20, 'Short gain fall amount': 3, 'Short gain fall time (ms)': 9 })];
    // It splits the sound at 4 kHz and turns only the upper part down, while "s" sounds are loud there.
    case 'deesser': return [studio('deesser_mono', { 'Enable frequency split': 2, 'Frequency split slope': 2, 'Split frequency (Hz)': 4000,
      'High-pass filter slope': 2, 'High-pass filter frequency (Hz)': 4500, 'Peak filter 1 on': 0, 'Threshold (G)': round(toLinear(v.threshold), 6),
      'Attack time (ms)': 0.5, 'Release time (ms)': 50, 'Ratio': v.ratio, 'Knee (G)': 0.5 })];
    // PipeWire has a gate of its own, but 1.6 builds of it never open without a level input.
    case 'gate': return [ladspa('gate_1410', 'gate', { 'LF key filter (Hz)': 33.6, 'HF key filter (Hz)': 23520, 'Threshold (dB)': v.open,
      'Attack (ms)': v.attack, 'Hold (ms)': v.hold, 'Decay (ms)': v.release, 'Range (dB)': -90,
      'Output select (-1 = key listen, 0 = gate, 1 = bypass)': 0 }, ['Input'], ['Output'])];
    case 'compressor': return [compress(channels, v.attack, v.release, v.threshold, v.ratio, 4, v.makeup, 0.5)];
    // The compressor turns loud parts down softly; the clamp catches what is faster than its attack.
    case 'limiter': {
      const peak = round(toLinear(v.ceiling), 6);
      return [compress(channels, 1.5, v.release, v.ceiling - 1, 20, 1, 0, 1), builtin('clamp', { Min: -peak, Max: peak })];
    }
    case 'gain': return [level(v.gain)];
    case 'eq': case 'headphones': {
      const bands = bandsOf(module);
      if (!bands.length) return [];
      const filters = bands.map(band => builtin(labels[band.type], { Freq: band.freq, Q: band.q, Gain: round(band.gain) }));
      const preamp = module.type === 'headphones' ? module.preset.preamp * v.strength / 100 : channels === 2 ? headroom(bands) : 0;
      return [level(preamp)].concat(filters);
    }
    case 'plugin': {
      const effect = module.effect, control = {};
      for (const item of effect.controls) control[item.name] = item.value;
      if (effect.inputs.length > channels) return [];
      return [ladspa(effect.library, effect.label, control, effect.inputs, effect.outputs)];
    }
  }
  return [];
}

export function activeModules(chain, capabilities) {
  if (!chain || !chain.on) return [];
  return chain.modules.filter(module => module.on && !missing(module.type, capabilities) && (module.type !== 'headphones' || module.preset));
}

// { nodes, links, inputs, outputs } for PipeWire's filter-chain, or null when nothing would change the
// sound. A stage with one input runs once per channel; a stereo one takes both.
export function buildGraph(chain, channels, capabilities) {
  const nodes = [], links = [];
  let inputs = null, open = null;
  for (const module of activeModules(chain, capabilities)) {
    stages(module, channels).forEach((stage, index) => {
      const width = stage.inputs.length, copies = channels / width;
      const starts = [], ends = [];
      for (let copy = 0; copy < copies; copy++) {
        const name = `${module.id}.${index}.${copy}`;
        nodes.push(Object.assign({ type: stage.type, name }, stage.plugin ? { plugin: stage.plugin } : {}, { label: stage.label, control: stage.control }));
        for (const port of stage.inputs) starts.push(`${name}:${port}`);
        for (const port of stage.outputs) ends.push(`${name}:${port}`);
      }
      if (open) open.forEach((output, channel) => links.push({ output, input: starts[channel] }));
      else inputs = starts;
      open = ends;
    });
  }
  return nodes.length ? { nodes, links, inputs, outputs: open } : null;
}

// What a running chain cannot change without a restart. Control values are left out.
export function graphKey(graph) {
  return graph ? JSON.stringify([graph.nodes.map(node => [node.type, node.name, node.plugin || '', node.label]), graph.links]) : '';
}
export function graphControls(graph) {
  const controls = {};
  for (const node of graph ? graph.nodes : []) for (const name of Object.keys(node.control)) controls[`${node.name}:${name}`] = node.control[name];
  return controls;
}
export function changedControls(before, after) {
  const changed = {};
  for (const key of Object.keys(after)) if (before[key] !== after[key]) changed[key] = after[key];
  return changed;
}
// The pw-cli command that changes controls of a running chain. PipeWire takes [name value name value].
export function controlCommand(nodeName, controls) {
  const params = [];
  for (const key of Object.keys(controls)) params.push(key, controls[key]);
  return ['pw-cli', 'set-param', nodeName, 'Props', JSON.stringify({ params }).replace(/([,[])(-?\d+)(?=[,\]])/g, '$1$2.0')];
}

// Names the filters give their PipeWire nodes, so the rest of the shell can look past them.
export const isFilterNode = name => typeof name === 'string' && name.startsWith(NODE_PREFIX);
// The filter's own end that carries the sound on (an output) or takes it in (the microphone).
export const streamNodeName = name => `${name}.stream`;

function hash(text) {
  let value = 2166136261;
  for (let index = 0; index < text.length; index++) value = Math.imul(value ^ text.charCodeAt(index), 16777619) >>> 0;
  return value.toString(16).padStart(8, '0');
}
// The chain's short name: it names the process's config file and the PipeWire nodes.
export const chainId = target => (target === MIC_CHAIN || target === SAMPLE_CHAIN ? target : `out-${hash(target)}`);
export const nodeName = target => NODE_PREFIX + chainId(target);

// The config of the `pipewire` process that runs one chain. WirePlumber's smart filter policy puts it
// between the apps and the device, so the device stays the default one, its volume keeps working and
// apps need no setup. An output chain names its device; the microphone's follows the default one. The
// sample chain is an output of its own that only the recorded sample plays into.
export function chainConfig(target, graph, description) {
  const mic = target === MIC_CHAIN, sample = target === SAMPLE_CHAIN, name = nodeName(target), channels = mic || sample ? 1 : 2;
  const main = Object.assign({ 'node.name': name, 'media.class': mic ? 'Audio/Source' : 'Audio/Sink', 'state.restore-props': false },
    sample ? { 'priority.session': 0 } : { 'filter.smart': true, 'filter.smart.name': name },
    mic || sample ? {} : { 'filter.smart.target': { 'node.name': target } });
  const stream = { 'node.name': `${name}.stream`, 'node.passive': true, 'state.restore-props': false, 'state.restore-target': false, 'stream.dont-remix': !mic && !sample };
  return {
    'context.properties': { 'log.level': 1 },
    'context.spa-libs': { 'audio.convert.*': 'audioconvert/libspa-audioconvert', 'support.*': 'support/libspa-support' },
    'context.modules': [
      { name: 'libpipewire-module-rt', args: { 'nice.level': -11 }, flags: ['ifexists', 'nofail'] },
      { name: 'libpipewire-module-protocol-native' },
      { name: 'libpipewire-module-client-node' },
      { name: 'libpipewire-module-adapter' },
      { name: 'libpipewire-module-filter-chain', args: Object.assign({
        'node.description': description, 'media.name': description,
        'audio.channels': channels, 'audio.position': channels === 1 ? ['MONO'] : ['FL', 'FR'], 'filter.graph': graph,
        'capture.props': mic ? stream : main, 'playback.props': mic ? main : stream,
      // Both noise removers only work at 48 kHz; the other filters follow the device.
      }, graph.nodes.some(node => ['noise_suppressor_mono', 'deep_filter_mono'].includes(node.label)) ? { 'audio.rate': 48000 } : {}) },
    ],
  };
}

// The chains that should run now: [{ target, id, graph }]. `outputs` are the connected devices' names.
// `sample`: 'record' keeps the microphone's chain out of the way of a recording, 'filtered' runs the
// sample chain, which works also while the microphone's filters are off.
export function runningChains(document, outputs, capabilities, sample = '') {
  if (!capabilities || !capabilities.known || !capabilities.pipewire) return [];
  const targets = [MIC_CHAIN].concat((outputs || []).filter(name => validDevice(name) && own(document.outputs, name)));
  const chains = [];
  if (sample === 'record') targets.shift();
  if (sample === 'filtered') {
    const graph = buildGraph(Object.assign({}, chainOf(document, MIC_CHAIN), { on: true }), 1, capabilities);
    if (graph) chains.push({ target: SAMPLE_CHAIN, id: SAMPLE_CHAIN, graph });
  }
  for (const target of targets) {
    const graph = buildGraph(chainOf(document, target), target === MIC_CHAIN ? 1 : 2, capabilities);
    if (graph) chains.push({ target, id: chainId(target), graph });
  }
  return chains;
}

// ---- Words ----

export function valueText(item, value) {
  if (item.unit === ':1') return `${value}:1`;
  const sign = item.unit === 'dB' && value > 0 && item.min < 0 && item.max > 0 ? '+' : '';
  const shown = String(value).replace('-', '\u2212');
  return item.unit === '%' ? `${shown}%` : `${sign}${shown} ${item.unit}`;
}
export const gainText = gain => (gain > 0 ? `+${gain}` : String(gain).replace('-', '\u2212'));
// A LADSPA control's value with as many digits as its range is fine.
export function controlText(item) {
  const range = item.max - item.min;
  return item.value.toFixed(item.integer || range >= 100 ? 0 : range >= 10 ? 1 : 2).replace('-', '\u2212');
}
// A peak (0–1) as a share of a meter that starts at -60 dB.
export const meterShare = peak => (peak > 0 ? clamp(1 + 20 * Math.log10(peak) / 60, 0, 1) : 0);
export const frequencyText = value => (value >= 1000 ? `${value / 1000}k` : String(value));

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (_, key) => (args && own(args, key) ? args[key] : ''));
// The short fact beside a module's name while it is folded.
export function moduleSummary(module, text = english) {
  const v = module.values;
  switch (module.type) {
    case 'noise': return '';
    case 'deep': return valueText(moduleTypes.deep.params[0], v.limit);
    case 'autogain': return valueText(moduleTypes.autogain.params[0], v.target);
    case 'deesser': return valueText(moduleTypes.deesser.params[0], v.threshold);
    case 'gate': return valueText(moduleTypes.gate.params[0], v.open);
    case 'compressor': return `${v.ratio}:1`;
    case 'limiter': return valueText(moduleTypes.limiter.params[0], v.ceiling);
    case 'gain': return valueText(moduleTypes.gain.params[0], v.gain);
    case 'eq': { const id = eqPresetOf(module.gains); return text(id ? eqPresets.find(preset => preset.id === id).label : 'Your own'); }
    case 'headphones': return module.preset ? module.preset.name : text('Choose a model');
    default: return '';
  }
}
export function errorText(reason) {
  switch (reason) {
    case 'missing-pipewire': return 'Filters need PipeWire.';
    case 'safe-mode': return 'Unavailable in safe mode';
    case 'stopped': return 'The filters stopped. Sound plays without them.';
    default: return 'Could not start the filters. Sound plays without them.';
  }
}
