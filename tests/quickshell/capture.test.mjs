import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { test } from 'node:test';
import { captureAction, captureActions, captureBar, captureMenu, captureMode, captureModes, longCaptureCommand, longCaptureGeometry,
  longCaptureLine, parseRecordingSettings,
  recordingAudioIssue, recordingAudioModes, recordingCommand, recordingMicrophoneAvailable, recordingOutput,
  recordingMenu, recordingTargetIssue } from '../../quickshell/logic/capture.mjs';
import { regionActions, scriptActions } from '../../quickshell/logic/bar-tools.mjs';

test('capture actions have unique ids, an icon on disk and a label', () => {
  assert.equal(new Set(captureActions.map(action => action.id)).size, captureActions.length);
  for (const action of captureActions) {
    assert.ok(action.label);
    assert.ok(existsSync(new URL(`../../quickshell/assets/icons/material/${action.icon}`, import.meta.url)), action.icon);
  }
});

test('copy leads the bar and every command is an area tool', () => {
  assert.equal(captureActions[0].id, 'copy');
  for (const action of captureActions)
    if (action.command) assert.ok(regionActions.includes(action.command), action.command);
  for (const id of ['copy', 'save', 'stash', 'edit', 'pin']) assert.equal(captureAction(id).command, undefined);
  assert.equal(captureAction('missing'), null);
});

test('the bar divides groups', () => {
  const bar = captureBar();
  assert.deepEqual(bar.filter(action => action.divided).map(action => action.id), ['ocr', 'pin']);
  assert.equal(bar.length, captureActions.length);
});

test('modes start with Screenshot, act through capture actions or a desktop command, and fall back to Screenshot', () => {
  assert.equal(captureModes[0].id, 'screenshot');
  assert.equal(new Set(captureModes.map(mode => mode.id)).size, captureModes.length);
  for (const mode of captureModes) {
    assert.ok(mode.label);
    assert.ok(existsSync(new URL(`../../quickshell/assets/icons/material/${mode.icon}`, import.meta.url)), mode.icon);
    if (mode.action) assert.ok(captureAction(mode.action), mode.action);
    assert.ok(!(mode.action && mode.command), mode.id);
  }
  assert.equal(captureMode('text').action, 'ocr');
  assert.equal(captureMode('record').action, 'record');
  assert.equal(captureMode('color').command, 'picker');
  assert.equal(captureMode('nope').id, 'screenshot');
});

test('every Capture menu entry names a desktop action the bar can send', () => {
  const known = new Set([...scriptActions, 'record', 'record-screen', 'color-picker', 'screenshot-copy', 'long-screenshot']);
  for (const entry of captureMenu) {
    assert.ok(known.has(entry.command), entry.command);
    assert.ok(existsSync(new URL(`../../quickshell/assets/icons/material/${entry.icon}`, import.meta.url)), entry.icon);
  }
});

test('recording passes the selected audio and target to its owned helper as arguments', () => {
  const area = { x: 10, y: 20, width: 300, height: 200 };
  for (const mode of recordingAudioModes) {
    assert.deepEqual(recordingCommand('/helpers/record.py', '/tmp/area.mp4', { output: 'DP-2', area },
      { audio: mode.value, microphone: 'usb microphone; literal' }),
    ['python3', '-I', '/helpers/record.py', 'record', '--path', '/tmp/area.mp4', '--audio', mode.value,
      '--microphone=usb microphone; literal', '--output=DP-2', '--geometry=10,20 300x200']);
  }
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/screen.mp4', { output: 'DP-1' }).at(-1), '--output=DP-1');
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/screen.mp4', { output: 'DP-2',
    area: { x: -1920, y: -200, width: 800, height: 600 } }).at(-1), '--geometry=-1920,-200 800x600');
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/bad.mp4', {}), null);
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/bad.mp4', { area }), null);
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/bad.mp4', { output: 'DP-2', area: { x: 1 } }), null);
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/bad.mp4', { output: 'DP-1', geometry: '0,0 20x20' }), null);
  assert.equal(recordingCommand('/helpers/record.py', '/tmp/bad.mp4', { output: 'interactive' }), null);
  assert.deepEqual(recordingMenu.map(item => item.command), ['record', 'record-screen']);
});

test('old configs keep system audio and recording settings reject invalid devices and modes', () => {
  assert.deepEqual(parseRecordingSettings(undefined), { audio: 'system', microphone: '' });
  for (const input of [null, [], { audio: 'all' }, { microphone: 2 }, { microphone: 'a\nb' }, { microphone: 'a'.repeat(1025) }])
    assert.throws(() => parseRecordingSettings(input));
});

test('only an implicit full-screen choice can fall back to another output', () => {
  assert.equal(recordingOutput(['DP-1', 'HDMI-A-1'], 'HDMI-A-1'), 'HDMI-A-1');
  assert.equal(recordingOutput(['DP-1', 'HDMI-A-1'], 'missing'), 'DP-1');
  assert.equal(recordingOutput([], ''), '');
  assert.equal(recordingOutput(['DP-1', 'DP-2'], 'DP-1', 'DP-2'), 'DP-2');
  assert.equal(recordingOutput(['DP-1'], 'DP-1', 'DP-2'), '');
  assert.equal(recordingOutput(['DP-1'], 'DP-1', ''), '');
  assert.equal(recordingOutput(['interactive'], 'interactive', 'interactive'), '');
});

test('a region is tied to its selected screen, even if another output occupies the same coordinates', () => {
  const left = { name: 'DP-1', x: -1920, y: 0, width: 1920, height: 1080 };
  const right = { name: 'DP-2', x: 0, y: 0, width: 1920, height: 1080 };
  const area = { x: 100, y: 10, width: 800, height: 600 };
  const target = { output: right.name, area, bounds: right };
  assert.equal(recordingTargetIssue(target, [left, right]), '');
  assert.equal(recordingTargetIssue(target, [{ ...right, name: left.name }]), 'record-output-missing');
  assert.equal(recordingTargetIssue({ output: right.name }, [left]), 'record-output-missing');
  assert.equal(recordingTargetIssue(target, [left, { ...right, x: -20 }]), 'record-area-moved');
  assert.equal(recordingTargetIssue({ output: right.name, area: { ...area, x: -1 } }, [left, right]), 'record-area-moved');
});

test('preflight distinguishes missing, default and deliberately disabled microphones', () => {
  const withMic = { ok: true, mixing: true, recorder: true, microphones: [{ id: 'USB mic' }, { id: 'Other' }],
    defaultMicrophone: 'USB mic' };
  const defaults = { audio: 'microphone', microphone: '' };
  assert.equal(recordingAudioIssue(defaults, null), 'record-audio-checking');
  assert.equal(recordingAudioIssue(defaults, withMic), '');
  assert.equal(recordingAudioIssue(defaults, { ...withMic, defaultMicrophone: '' }), 'record-microphone-missing');
  assert.equal(recordingAudioIssue({ ...defaults, microphone: 'Disconnected' }, withMic), 'record-microphone-missing');
  assert.equal(recordingAudioIssue({ ...defaults, audio: 'both' }, { ...withMic, mixing: false }), 'record-mixer-missing');
  assert.equal(recordingAudioIssue({ ...defaults, audio: 'none' }, { ok: false }), '');
  assert.equal(recordingAudioIssue({ ...defaults, audio: 'none' }, { recorder: false }), 'record-recorder-missing');
  assert.equal(recordingMicrophoneAvailable({ ...defaults, microphone: 'Other' }, withMic), true);
  assert.equal(recordingMicrophoneAvailable(defaults, { ...withMic, defaultMicrophone: 'a.monitor' }), false);
});

test('the recording frame sits outside the area on every screen it touches', async () => {
  const { recordingPlacement, RECORD_COUNTDOWN } = await import('../../quickshell/logic/capture.mjs');
  assert.equal(RECORD_COUNTDOWN, 3);
  const left = { name: 'DP-1', x: 0, y: 0, width: 1920, height: 1080 };
  const right = { name: 'DP-2', x: 1920, y: 0, width: 2560, height: 1440 };
  const target = { area: { x: 100, y: 200, width: 400, height: 300 } };
  assert.deepEqual(recordingPlacement(target, left, 4), { frame: { x: 96, y: 196, width: 408, height: 308 }, center: { x: 300, y: 350 } });
  assert.equal(recordingPlacement(target, right, 4), null);
  const across = { area: { x: 1800, y: 100, width: 400, height: 200 } };
  assert.deepEqual(recordingPlacement(across, left, 4).center, null, 'the middle is on the right screen');
  assert.deepEqual(recordingPlacement(across, right, 4), { frame: { x: -124, y: 96, width: 408, height: 208 }, center: { x: 80, y: 200 } });
  assert.deepEqual(recordingPlacement({ output: 'DP-2' }, right, 4), { frame: null, center: { x: 1280, y: 720 } });
  assert.equal(recordingPlacement({ output: 'DP-2' }, left, 4), null);
  assert.equal(recordingPlacement({ ...target, output: 'DP-2' }, left, 4), null);
  assert.equal(recordingPlacement(null, left, 4), null);
  assert.equal(recordingPlacement({ area: { x: 0, y: 0, width: 0, height: 10 } }, left, 4), null);
});

test('a long screenshot hands the area to its helper as one checked argument', () => {
  assert.equal(captureMode('long').action, 'long');
  assert.equal(captureAction('long').command, undefined);
  assert.equal(longCaptureGeometry({ x: -1920, y: 40, width: 800, height: 600 }), '-1920,40 800x600');
  for (const area of [null, { x: 0, y: 0, width: 8, height: 600 }, { x: 0.5, y: 0, width: 800, height: 600 }, { x: 0, y: 0, width: 800 }])
    assert.equal(longCaptureGeometry(area), '');
  assert.deepEqual(longCaptureCommand('/h/long.py', { x: 1, y: 2, width: 300, height: 400 }),
    ['python3', '-I', '/h/long.py', '--geometry', '1,2 300x400']);
  assert.equal(longCaptureCommand('', { x: 1, y: 2, width: 300, height: 400 }), null);
});

test('the helper lines become progress, a session to open, or a failure', () => {
  assert.deepEqual(longCaptureLine('{"event":"frame","frames":3,"height":1800,"misses":1}'),
    { kind: 'frame', frames: 3, height: 1800, misses: 1 });
  const session = 'ab'.repeat(16);
  const done = longCaptureLine(JSON.stringify({ ok: true, event: 'done', session, path: '/run/user/1/pentad-screenshot-' + session + '/source.png',
    width: 800, height: 4000, frames: 9, misses: 0 }));
  assert.equal(done.kind, 'done');
  assert.deepEqual(done.result, { session, path: '/run/user/1/pentad-screenshot-' + session + '/source.png', width: 800, height: 4000, frames: 9, misses: 0 });
  // A path outside its own session directory is refused.
  assert.equal(longCaptureLine(JSON.stringify({ ok: true, event: 'done', session, path: '/home/u/x.png', width: 8, height: 8 })), null);
  assert.deepEqual(longCaptureLine('{"ok":false,"error":"Long screenshots need grim"}'), { kind: 'failed', error: 'Long screenshots need grim' });
  assert.equal(longCaptureLine('not json'), null);
});
