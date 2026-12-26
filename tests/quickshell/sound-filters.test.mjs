import test from 'node:test';
import assert from 'node:assert/strict';
import * as F from '../../quickshell/logic/sound-filters.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import { profileDefaults } from '../../quickshell/logic/sound-profiles.mjs';
import { qualityDefaults } from '../../quickshell/logic/signal-path.mjs';

const all = F.parseProbe({ ok: true, pipewire: true, version: [1, 4], live: true, sample: true,
  libraries: { rnnoise: true, sc4: true, sc4m: true, gate: true, deepfilter: true, lsp: true } });
const bare = F.parseProbe({ ok: true, pipewire: true, version: [1, 4], live: true, libraries: {} });
const empty = { on: false, modules: [] };
const build = (...modules) => modules.reduce((chain, [type, extra]) => F.addModule(chain, type, extra), empty);
const preset = { name: 'Model', source: 'lab', preamp: -4, bands: [{ type: 'LSC', freq: 105, gain: 6, q: 0.7 }, { type: 'PK', freq: 3000, gain: -3, q: 2 }] };
const effect = { library: 'karaoke_1409', label: 'karaoke', name: 'Karaoke', maker: 'x', inputs: ['Left in', 'Right in'], outputs: ['Left out', 'Right out'],
  controls: [{ name: 'Vocal volume (dB)', min: -70, max: 0, default: 0 }] };

test('a missing document has every filter off and starts nothing', () => {
  const { ok, value } = parseDocument('sound', '{}');
  assert.equal(ok, true);
  assert.deepEqual(value, { schemaVersion: 1, mic: { on: false, modules: [] }, outputs: {}, profiles: profileDefaults, quality: qualityDefaults });
  assert.equal(F.anyOn(value), false);
  assert.deepEqual(F.runningChains(value, ['speakers'], all), []);
});

test('one bad value falls back alone and keeps the rest of the chain', () => {
  const doc = F.parseSound({ mic: { on: true, modules: [{ type: 'gate', values: { open: 'loud', hold: 1e9 } }, { type: 'magic' }, { type: 'headphones' }, null,
    { type: 'eq', gains: [40, 'x'] }] },
  outputs: { speakers: { on: true, modules: [{ type: 'plugin', effect: { library: '../../evil', label: 'x', inputs: ['a'], outputs: ['b'] } }] },
    'pentad.fx.mic': { on: true, modules: [{ type: 'gain' }] } } });
  assert.deepEqual(doc.mic.modules.map(item => item.type), ['gate', 'eq'], 'unknown types and output-only types are dropped');
  assert.equal(doc.mic.modules[0].values.open, -36);
  assert.equal(doc.mic.modules[0].values.hold, 1000);
  assert.deepEqual(doc.mic.modules[1].gains.slice(0, 3), [12, 0, 0]);
  assert.deepEqual(doc.outputs.speakers.modules, [], 'a library is a bare file name');
  assert.deepEqual(Object.keys(doc.outputs), ['speakers'], 'a filter is not a device');
  assert.deepEqual(F.parseSound(doc), doc);
});

test('editing keeps ids, the order and a limiter at the end', () => {
  let chain = build(['limiter'], ['gain'], ['eq']);
  assert.equal(chain.on, true);
  assert.deepEqual(chain.modules.map(item => item.type), ['gain', 'eq', 'limiter']);
  assert.equal(new Set(chain.modules.map(item => item.id)).size, 3);
  const id = chain.modules[1].id;
  chain = F.moveModule(chain, id, 0);
  assert.deepEqual(chain.modules.map(item => item.type), ['eq', 'gain', 'limiter']);
  assert.equal(chain.modules[0].id, id);
  assert.equal(F.moveModule(chain, 'm99', 0), chain);
  for (const item of chain.modules) chain = F.removeModule(chain, item.id);
  assert.deepEqual(chain, { on: false, modules: [] }, 'the last filter takes the switch with it');
  const once = build(['headphones', { preset }]);
  assert.equal(F.canAdd(once, 'headphones'), false);
  assert.equal(F.addModule(once, 'headphones'), once);
});

test('a device keeps its own chain and its name', () => {
  let doc = F.withChain(F.parseSound({}), 'speakers', build(['gain']), 'Desk speakers');
  doc = F.withChain(doc, 'headset', build(['eq']), 'Headset');
  doc = F.withChain(doc, 'speakers', F.setValue(F.chainOf(doc, 'speakers'), 'm1', 'gain', -9));
  assert.equal(doc.outputs.speakers.label, 'Desk speakers');
  assert.equal(doc.outputs.speakers.modules[0].values.gain, -9);
  assert.deepEqual(F.runningChains(doc, ['headset'], all).map(item => item.target), ['headset'], 'only connected devices run');
  assert.notEqual(F.chainId('speakers'), F.chainId('headset'));
  assert.deepEqual(F.chainOf(doc, 'constructor'), { on: false, modules: [] });
});

test('filters without their package are left out and named once per package', () => {
  assert.deepEqual(F.missingPackages('mic', bare), [
    { name: 'noise-suppression-for-voice', types: ['noise'] }, { name: 'deepfilternet-ladspa', types: ['deep'] },
    { name: 'swh-plugins', types: ['gate', 'compressor', 'limiter'] }, { name: 'lsp-plugins-ladspa', types: ['autogain', 'deesser'] }]);
  assert.deepEqual(F.missingPackages('mic', all), []);
  assert.deepEqual(F.missingPackages('mic', F.parseProbe(null)), [], 'nothing is claimed before the look');
  const doc = F.withChain(F.parseSound({}), 'mic', build(['gate'], ['gain']));
  assert.deepEqual(F.runningChains(doc, [], bare)[0].graph.nodes.map(node => node.label), ['linear']);
});

test('the recorded sample plays through a chain of its own', () => {
  const doc = F.withChain(F.parseSound({}), 'mic', build(['deep'], ['autogain'], ['deesser'], ['gain']));
  assert.deepEqual(F.runningChains(doc, [], all).map(item => item.id), ['mic']);
  assert.deepEqual(F.runningChains(doc, [], all, 'record'), [], 'a recording hears the bare microphone');
  assert.deepEqual(F.runningChains(doc, [], all, 'filtered').map(item => item.id), ['sample', 'mic']);
  const off = F.withChain(doc, 'mic', Object.assign({}, doc.mic, { on: false }));
  const [chain, ...others] = F.runningChains(off, [], all, 'filtered');
  assert.equal(chain.id, 'sample', 'it can be heard before the filters are switched on');
  assert.equal(others.length, 0);
  const args = F.chainConfig(chain.target, chain.graph, 'x')['context.modules'].at(-1).args;
  assert.equal(args['capture.props']['media.class'], 'Audio/Sink');
  assert.equal(args['capture.props']['filter.smart'], undefined, 'apps never play into it');
  assert.equal(args['audio.channels'], 1);
  assert.equal(args['audio.rate'], 48000, 'DeepFilterNet works at one rate');
  assert.ok(F.isFilterNode(F.nodeName(F.SAMPLE_CHAIN)));
  assert.deepEqual(chain.graph.nodes.map(node => node.label.split('/').at(-1)), ['deep_filter_mono', 'autogain_mono', 'deesser_mono', 'linear']);
});

test('the graph runs mono filters once per channel and stereo ones once', () => {
  const graph = F.buildGraph(build(['gain'], ['plugin', { effect: Object.assign({}, effect, { controls: [{ ...effect.controls[0], value: -20 }] }) }]), 2, all);
  assert.deepEqual(graph.nodes.map(node => node.name), ['m1.0.0', 'm1.0.1', 'm2.0.0']);
  assert.deepEqual(graph.links, [{ output: 'm1.0.0:Out', input: 'm2.0.0:Left in' }, { output: 'm1.0.1:Out', input: 'm2.0.0:Right in' }]);
  assert.deepEqual(graph.inputs, ['m1.0.0:In', 'm1.0.1:In']);
  assert.deepEqual(graph.outputs, ['m2.0.0:Left out', 'm2.0.0:Right out']);
  assert.equal(graph.nodes[2].control['Vocal volume (dB)'], -20);
  assert.equal(F.buildGraph(build(['headphones']), 2, all), null, 'headphones without a model change nothing');
  assert.equal(F.buildGraph(Object.assign(build(['gain']), { on: false }), 2, all), null);
});

test('moving a value changes controls only; adding a filter changes the graph', () => {
  const chain = build(['gain'], ['eq']);
  const before = F.buildGraph(chain, 2, all);
  const louder = F.buildGraph(F.setValue(chain, 'm1', 'gain', -20), 2, all);
  assert.equal(F.graphKey(before), F.graphKey(louder));
  const changed = F.changedControls(F.graphControls(before), F.graphControls(louder));
  assert.deepEqual(changed, { 'm1.0.0:Mult': 0.1, 'm1.0.1:Mult': 0.1 });
  assert.notEqual(F.graphKey(before), F.graphKey(F.buildGraph(F.addModule(chain, 'gain'), 2, all)));
  assert.deepEqual(F.controlCommand('pentad.fx.mic', { 'a:Gain': -12, 'b:Q': 0.5 }),
    ['pw-cli', 'set-param', 'pentad.fx.mic', 'Props', '{"params":["a:Gain",-12.0,"b:Q",0.5]}'], 'PipeWire reads a whole number as an integer and ignores it');
});

test('an equalizer turns down by its highest point, so boosted music does not clip', () => {
  const boosted = build(['eq', { gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0] }]);
  const bands = F.bandsOf(boosted.modules[0]);
  const room = F.headroom(bands);
  assert.ok(room < -6 && room > -12, String(room));
  assert.ok(F.responseCurve(bands).every(point => point.gain + room <= 0.05));
  assert.ok(Math.abs(F.responseAt([{ type: 'PK', freq: 1000, gain: 6, q: 1 }], 1000) - 6) < 0.01);
  assert.ok(Math.abs(F.responseAt([{ type: 'LSC', freq: 100, gain: 6, q: 0.7 }], 10) - 6) < 0.1);
  assert.ok(Math.abs(F.responseAt([{ type: 'HSC', freq: 8000, gain: -5, q: 0.7 }], 21000) + 5) < 0.1);
  assert.equal(F.headroom(F.bandsOf(build(['eq']).modules[0])), 0);
  // Each band stands in the middle of its own column.
  F.EQ_FREQUENCIES.forEach((frequency, index) => assert.ok(Math.abs(F.frequencyAt((index + 0.5) / 10) / frequency - 1) < 0.03));
});

test('strength scales the headphone preset with its preamp', () => {
  const half = F.setValue(build(['headphones', { preset }]), 'm1', 'strength', 50);
  const graph = F.buildGraph(half, 2, all);
  assert.equal(graph.nodes[0].control.Mult, Math.round(F.toLinear(-2) * 1e6) / 1e6);
  assert.deepEqual(graph.nodes.filter(node => node.name.endsWith('.0')).slice(1).map(node => [node.label, node.control.Gain]), [['bq_lowshelf', 3], ['bq_peaking', -1.5]]);
});

test('a chain sits in front of its device; the microphone follows the default one', () => {
  const graph = F.buildGraph(build(['gain']), 2, all);
  const args = F.chainConfig('alsa_output.usb', graph, 'x')['context.modules'].pop().args;
  assert.deepEqual(args['capture.props']['filter.smart.target'], { 'node.name': 'alsa_output.usb' });
  assert.equal(args['capture.props']['media.class'], 'Audio/Sink');
  assert.equal(args['audio.rate'], undefined, 'the device keeps its sample rate');
  const mic = F.chainConfig('mic', F.buildGraph(build(['noise']), 1, all), 'x')['context.modules'].pop().args;
  assert.equal(mic['playback.props']['filter.smart.target'], undefined);
  assert.equal(mic['playback.props']['media.class'], 'Audio/Source');
  assert.equal(mic['audio.rate'], 48000);
  assert.ok(F.isFilterNode(mic['capture.props']['node.name']) && F.isFilterNode(mic['playback.props']['node.name']));
  assert.equal(mic['capture.props']['node.name'], F.streamNodeName(mic['playback.props']['node.name']));
});

test('effects match by every word and fit the side', () => {
  const mono = { name: 'Gate', maker: 'Steve', label: 'gate', inputs: ['a'], outputs: ['b'] };
  assert.deepEqual(F.matchEffects([effect, mono], '', 'mic'), [mono]);
  assert.deepEqual(F.matchEffects([effect, mono], 'kara', 'output'), [effect]);
  assert.deepEqual(F.matchEffects([effect, mono], 'steve gate', 'output'), [mono]);
  const chain = F.setControl(build(['plugin', { effect: F.parseSound({ outputs: { a: { modules: [{ type: 'plugin', effect }] } } }).outputs.a.modules[0].effect }]), 'm1', 'Vocal volume (dB)', -500);
  assert.equal(chain.modules[0].effect.controls[0].value, -70);
});

test('values read the way people write them', () => {
  const gain = F.moduleTypes.gain.params[0];
  assert.equal(F.valueText(gain, 6), '+6 dB');
  assert.equal(F.valueText(gain, -6), '\u22126 dB');
  assert.equal(F.valueText(F.moduleTypes.limiter.params[0], -3), '\u22123 dB');
  assert.equal(F.valueText(F.moduleTypes.compressor.params[1], 4), '4:1');
  assert.equal(F.eqPresetOf([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), 'flat');
  assert.equal(F.eqPresetOf([1, 0, 0, 0, 0, 0, 0, 0, 0, 0]), '');
  assert.equal(F.meterShare(0), 0);
  assert.equal(F.meterShare(1), 1);
  assert.ok(Math.abs(F.meterShare(0.0316) - 0.5) < 0.01);
});
