import test from 'node:test';
import assert from 'node:assert/strict';
import { groupPresentation, mixGroups, muteTargets, nextOutput, routeCommand, streamRole } from '../../quickshell/logic/sound-mix.mjs';

const games = [{ key: 'ember-run', title: 'Ember Run', pid: 4242 }];

test('a stream belongs to the game by process, program or name', () => {
  assert.equal(streamRole({ appName: 'wine64-preloader', processId: 4242 }, games), 'game');
  assert.equal(streamRole({ appName: 'FMOD', binary: 'Ember-Run.exe' }, games), 'game');
  assert.equal(streamRole({ appName: 'Ember Run' }, games), 'game');
  assert.equal(streamRole({ appName: 'Unknown', mediaRole: 'Game' }, []), 'game');
  // Another program's stream is not the game, even with the same pid absent.
  assert.equal(streamRole({ appName: 'Firefox', processId: 17 }, games), '');
});

test('voice chat and music are told apart by role and by known apps', () => {
  assert.equal(streamRole({ appName: 'WEBRTC VoiceEngine', binary: 'Discord' }), 'voice');
  assert.equal(streamRole({ appName: 'vesktop' }), 'voice');
  assert.equal(streamRole({ appName: 'Chromium', mediaRole: 'Communication' }), 'voice');
  assert.equal(streamRole({ appName: 'spotify' }), 'music');
  assert.equal(streamRole({ appName: 'Firefox', mediaRole: 'Music' }), 'music');
  assert.equal(streamRole({ appName: 'Firefox' }), '');
  // Whole words only: "spotlight" is not Spotify's "spot".
  assert.equal(streamRole({ appName: 'spotlight-preview' }), '');
  assert.equal(streamRole(null), '');
});

test('groups come in game, voice, music order with the loudest level and shared device', () => {
  const streams = [
    { id: 'a', appName: 'Spotify', volume: 0.4, muted: false, outputId: '50' },
    { id: 'b', appName: 'Discord', volume: 0.7, muted: true, outputId: '51' },
    { id: 'c', appName: 'Discord', volume: 0.2, muted: true, outputId: '50' },
    { id: 'd', appName: 'Ember Run', volume: 0.9, pendingVolume: true, requestedVolume: 0.5, muted: false, outputId: '51' },
    { id: 'e', appName: 'Firefox', volume: 1, outputId: '50' },
  ];
  const groups = mixGroups(streams, games);
  assert.deepEqual(groups.map(group => group.role), ['game', 'voice', 'music']);
  assert.deepEqual(groups[0], { role: 'game', ids: ['d'], apps: ['Ember Run'], volume: 0.5, muted: false,
    outputId: '51', mixed: false, pending: true });
  assert.equal(groups[1].volume, 0.7);
  assert.equal(groups[1].muted, true);
  assert.deepEqual(groups[1].apps, ['Discord']);
  assert.equal(groups[1].outputId, '');
  assert.equal(groups[1].mixed, true);
  assert.equal(groups[2].outputId, '50');
  assert.deepEqual(mixGroups([], games), []);
  assert.deepEqual(mixGroups(null), []);
});

test('mute of a role flips only the streams that differ', () => {
  const streams = [{ id: 'a', muted: false }, { id: 'b', muted: true }];
  assert.deepEqual(muteTargets({ ids: ['a', 'b'] }, streams), ['a']);
  assert.deepEqual(muteTargets({ ids: ['b'] }, streams), ['b']);
  assert.deepEqual(muteTargets(null, streams), []);
});

test('the next output wraps and starts at the first device', () => {
  const outputs = [{ id: '50' }, { id: '51' }, { id: '52' }];
  assert.equal(nextOutput(outputs, '50'), '51');
  assert.equal(nextOutput(outputs, '52'), '50');
  assert.equal(nextOutput(outputs, '50', -1), '52');
  assert.equal(nextOutput(outputs, ''), '50');
  assert.equal(nextOutput([], '50'), '');
});

test('routing builds argument arrays and refuses what cannot be a node', () => {
  assert.deepEqual(routeCommand('87', 'alsa_output.usb-headset.analog-stereo'),
    ['pw-metadata', '-n', 'default', '87', 'target.object', 'alsa_output.usb-headset.analog-stereo']);
  assert.deepEqual(routeCommand('87', '', true), ['pw-metadata', '-n', 'default', '-d', '87', 'target.object']);
  assert.equal(routeCommand('87; rm -rf ~', 'x'), null);
  assert.equal(routeCommand('87', ''), null);
  assert.equal(routeCommand('87', 'bad\nname'), null);
});

test('rows name the role and its applications', () => {
  const view = groupPresentation({ role: 'voice', apps: ['Discord', 'Mumble'] }, source => `[${source}]`);
  assert.deepEqual(view, { icon: 'devices/headset-mic', title: '[Voice chat]', detail: 'Discord, Mumble' });
  assert.equal(groupPresentation(null), null);
});
