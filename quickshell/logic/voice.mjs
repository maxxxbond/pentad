// The microphone in plain words: five sliders over the microphone's chain of filters, and the settings
// a measured voice needs. A slider reads and moves the values of the same filters the full list shows
// (logic/sound-filters.mjs), so nothing is saved twice. Qt-free.

import { addModule, changeModule, eqPresets, missing, moduleTypes } from './sound-filters.mjs';

// How long the microphone listens to the room and then to the person, in seconds.
export const QUIET_SECONDS = 3;
export const SPEECH_SECONDS = 8;

// `types`: the filters behind a slider; one that can run is enough. A slider goes from 0 (off) to 100,
// the tone from -100 (warm) to 100 (bright) around the clear voice preset.
export const parts = Object.freeze([
  { key: 'noise', label: 'Remove noise and clicks', low: 'Off', high: 'More', types: ['noise', 'deep'], min: 0,
    help: 'Fans, keyboards, mouse clicks and the street.' },
  { key: 'loudness', label: 'Even loudness', low: 'Natural', high: 'Steady', types: ['autogain', 'compressor'], min: 0,
    help: 'Raises a quiet voice and holds back a loud one, so everyone hears you the same.' },
  { key: 'tone', label: 'Tone', low: 'Warm', high: 'Bright', types: ['eq'], min: -100,
    help: 'Warm has more depth, bright is easier to understand.' },
  { key: 'sharpness', label: 'Soften sharp “s”', low: 'Off', high: 'More', types: ['deesser'], min: 0, help: '' },
  { key: 'pauses', label: 'Quiet between words', low: 'Off', high: 'Silent', types: ['gate'], min: 0,
    help: 'Closes the microphone while you do not speak. Too much cuts off quiet words.' },
]);
export const PART_MAX = 100;
export const PART_STEP = 5;

// The order a sound engineer would use: clean first, then even out, then protect.
const order = ['noise', 'deep', 'gate', 'eq', 'autogain', 'compressor', 'deesser', 'limiter'];
const clear = eqPresets.find(preset => preset.id === 'voice').gains;
// What the tone slider adds at its bright end, and takes away at its warm end.
const tilt = [0, -2, -4, -4, -2, 0, 2, 4, 5, 4];

const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
const step = value => Math.round(value / PART_STEP) * PART_STEP;
const tidy = value => Number(value.toFixed(2));
const find = (chain, type) => chain.modules.find(module => module.type === type) || null;
const runs = module => (module && module.on ? module : null);
const partOf = key => parts.find(part => part.key === key);

// DeepFilterNet stays the chosen noise remover while the slider is at zero.
export const usesDeep = chain => !!find(chain, 'deep') && (!!runs(find(chain, 'deep')) || !runs(find(chain, 'noise')));
// Whether a slider can do anything on this computer.
export const partWorks = (key, capabilities) => partOf(key).types.some(type => missing(type, capabilities) === '');

export function toneGains(value) {
  return clear.map((gain, index) => tidy(clamp(gain + tilt[index] * value / 100, -12, 12)));
}
// The tone slider that fits these bands best, and whether they are its own.
function readTone(gains) {
  let along = 0, length = 0;
  tilt.forEach((slope, index) => { along += (gains[index] - clear[index]) * slope; length += slope * slope; });
  const value = clamp(along / length * 100, -100, 100);
  return { value: step(value), own: toneGains(value).some((gain, index) => Math.abs(gain - gains[index]) > 0.1) };
}

// Where a slider stands: { value, on, own }. `own` says the filters hold settings the slider cannot make.
export function readPart(chain, key) {
  const off = { value: 0, on: false, own: false };
  const at = (value, on = true) => ({ value: step(clamp(value, PART_STEP, PART_MAX)), on, own: false });
  switch (key) {
    case 'noise': {
      const deep = runs(find(chain, 'deep')), noise = runs(find(chain, 'noise'));
      return deep ? at(deep.values.limit) : noise ? at(noise.values.strictness / 0.8) : off;
    }
    case 'loudness': {
      const gain = runs(find(chain, 'autogain')), compressor = runs(find(chain, 'compressor'));
      return gain ? at(gain.values.boost / 0.3) : compressor ? at((compressor.values.ratio - 1) / 0.05) : off;
    }
    case 'tone': {
      const eq = runs(find(chain, 'eq'));
      if (!eq) return off;
      return Object.assign({ on: true }, readTone(eq.gains));
    }
    case 'sharpness': { const module = runs(find(chain, 'deesser')); return module ? at((-18 - module.values.threshold) / 0.22) : off; }
    case 'pauses': { const module = runs(find(chain, 'gate')); return module ? at((module.values.open + 60) / 0.35) : off; }
  }
  return off;
}

// The chain with one filter switched on and holding `change`, added at its place when it was not there.
function withFilter(chain, type, values, fresh = {}, extra = {}) {
  let next = chain, module = find(chain, type);
  if (!module) {
    next = addModule(chain, type);
    module = next.modules.find(item => !chain.modules.includes(item));
    // A full chain takes nothing more.
    if (!module) return chain;
    const others = next.modules.filter(item => item !== module);
    const after = others.findIndex(item => order.indexOf(item.type) > order.indexOf(type));
    others.splice(after < 0 ? others.length : after, 0, module);
    next = Object.assign({}, next, { on: chain.on, modules: others });
    values = Object.assign({}, fresh, values);
  }
  return changeModule(next, module.id, Object.assign({ on: true, values: Object.assign({}, module.values, values) }, extra));
}
function without(chain, type) {
  return Object.assign({}, chain, { modules: chain.modules.map(module => (module.type === type && module.on ? Object.assign({}, module, { on: false }) : module)) });
}

// The chain after a slider moved. Filters that cannot run here are left alone.
export function setPart(chain, key, value, capabilities) {
  const part = partOf(key);
  const amount = clamp(step(value), part.min, PART_MAX);
  const can = type => missing(type, capabilities) === '';
  if (amount === 0 && key !== 'tone') return part.types.reduce(without, chain);
  switch (key) {
    case 'noise':
      if (usesDeep(chain)) return withFilter(chain, 'deep', { limit: amount });
      return can('noise') ? withFilter(chain, 'noise', { strictness: tidy(amount * 0.8) }) : chain;
    case 'loudness': {
      let next = chain;
      if (can('autogain')) next = withFilter(next, 'autogain', { boost: tidy(amount * 0.3) });
      if (can('compressor')) next = withFilter(next, 'compressor', { ratio: tidy(1 + amount * 0.05) }, { makeup: can('autogain') ? 2 : 6 });
      // Louder words must not clip.
      return can('limiter') && !find(next, 'limiter') ? withFilter(next, 'limiter', {}) : next;
    }
    case 'tone': return withFilter(chain, 'eq', {}, {}, { gains: toneGains(amount) });
    case 'sharpness': return can('deesser') ? withFilter(chain, 'deesser', { threshold: tidy(-18 - amount * 0.22) }) : chain;
    case 'pauses': return can('gate') ? withFilter(chain, 'gate', { open: tidy(-60 + amount * 0.35) }) : chain;
  }
  return chain;
}

// Changes the noise remover and keeps the slider where it is. DeepFilterNet is never chosen by itself.
export function setDeep(chain, on, capabilities) {
  const amount = readPart(chain, 'noise').value || 50;
  if (!on) return setPart(Object.assign({}, chain, { modules: chain.modules.filter(module => module.type !== 'deep') }), 'noise', amount, capabilities);
  if (missing('deep', capabilities) !== '') return chain;
  return withFilter(without(chain, 'noise'), 'deep', { limit: amount });
}

// What the microphone's switch starts with when no filter was set up yet.
export function startChain(chain, capabilities) {
  let next = chain;
  for (const [key, value] of [['noise', 50], ['loudness', 50], ['tone', 0], ['sharpness', 30]]) next = setPart(next, key, value, capabilities);
  return Object.assign({}, next, { on: true });
}

// The slider positions a measured voice needs (tools/pentad_sound.py sample): levels in dB.
export function tunedParts(measured) {
  const distance = measured.speech - measured.noise;
  // An even voice is loud enough at -20; a quiet one needs that much more, and some room for its softest words.
  const lift = -20 - measured.speech;
  return {
    noise: step(clamp(115 - 1.7 * distance, 20, 100)),
    loudness: step(clamp((lift + 4) / 0.3, 50, 100)),
    // Usual voices measure -12.5 and -6.5 here.
    tone: step(clamp((-12.5 - measured.bright) * 8, -50, 50)),
    sharpness: step(clamp(30 + (measured.sharp + 6.5) * 8, 0, 80)),
    // Only a noisy room needs closing, below the quietest words.
    pauses: distance < 30 ? step(clamp((measured.soft - 10 + 60) / 0.35, PART_STEP, 100)) : 0,
  };
}

// The microphone's chain set up for a measured voice. Filters the person added themselves stay.
export function tunedChain(chain, measured, capabilities) {
  const amounts = tunedParts(measured);
  let next = chain;
  for (const part of parts) next = setPart(next, part.key, amounts[part.key], capabilities);
  const gain = find(next, 'autogain');
  // Below this the loudness stays as it is, so the room between words is not raised.
  if (gain) next = changeModule(next, gain.id, { values: Object.assign({}, gain.values, { floor: Math.round(clamp(measured.speech - 20, -72, -36)) }) });
  return Object.assign({}, next, { on: true });
}

// The packages the sliders still need: [{ name, labels }]. DeepFilterNet has a row of its own.
export function missingForParts(capabilities) {
  const found = [];
  for (const part of parts) for (const type of part.types) {
    const name = type === 'deep' ? '' : missing(type, capabilities);
    if (!name) continue;
    const known = found.find(item => item.name === name);
    const label = moduleTypes[type].label;
    if (known) known.labels.push(label);
    else found.push({ name, labels: [label] });
  }
  return found;
}

export function sampleError(reason) {
  switch (reason) {
    case 'silent': return 'Could not hear a voice. Check that the right microphone is chosen and not muted.';
    case 'missing-pipewire': return 'Recording a sample needs PipeWire.';
    default: return 'Could not record a sample.';
  }
}
