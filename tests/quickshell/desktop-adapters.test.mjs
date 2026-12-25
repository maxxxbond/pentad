// Exercise the service callbacks, not a reimplementation. No Qt session, workers or live devices.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Rules from '../../quickshell/logic/quick-settings.mjs';
import * as LiveLists from '../../quickshell/logic/live-lists.mjs';
import * as NetworkLogic from '../../quickshell/logic/network.mjs';
import * as AudioLogic from '../../quickshell/logic/audio.mjs';
import * as SoundMix from '../../quickshell/logic/sound-mix.mjs';
import * as SoundFilters from '../../quickshell/logic/sound-filters.mjs';

function service(name, properties) {
  const source = readFileSync(new URL('../../quickshell/services/' + name + '.qml', import.meta.url), 'utf8');
  const functions = source.match(/^    function \w+\(.*?\{(?:[^\n]*\}$|[\s\S]*?^    \}$)/gm);
  const queued = [], results = [];
  const ctx = vm.createContext({
    preview: false, safeMode: false, operation: null, serial: 0, results, source,
    Qt: { callLater(callback) { queued.push(callback); } },
    flush() { while (queued.length) queued.shift()(); },
    commandFinished(id, result) { results.push([id, result.ok, result.reason]); },
    ...properties,
  });
  ctx.root = ctx;
  vm.runInContext(functions.join('\n'), ctx, { timeout: 1000 });
  return ctx;
}

const timer = () => ({ stop() {}, restart() {}, destroy() {} });
const worker = (_, options) => ({
  ...options, deadline: timer(), startDeadline: timer(), commandDeadline: timer(), retry: timer(),
  outputText: '', startedOnce: true, destroy() {}, signal() {},
});
const profile = { uuid: 'work', name: 'Work', active: true };
const tailscale = { uuid: 'tailscale', kind: 'tailscale', name: 'Tailscale', active: true };

function quick() {
  const ctx = service('QuickSettings', {
    Rules, LiveLists, process: null, jobs: [], generation: 0, missingTools: {}, airplane: false, restoreRadios: null, commandWorker: { createObject: worker },
    bluetoothDeadline: timer(), pairDeadline: timer(), bluetoothDeviceTarget: null,
    vpnAvailable: true, vpnProfiles: [profile, tailscale], adapter: { enabled: true, devices: { values: [] } },
  });
  ctx.reply = (output, ok = true) => {
    ctx.process.outputText = output;
    ctx.finishCommand(ctx.process, ok, ok ? '' : 'unavailable');
  };
  return ctx;
}

test('VPN verification distinguishes an unreadable active list from a confirmed empty one', () => {
  for (const ok of [false, true]) {
    const ctx = quick();
    const id = ctx.toggleVpn('work');
    ctx.reply('');
    ctx.reply('', ok);
    assert.deepEqual(ctx.results.map(([key, status]) => [key, status]), [[id, ok]]);
    const work = ctx.vpnProfiles.find(item => item.uuid === 'work');
    assert.equal(work && work.active, ok ? false : undefined, 'unknown is neither active nor disconnected');
    assert.equal(ctx.vpnProfiles.find(item => item.kind === 'tailscale').active, true, 'nmcli cannot report Tailscale');
  }
});

test('a refresh leaves out a program that is not installed until its rest is over', () => {
  const ctx = quick();
  const started = [];
  const create = ctx.commandWorker.createObject;
  ctx.commandWorker = { createObject(parent, options) { started.push(options.argv[0]); return create(parent, options); } };
  ctx.refresh();
  // nmcli is not installed: its three probes fail to start. The others answer.
  while (ctx.process) {
    const missing = ctx.process.argv[0] === 'nmcli';
    ctx.process.startedOnce = !missing;
    ctx.reply('', !missing);
  }
  assert.deepEqual(started, ['nmcli', 'hyprctl', 'hyprctl', 'tailscale'], 'the second and third nmcli probes of the same refresh already rest');
  assert.deepEqual(Object.keys(ctx.missingTools), ['nmcli']);
  started.length = 0;
  ctx.refresh();
  while (ctx.process) ctx.reply('');
  assert.deepEqual(started, ['hyprctl', 'hyprctl', 'tailscale']);
  ctx.missingTools = { nmcli: Date.now() - Rules.MISSING_TOOL_REST_MS - 1 };
  started.length = 0;
  ctx.refresh();
  while (ctx.process) ctx.reply('');
  assert.equal(started.filter(name => name === 'nmcli').length, 3, 'tried again after the rest, and found');
  assert.deepEqual(Object.keys(ctx.missingTools), [], 'a program that starts is no longer held back');
});

test('a partial VPN refresh does not present unverified profiles as disconnected', () => {
  const ctx = quick();
  ctx.refresh();
  ctx.reply('work:vpn:Work');
  ctx.reply('', false);
  for (const line of ['enabled:disabled', '4000', 'false', '{"BackendState":"Running"}']) ctx.reply(line);
  assert.deepEqual(Array.from(ctx.vpnProfiles, p => p.uuid), ['tailscale']);
  assert.equal(ctx.airplaneKnown, true);
});

test('a missing verification worker releases the active job and allows the next one', () => {
  for (const kind of ['vpn', 'tailscale', 'airplane']) {
    const ctx = quick();
    ctx.radioState = { wifi: true, wwan: false };
    ctx.adapter = null;
    const id = kind === 'airplane' ? ctx.toggleAirplane() : ctx.toggleVpn(kind === 'vpn' ? 'work' : kind);
    ctx.tailscaleFallbackRequested = () => {};
    ctx.commandWorker.createObject = () => null;
    ctx.reply('');
    assert.deepEqual(ctx.results, [[id, false, 'unavailable']]);
    assert.equal(ctx.operation, null);
    assert.equal(ctx.jobs.length, 0);
    ctx.commandWorker.createObject = worker;
    assert.ok(ctx.toggleVpn(kind === 'tailscale' ? 'work' : 'tailscale'));
    assert.ok(ctx.process);
  }
});

test('forgetting a Bluetooth device waits for unpair/removal and ignores an unrelated change', () => {
  for (const change of ['unpair', 'remove']) {
    const ctx = quick();
    const device = { address: 'id', paired: true, forget() {} };
    ctx.adapter.devices.values = [device];
    const id = ctx.forgetBluetoothDevice('id');
    ctx.flush();
    assert.equal(ctx.results.length, 0);
    ctx.adapter.devices.values.push({ address: 'another', paired: false });
    ctx.checkBluetoothForget();
    assert.equal(ctx.results.length, 0);
    if (change === 'unpair') device.paired = false;
    else ctx.adapter.devices.values.shift();
    ctx.checkBluetoothForget();
    ctx.checkBluetoothForget();
    assert.deepEqual(ctx.results, [[id, true, 'ok']]);
  }
});

function settings() {
  const calls = [];
  const ctx = service('NetworkSettings', {
    details: {}, detailReads: {}, reading: false, readAgain: false,
    backendOverride(payload, done) { calls.push({ ...payload, done }); },
  });
  ctx.calls = (op, uuid) => calls.filter(row => row.operation === op && row.uuid === uuid);
  return ctx;
}

test('connection details coalesce by UUID and a pre-save reply cannot overwrite readback', () => {
  const ctx = settings();
  ctx.loadDetails('a');
  ctx.loadDetails('b');
  ctx.loadDetails('a');
  ctx.update('a', { metered: true });
  ctx.calls('update', 'a')[0].done({ ok: true });
  assert.equal(ctx.calls('details', 'a').length, 1);
  ctx.calls('details', 'b')[0].done({ ok: true, name: 'B' });
  ctx.calls('details', 'a')[0].done({ ok: true, metered: false });
  assert.equal(ctx.details.a, undefined);
  assert.equal(ctx.calls('details', 'a').length, 2);
  ctx.calls('details', 'a')[1].done({ ok: true, metered: true });
  assert.equal(ctx.details.a.metered, true);
  assert.equal(ctx.details.b.name, 'B');
});

test('forget retires a pending detail request even if its UUID is reused', () => {
  const ctx = settings();
  ctx.details.a = { ok: true };
  ctx.loadDetails('a');
  ctx.forget('a');
  ctx.calls('forget', 'a')[0].done({ ok: true });
  assert.equal(ctx.details.a, undefined);
  assert.equal(ctx.calls('details', 'a').length, 1);
  ctx.loadDetails('a');
  ctx.calls('details', 'a')[1].done({ ok: true, name: 'New' });
  ctx.calls('details', 'a')[0].done({ ok: true, name: 'Old' });
  assert.equal(ctx.details.a.name, 'New');
});

test('Wi-Fi scan reports actual state even if stopped or removed before confirmation', () => {
  for (const event of ['started', 'stopped', 'removed', 'refused']) {
    const device = { type: 1, name: 'wlan0', scannerEnabled: false };
    const ctx = service('Network', {
      NetworkLogic, DeviceType: { Wifi: 1 }, backendReady: true, actualWifiEnabled: true,
      nativeBackend: { devices: { values: [device] } }, deadline: timer(), nextRequestId: 1,
    });
    const id = ctx.scan('wlan0');
    if (event === 'stopped') ctx.stopScan('wlan0');
    if (event === 'removed') ctx.nativeBackend.devices.values = [];
    if (event === 'refused') device.scannerEnabled = false;
    ctx.flush();
    assert.deepEqual(ctx.results.filter(([key]) => key === id).map(([,ok]) => ok), [event === 'started'], event);
    assert.equal(ctx.operation, null);
  }
});

function audio() {
  const input = { id: 5, name: 'mic', isSink: false, ready: true, audio: { volume: 0.9, muted: true } };
  const output = { id: 7, name: 'speakers', isSink: true, ready: true, audio: { volume: 0.5, muted: false } };
  const stream = { ...input, id: 8, isStream: true, isSink: true, audio: { ...input.audio } };
  return service('Audio', {
    AudioLogic, SoundMix, SoundFilters, input, output, stream, active: true, nextRequestId: 1, backendOverride: null,
    backend: { defaultAudioSource: input, defaultAudioSink: output, nodes: { values: [input, stream, output] },
      linkGroups: { values: [] } },
    knownNodes: [input, output], nodeIdentities: [{ node: stream, token: 'node-1' }], mixerConsumersCount: 1,
    operations: {}, probes: {}, probeGenerations: {}, routes: {},
    confirmedAudio: { 5: { volume: 0.3, muted: false }, 'node-1': { volume: 0.3, muted: false } },
    commandWorker: { createObject: worker }, routeWorker: { createObject: worker },
  });
}

test('microphone mute does not report success from an unconfirmed optimistic value', () => {
  const ctx = audio();
  ctx.setMuted('input', true);
  ctx.flush();
  assert.equal(ctx.results.length, 0);
  assert.equal(ctx.operations['mute:input:5'].targetMuted, true);
});

test('mute and volume resume at confirmed values after refusal, then build on pending targets', () => {
  const ctx = audio();
  ctx.toggleMute('input');
  assert.equal(ctx.operations['mute:input:5'].targetMuted, true);
  ctx.toggleMute('input');
  assert.equal(ctx.operations['mute:input:5'].targetMuted, false);
  ctx.toggleStreamMute('node-1');
  assert.equal(ctx.operations['mute:stream:node-1'].targetMuted, true);
  ctx.adjustVolume('input', 1);
  assert.equal(ctx.operations['volume:input:5'].targetValue, 0.32);
  ctx.adjustVolume('input', 1);
  assert.equal(ctx.operations['volume:input:5'].targetValue, 0.34);
});

test('a pending stream move cannot succeed on a recycled output id or wait for a vanished device', () => {
  for (const event of ['replaced', 'removed', 'normal']) {
    const ctx = audio();
    const id = ctx.setStreamOutput('node-1', '7');
    ctx.routes['node-1'].worker.written = true;
    const target = event === 'normal' ? ctx.output : { ...ctx.output };
    if (event === 'removed') ctx.backend.nodes.values.pop();
    else {
      ctx.backend.nodes.values[2] = target;
      ctx.backend.linkGroups.values.push({ source: ctx.stream, target });
    }
    ctx.checkOperations();
    if (event !== 'removed') ctx.checkRoutes();
    ctx.flush();
    assert.deepEqual(ctx.results, [[id, event === 'normal', event === 'normal' ? undefined : 'device-removed']]);
  }
});

test('a stream move is done when its link ends at the filter of the asked device', () => {
  const ctx = audio();
  const id = ctx.setStreamOutput('node-1', '7');
  ctx.routes['node-1'].worker.written = true;
  const filter = { id: 90, name: 'pentad.fx.out-1', isSink: true, ready: true, audio: {} };
  const end = { id: 91, name: 'pentad.fx.out-1.stream', isSink: true, isStream: true, ready: true, audio: {} };
  ctx.backend.linkGroups.values.push({ source: ctx.stream, target: filter });
  ctx.checkRoutes();
  assert.equal(ctx.results.length, 0, 'the filter alone does not say which device it plays on');
  ctx.backend.linkGroups.values.push({ source: end, target: ctx.output });
  ctx.checkRoutes();
  ctx.flush();
  assert.deepEqual(ctx.results, [[id, true, undefined]]);
  assert.equal(ctx.isPlaybackStream(end), false, 'the filter is not an app');
});

test('one Bluetooth list projection feeds all three Quick Settings fields', () => {
  const ctx = quick();
  let calls = 0;
  ctx.Rules = { ...Rules, bluetoothState(adapter) { calls++; return Rules.bluetoothState(adapter); } };
  ctx.adapter.devices.values = [{ name: 'Mouse', paired: true, address: 'id' }];
  Object.assign(ctx, { nearbyDevices: [], vpnAvailable: false, airplaneKnown: false, night: false, nightAvailable: false,
    error: '', errorSetting: '' });
  // The live projection is settled before views read it (components/SettledValue.qml); it is still one call.
  const projection = ctx.source.match(/readonly property var liveBluetooth: (.+)/);
  if (projection) ctx.bluetoothSnapshot = vm.runInContext(projection[1], ctx);
  const state = vm.runInContext(ctx.source.match(/readonly property var state: (\(\{[\s\S]+?^    \}\))/m)[1], ctx);
  assert.equal(state.value.bluetoothDevices[0].label, 'Mouse');
  assert.equal(calls, 1);
});


test('an unreadable Tailscale verification retires only Tailscale and asks for app fallback once', () => {
  for (const [output, ok] of [['', false], ['{}', true], ['{"BackendState":"NoState"}', true]]) {
    const ctx = quick();
    let fallback = 0;
    ctx.tailscaleFallbackRequested = () => { fallback++; };
    const id = ctx.toggleVpn('tailscale');
    ctx.reply('');
    ctx.reply(output, ok);
    assert.deepEqual(Array.from(ctx.vpnProfiles, item => [item.uuid, item.active]), [['work', true]]);
    assert.deepEqual(ctx.results.map(([key, result]) => [key, result]), [[id, false]]);
    assert.equal(ctx.vpnAvailable, true);
    assert.equal(fallback, 1);
    assert.equal(ctx.operation, null);
  }
});

test('failed Tailscale verification worker creation purges stale Tailscale but not nmcli data', () => {
  const ctx = quick();
  let fallback = 0;
  ctx.tailscaleFallbackRequested = () => { fallback++; };
  const id = ctx.toggleVpn('tailscale');
  ctx.commandWorker.createObject = () => null;
  ctx.reply('');
  assert.deepEqual(Array.from(ctx.vpnProfiles, item => [item.uuid, item.active]), [['work', true]]);
  assert.deepEqual(ctx.results, [[id, false, 'unavailable']]);
  assert.equal(fallback, 1);
});

test('missing refresh workers retire stale VPN state without discarding the provider that did answer', () => {
  const replies = ['work:vpn:Work', 'work', 'enabled:disabled', '4000', 'false', '{"BackendState":"Running"}'];
  for (const failed of ['all', 'nmcli', 'tailscale']) {
    const ctx = quick();
    let index = 0;
    ctx.commandWorker.createObject = (parent, options) => {
      const output = replies[index++];
      if (failed === 'all' || failed === options.argv[0]) return null;
      return { ...worker(parent, options), fakeOutput: output };
    };
    ctx.refresh();
    while (ctx.process) ctx.reply(ctx.process.fakeOutput);
    const expected = failed === 'all' ? [] : failed === 'nmcli' ? [['tailscale', true]] : [['work', true]];
    assert.deepEqual(Array.from(ctx.vpnProfiles, item => [item.uuid, item.active]), expected, failed);
    assert.equal(ctx.vpnAvailable, expected.length > 0);
    assert.equal(ctx.jobs.length, 0);
    assert.equal(ctx.initialized, true);
  }
});
