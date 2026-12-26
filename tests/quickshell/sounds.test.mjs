import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync } from 'node:fs';
import {
  GROUP_KEYS, GROUP_SAMPLES, SOUNDS, deviceChange, deviceKeys, groupTurnedOn, isGameCapture, playCommand, shouldPlay,
  soundDefaults, soundForExport, soundForGameCapture, soundForJob, soundForNotification, soundForTool, soundPath,
  soundSettings, validateSounds, volumeStep,
} from '../../quickshell/logic/sounds.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';

test('every interface sound ships as a file and belongs to a group with a switch', () => {
  for (const [name, group] of Object.entries(SOUNDS)) {
    assert.ok(existsSync(new URL(`../../quickshell/assets/sounds/${name}.oga`, import.meta.url)), name);
    assert.ok(GROUP_KEYS[group], group);
  }
  for (const [group, sample] of Object.entries(GROUP_SAMPLES)) assert.equal(SOUNDS[sample], group);
});

test('sounds are on by default except the volume tick, and the settings page lists every switch', () => {
  const settings = soundSettings({});
  assert.equal(settings.enabled, true);
  assert.equal(settings.volume, 0.6);
  assert.deepEqual(settings.groups, { capture: true, recording: true, notifications: true, volume: false, ratchet: true, devices: true, errors: true });
  for (const key of Object.keys(soundDefaults)) assert.equal(defaults.interface[key], soundDefaults[key], key);
  const keys = pages.find(page => page.id === 'sound').sections.flatMap(section => section.items).map(item => item.key);
  for (const key of ['sounds', 'soundVolume', ...Object.values(GROUP_KEYS)]) assert.ok(keys.includes(key), key);
});

test('a config without the sound keys reads as the defaults; a bad value is refused', () => {
  const old = Object.assign({}, defaults.interface);
  for (const key of Object.keys(soundDefaults)) delete old[key];
  const parsed = parseDocument('interface', JSON.stringify(old));
  assert.equal(parsed.ok, true);
  for (const key of Object.keys(soundDefaults)) assert.equal(parsed.value[key], soundDefaults[key], key);
  assert.equal(parseDocument('interface', JSON.stringify({ soundVolume: 55 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ soundDevices: 'yes' })).ok, false);
  assert.throws(() => validateSounds(Object.assign({}, soundDefaults, { sounds: 1 })));
  assert.deepEqual(soundSettings({ sounds: 'no', soundVolume: 7, soundErrors: false }).groups.errors, false);
  assert.equal(soundSettings({ soundVolume: 7 }).volume, 0.6);
});

test('the main switch, the group switches, games and repeats decide what plays', () => {
  const on = soundSettings({});
  assert.equal(shouldPlay('notification', on), true);
  assert.equal(shouldPlay('unknown', on), false);
  assert.equal(shouldPlay('volume', on), false);
  assert.equal(shouldPlay('volume', soundSettings({ soundVolumeKeys: true })), true);
  assert.equal(shouldPlay('notification', soundSettings({ sounds: false })), false);
  assert.equal(shouldPlay('error', soundSettings({ soundErrors: false })), false);
  assert.equal(shouldPlay('device-connected', on, { playing: true }), false);
  assert.equal(shouldPlay('screenshot', on, { playing: true }), true);
  assert.equal(shouldPlay('copied', on, { lastPlayed: { copied: 1000 }, now: 1100 }), false);
  assert.equal(shouldPlay('copied', on, { lastPlayed: { copied: 1000 }, now: 1300 }), true);
  const ticks = soundSettings({ soundVolumeKeys: true });
  assert.equal(shouldPlay('volume', ticks, { lastPlayed: { volume: 1000 }, now: 1050 }), false);
  assert.equal(shouldPlay('volume', ticks, { lastPlayed: { volume: 1000 }, now: 1100 }), true);
});

test('pw-play gets an argument array with the level and the event role', () => {
  assert.equal(soundPath('/usr/share/pentad/assets/sounds/', 'error'), '/usr/share/pentad/assets/sounds/error.oga');
  assert.deepEqual(playCommand('/a b/error.oga', 0.6), ['pw-play', '--media-role', 'Notification', '--volume', '0.60', '/a b/error.oga']);
  assert.equal(playCommand('/x.oga', 4)[4], '1.00');
  assert.equal(playCommand('/x.oga', 'loud')[4], '0.00');
});

test('capture tools: copied text, a stopped recording and failures have sounds; cancelling is quiet', () => {
  for (const kind of ['ocr', 'translate', 'qr-scan', 'ruler', 'instant-text']) assert.equal(soundForTool(kind, { ok: true }), 'copied', kind);
  assert.equal(soundForTool('image-search', { ok: true }), '');
  assert.equal(soundForTool('ocr', { ok: true, reason: 'choose' }), '');
  assert.equal(soundForTool('record', { ok: true, message: 'Recording stopped' }), 'record-stop');
  assert.equal(soundForTool('record', { ok: true, message: 'Recording started' }), '');
  assert.equal(soundForTool('ocr', { ok: false, reason: 'no-text' }), 'error');
  assert.equal(soundForTool('ocr', { ok: false, reason: 'cancelled' }), '');
  assert.equal(soundForTool('ocr', null), '');
  assert.equal(isGameCapture('replay'), true);
  assert.equal(isGameCapture('ocr'), false);
  assert.equal(soundForGameCapture('replay'), 'clip-saved');
  assert.equal(soundForGameCapture('game-record'), 'record-stop');
  assert.equal(soundForGameCapture('game-shot'), 'screenshot');
  assert.equal(soundForExport({ saved: true, path: '/p.png' }), 'screenshot');
  assert.equal(soundForExport({ copied: true }), 'screenshot');
  assert.equal(soundForExport({ saved: false }), '');
  assert.equal(soundForJob({ ok: true, text: 'hi' }), 'copied');
  assert.equal(soundForJob({ ok: true }), '');
  assert.equal(soundForJob({ ok: false, cancelled: true }), '');
  assert.equal(soundForJob({ ok: false }), 'error');
});

test('only a new notification on screen chimes; critical ones sound urgent, low ones stay quiet', () => {
  assert.equal(soundForNotification({ shown: true, urgency: 1 }), 'notification');
  assert.equal(soundForNotification({ shown: true, urgency: 2 }), 'notification-urgent');
  assert.equal(soundForNotification({ shown: true, urgency: 0 }), '');
  assert.equal(soundForNotification({ shown: false, urgency: 1 }), '');
  assert.equal(soundForNotification({ shown: true, urgency: 1, replaced: true }), '');
  assert.equal(soundForNotification({ shown: true, urgency: 1, suppress: true }), '');
});

test('the volume tick follows level steps on one device, not switches, mutes or the first reading', () => {
  const state = (id, volume, muted = false, requestedVolume) => ({ kind: 'ready', value: { output: { id, volume, muted, requestedVolume } } });
  assert.equal(volumeStep(state('a', 0.5), state('a', 0.55)), true);
  assert.equal(volumeStep(state('a', 0.5), state('a', 0.5)), false);
  assert.equal(volumeStep(state('a', 0.5), state('b', 0.55)), false);
  assert.equal(volumeStep(state('a', 0.5), state('a', 0.55, true)), false);
  assert.equal(volumeStep(null, state('a', 0.5)), false);
  assert.equal(volumeStep(state('a', 0.5), state('a', 0.5, false, 0.6)), true);
});

test('devices: connected Bluetooth devices and gamepads; arriving wins over leaving', () => {
  const before = deviceKeys([{ id: 'AA', connected: true }, { id: 'BB', connected: false }], ['Pad']);
  assert.deepEqual(before, ['bluetooth:AA', 'gamepad:Pad']);
  assert.equal(deviceChange(before, before), '');
  assert.equal(deviceChange(before, ['bluetooth:AA', 'bluetooth:BB', 'gamepad:Pad']), 'device-connected');
  assert.equal(deviceChange(before, ['gamepad:Pad']), 'device-disconnected');
  assert.equal(deviceChange(['bluetooth:AA'], ['bluetooth:CC']), 'device-connected');
  assert.deepEqual(deviceKeys(null, undefined), []);
  assert.deepEqual(deviceKeys([{ id: 'D4', label: 'DualSense Wireless Controller', connected: true }], ['DualSense Wireless Controller', 'Xbox Pad']),
    ['bluetooth:D4', 'gamepad:Xbox Pad'], 'a Bluetooth pad counts once');
});

test('turning a group or the main switch on names the sample to play', () => {
  assert.equal(groupTurnedOn({ soundErrors: false }, {}), 'errors');
  assert.equal(groupTurnedOn({ sounds: false }, {}), 'notifications');
  assert.equal(groupTurnedOn({}, { sounds: false }), '');
  assert.equal(groupTurnedOn({}, {}), '');
  assert.equal(groupTurnedOn({}, { soundVolumeKeys: true }), 'volume');
});
