import assert from 'node:assert/strict';
import test from 'node:test';
import * as Filters from '../../quickshell/logic/sound-filters.mjs';
import * as Rules from '../../quickshell/logic/sound-profiles.mjs';

const presets = Filters.eqPresets.map(preset => preset.id);
const make = change => Rules.parseProfiles(change, presets);
const speakers = 'alsa_output.speakers', headset = 'alsa_output.headset';
const at = (output, speakerVolume = 0.4, headsetVolume = 0.8) => ({ output, volumes: { [speakers]: speakerVolume, [headset]: headsetVolume } });
// Carries a plan's steps out on a pretend computer.
function run(plan, now) {
  const next = { output: now.output, volumes: { ...now.volumes } };
  for (const step of plan.steps) {
    if (step.kind === 'output') next.output = step.name;
    else next.volumes[next.output] = step.value;
  }
  return next;
}

test('profiles change nothing until set, and bad values fall back alone', () => {
  const empty = make(undefined);
  assert.equal(empty.auto, true);
  assert.ok(Rules.profileKinds.every(kind => !Rules.changesSomething(empty[kind])));
  assert.deepEqual(make({ auto: false, game: { output: headset, outputLabel: 'Headset', preset: 'nope', volume: 7 } }).game,
    { output: headset, outputLabel: 'Headset', preset: '', volume: -1 });
  assert.deepEqual(Filters.parseSound({}).profiles, empty);
});

test('a call is a voice app or a browser at the microphone, not a recorder', () => {
  assert.ok(Rules.inCall([{ key: 'discord' }]));
  assert.ok(Rules.inCall([{ key: 'obs' }, { key: 'firefox' }]));
  assert.ok(!Rules.inCall([{ key: 'obs' }, { key: 'audacity' }]));
  assert.ok(!Rules.inCall(undefined));
});

test('a call outweighs a game, and the switch stops both', () => {
  const both = make({ game: { volume: 0.5 }, call: { volume: 0.7 } });
  assert.equal(Rules.detectedProfile(both, true, true), 'call');
  assert.equal(Rules.detectedProfile(both, true, false), 'game');
  assert.equal(Rules.detectedProfile(make({ game: { volume: 0.5 } }), true, true), 'game');
  assert.equal(Rules.detectedProfile({ ...both, auto: false }, true, true), '');
});

test('a chosen profile holds until something new starts, and returns after it', () => {
  const all = make({ music: { volume: 0.3 }, game: { volume: 0.5 }, call: { volume: 0.7 } });
  assert.equal(Rules.activeProfile(all, 'game', 'music', 'game'), 'music');
  assert.equal(Rules.activeProfile(all, 'call', 'music', 'game'), 'call');
  assert.equal(Rules.activeProfile(all, '', 'music', ''), 'music');
  assert.equal(Rules.activeProfile(all, 'game', '', 'game'), 'game');
  assert.equal(Rules.activeProfile(make({}), '', 'music', ''), '');
});

test('a profile moves output and volume and gives both back', () => {
  const before = at(speakers);
  const start = Rules.planProfile(null, 'game', make({ game: { output: headset, volume: 0.5 } }).game, before);
  assert.deepEqual(start.steps, [{ kind: 'output', name: headset }, { kind: 'volume', value: 0.5 }]);
  const during = run(start, before);
  const end = Rules.planProfile(start.held, '', null, during);
  assert.deepEqual(run(end, during), before);
  assert.equal(end.held, null);
});

test('from a game into a call and back, the first sound returns', () => {
  const all = make({ game: { output: headset, volume: 0.5 }, call: { volume: 0.7 } });
  let now = at(speakers), plan = Rules.planProfile(null, 'game', all.game, now);
  now = run(plan, now);
  plan = Rules.planProfile(plan.held, 'call', all.call, now);
  now = run(plan, now);
  assert.deepEqual(now, at(speakers, 0.7, 0.8));
  plan = Rules.planProfile(plan.held, 'game', all.game, now);
  now = run(plan, now);
  assert.deepEqual(now, at(headset, 0.4, 0.5));
  plan = Rules.planProfile(plan.held, '', null, now);
  assert.deepEqual(run(plan, now), at(speakers));
});

test('what the person changed meanwhile stays', () => {
  const start = Rules.planProfile(null, 'game', make({ game: { output: headset, volume: 0.5 } }).game, at(speakers));
  assert.deepEqual(Rules.planProfile(start.held, '', null, at(speakers, 0.4, 0.5)).steps, []);
  const louder = Rules.planProfile(start.held, '', null, at(headset, 0.4, 0.9));
  assert.deepEqual(louder.steps, [{ kind: 'output', name: speakers }]);
});

test('an absent device is skipped, and planning twice changes nothing', () => {
  const profile = make({ call: { output: 'bluez_output.away', volume: 0.6 } }).call;
  const first = Rules.planProfile(null, 'call', profile, at(speakers));
  assert.deepEqual(first.steps, [{ kind: 'volume', value: 0.6 }]);
  const again = Rules.planProfile(first.held, 'call', profile, at(speakers, 0.6));
  assert.deepEqual(again, { steps: [], held: first.held });
});

test('the equalizer of a profile leaves the saved chain alone', () => {
  let document = Filters.parseSound({ outputs: { [speakers]: { on: true, modules: [{ type: 'gain' }, { type: 'eq', gains: Array(10).fill(3) }] } } });
  const saved = JSON.stringify(document);
  const playing = Filters.chainOf(Filters.withEqualizer(document, speakers, 'bass'), speakers);
  assert.deepEqual(playing.modules.map(module => module.type), ['gain', 'eq']);
  assert.equal(Filters.eqPresetOf(playing.modules[1].gains), 'bass');
  assert.equal(JSON.stringify(document), saved);
  // Filters that are off stay off; only the equalizer plays.
  document = Filters.withChain(document, speakers, { ...Filters.chainOf(document, speakers), on: false });
  const alone = Filters.chainOf(Filters.withEqualizer(document, speakers, 'bass'), speakers);
  assert.deepEqual([alone.on, alone.modules.map(module => module.type)], [true, ['eq']]);
  assert.equal(Filters.withEqualizer(document, headset, 'flat'), document);
  assert.equal(Filters.withEqualizer(document, headset, ''), document);
});

test('a summary names what a profile changes', () => {
  const profiles = make({ game: { output: headset, outputLabel: 'Headset', preset: 'steps', volume: 0.6 } });
  assert.equal(Rules.profileSummary(profiles.game, Filters.eqPresets), 'Headset · Footsteps · 60%');
  assert.equal(Rules.profileSummary(profiles.music, Filters.eqPresets), 'Changes nothing yet');
});
