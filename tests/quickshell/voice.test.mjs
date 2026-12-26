import test from 'node:test';
import assert from 'node:assert/strict';
import * as F from '../../quickshell/logic/sound-filters.mjs';
import * as V from '../../quickshell/logic/voice.mjs';

const probe = libraries => F.parseProbe({ ok: true, pipewire: true, version: [1, 6], live: true, sample: true, libraries });
const all = probe({ rnnoise: true, sc4: true, sc4m: true, gate: true, deepfilter: true, lsp: true });
const bare = probe({});
const empty = { on: false, modules: [] };
const active = chain => chain.modules.filter(module => module.on).map(module => module.type);
const usual = { noise: -65, speech: -24, soft: -34, peak: -8, bright: -12.5, sharp: -6.5 };

test('a slider reads back where it was put', () => {
  for (const part of V.parts) {
    for (let value = part.min; value <= V.PART_MAX; value += V.PART_STEP) {
      const reading = V.readPart(V.setPart(empty, part.key, value, all), part.key);
      assert.equal(reading.value, value, `${part.key} ${value}`);
      assert.equal(reading.own, false);
    }
  }
  const deep = V.setDeep(empty, true, all);
  for (let value = V.PART_STEP; value <= V.PART_MAX; value += V.PART_STEP) assert.equal(V.readPart(V.setPart(deep, 'noise', value, all), 'noise').value, value);
});

test('every slider position survives saving', () => {
  for (const part of V.parts) for (const value of [part.min, 5, 35, 100]) {
    const chain = V.setPart(V.startChain(empty, all), part.key, value, all);
    assert.deepEqual(F.parseSound({ mic: chain }).mic, chain, `${part.key} ${value}`);
  }
});

test('filters join in the order a sound engineer would use, whatever moves first', () => {
  let chain = empty;
  for (const key of ['pauses', 'sharpness', 'tone', 'loudness', 'noise']) chain = V.setPart(chain, key, 50, all);
  assert.deepEqual(chain.modules.map(module => module.type), ['noise', 'gate', 'eq', 'autogain', 'compressor', 'deesser', 'limiter']);
  assert.equal(new Set(chain.modules.map(module => module.id)).size, chain.modules.length);
});

test('zero switches a filter off and keeps the values the person set', () => {
  let chain = F.addModule(empty, 'gate');
  chain = F.setValue(chain, chain.modules[0].id, 'release', 700);
  chain = V.setPart(chain, 'pauses', 0, all);
  assert.deepEqual(active(chain), []);
  chain = V.setPart(chain, 'pauses', 40, all);
  assert.deepEqual(active(chain), ['gate']);
  assert.equal(chain.modules[0].values.release, 700);
});

test('DeepFilterNet runs only when a person chooses it', () => {
  assert.equal(active(V.startChain(empty, all)).includes('deep'), false);
  assert.equal(active(V.tunedChain(empty, usual, all)).includes('deep'), false);
  assert.equal(active(V.tunedChain(empty, usual, probe({ deepfilter: true }))).includes('deep'), false, 'not even as the only noise remover');
  const before = V.setPart(empty, 'noise', 70, all);
  const chosen = V.setDeep(before, true, all);
  assert.deepEqual([V.usesDeep(before), V.usesDeep(chosen)], [false, true]);
  assert.deepEqual(active(chosen), ['deep']);
  assert.equal(V.readPart(chosen, 'noise').value, 70, 'the slider stays');
  assert.equal(V.usesDeep(V.setPart(chosen, 'noise', 0, all)), true, 'the choice outlives a slider at zero');
  assert.deepEqual(active(V.tunedChain(chosen, usual, all)).slice(0, 1), ['deep'], 'tuning keeps the choice');
  const back = V.setDeep(chosen, false, all);
  assert.deepEqual(active(back), ['noise']);
  assert.equal(V.readPart(back, 'noise').value, 70);
  assert.equal(V.setDeep(before, true, bare), before, 'nothing happens without its package');
});

test('a curve drawn by hand is not claimed by the tone slider', () => {
  let chain = V.setPart(empty, 'tone', 0, all);
  assert.deepEqual(chain.modules[0].gains, F.eqPresets.find(preset => preset.id === 'voice').gains);
  chain = F.changeModule(chain, chain.modules[0].id, { gains: [6, 6, 0, 0, 0, 0, 0, 0, 0, 6] });
  assert.equal(V.readPart(chain, 'tone').own, true);
});

test('tuning follows the voice and the room', () => {
  const plain = V.tunedParts(usual);
  assert.equal(plain.tone, 0);
  assert.equal(plain.pauses, 0, 'a quiet room needs no gate');
  const quiet = V.tunedParts({ ...usual, speech: -44, soft: -54, noise: -80 });
  assert.ok(quiet.loudness > plain.loudness, 'a quiet voice is raised');
  const noisy = V.tunedParts({ ...usual, noise: -40 });
  assert.ok(noisy.noise > plain.noise && noisy.pauses > 0, 'a noisy room is cleaned more');
  assert.ok(V.tunedParts({ ...usual, bright: -18 }).tone > 0, 'a dull voice gets brighter');
  assert.ok(V.tunedParts({ ...usual, sharp: -2 }).sharpness > plain.sharpness);
  for (const extreme of [-100, 0]) for (const part of V.parts) {
    const value = V.tunedParts({ noise: extreme, speech: extreme, soft: extreme, peak: 0, bright: extreme, sharp: extreme })[part.key];
    assert.ok(value >= part.min && value <= V.PART_MAX && value % V.PART_STEP === 0, `${part.key} ${value}`);
  }
});

test('tuning switches the filters on and keeps the ones a person added', () => {
  const added = F.addModule(empty, 'gain');
  const chain = V.tunedChain(added, usual, all);
  assert.equal(chain.on, true);
  assert.ok(active(chain).includes('gain'));
  assert.equal(chain.modules.find(module => module.type === 'autogain').values.floor, -44, 'the room between words is not raised');
});

test('sliders work with what is installed and name what is not', () => {
  assert.deepEqual(active(V.startChain(empty, bare)), ['eq']);
  assert.deepEqual(V.parts.filter(part => V.partWorks(part.key, bare)).map(part => part.key), ['tone']);
  assert.deepEqual(V.missingForParts(bare).map(item => item.name), ['noise-suppression-for-voice', 'lsp-plugins-ladspa', 'swh-plugins']);
  assert.deepEqual(V.missingForParts(all), []);
  const swh = probe({ sc4: true, sc4m: true, gate: true });
  assert.deepEqual(active(V.setPart(empty, 'loudness', 50, swh)), ['compressor', 'limiter']);
  assert.equal(V.readPart(V.setPart(empty, 'loudness', 50, swh), 'loudness').value, 50);
});
