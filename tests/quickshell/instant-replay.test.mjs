import assert from 'node:assert/strict';
import test from 'node:test';
import {
  clipSeconds, clipsDirectory, replayCommand, replayDefaults, replaySettings, saveState, savedClip, shouldRecord,
} from '../../quickshell/logic/instant-replay.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';
import { feedbackFor } from '../../quickshell/logic/tool-feedback.mjs';
import { activityPresentation, openablePath, toolResultEvent, transientFrom, transientMs, TRANSIENT_MS, FILE_RESULT_MS }
  from '../../quickshell/logic/island-activities.mjs';
import { ACTIONS, findAction } from '../../quickshell/logic/hotkeys.mjs';

test('instant replay is off on a clean install and keeps 30 s of games when turned on', () => {
  assert.equal(replayDefaults.replayBuffer, false);
  assert.equal(defaults.interface.replayBuffer, false);
  const settings = replaySettings({});
  assert.deepEqual(settings, { enabled: false, when: 'games', seconds: 30, audio: true });
  assert.equal(shouldRecord(settings, true), false);
  const on = replaySettings({ replayBuffer: true });
  assert.equal(shouldRecord(on, false), false, 'no game open, nothing kept');
  assert.equal(shouldRecord(on, true), true);
  assert.equal(shouldRecord(replaySettings({ replayBuffer: true, replayWhen: 'always' }), false), true);
});

test('wrong replay values fall back for the service and are refused in the document', () => {
  assert.deepEqual(replaySettings({ replayBuffer: 'yes', replayWhen: 'never', replayLength: 45, replayAudio: 1 }),
    { enabled: false, when: 'games', seconds: 30, audio: true });
  assert.equal(parseDocument('interface', JSON.stringify({ replayBuffer: true, replayLength: 60 })).ok, true);
  assert.equal(parseDocument('interface', JSON.stringify({ replayLength: 45 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayWhen: 'sometimes' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayBuffer: 1 })).ok, false);
  // An older document without the keys gets the defaults.
  const old = parseDocument('interface', JSON.stringify({ gameMode: true }));
  assert.equal(old.ok, true);
  assert.equal(old.value.replayBuffer, false);
});

test('the recorder command keeps one screen in memory and writes clips to the folder', () => {
  assert.deepEqual(replayCommand({ output: 'DP-1', directory: '/home/a/Videos/Clips', seconds: 30, audio: true }),
    ['gpu-screen-recorder', '-w', 'DP-1', '-c', 'mp4', '-f', '60', '-r', '30', '-a', 'default_output', '-o', '/home/a/Videos/Clips']);
  assert.deepEqual(replayCommand({ output: 'HDMI-A-1', directory: '/v', seconds: 120, audio: false }),
    ['gpu-screen-recorder', '-w', 'HDMI-A-1', '-c', 'mp4', '-f', '60', '-r', '120', '-o', '/v']);
  assert.equal(replayCommand({ output: '', directory: '/v' }), null);
  assert.equal(replayCommand({ output: 'DP-1', directory: 'relative' }), null);
  assert.equal(replayCommand({ output: 'DP-1', directory: '/v', seconds: 45 }), null);
  assert.equal(replayCommand({ output: 'DP 1', directory: '/v' }), null);
});

test('clips go to Clips in the Videos folder, or ~/Videos/Clips', () => {
  assert.equal(clipsDirectory('/home/a/Filme\n', '/home/a'), '/home/a/Filme/Clips');
  assert.equal(clipsDirectory('', '/home/a'), '/home/a/Videos/Clips');
  assert.equal(clipsDirectory('/home/a', '/home/a'), '/home/a/Videos/Clips', 'an unset folder reports the home folder');
  assert.equal(clipsDirectory('', ''), '');
});

test('only a video path inside the clips folder is a saved clip', () => {
  assert.equal(savedClip('/v/Clips/Replay_2026-12-04_01-02-03.mp4\n', '/v/Clips'), '/v/Clips/Replay_2026-12-04_01-02-03.mp4');
  assert.equal(savedClip('gsr info: capturing at 60 fps', '/v/Clips'), '');
  assert.equal(savedClip('/etc/passwd.mp4', '/v/Clips'), '');
  assert.equal(savedClip('/v/Clips/../x.mp4', '/v/Clips'), '');
  assert.equal(savedClip('/v/Clips/notes.txt', '/v/Clips'), '');
});

test('a clip holds the whole buffer, or what filled since the start', () => {
  assert.equal(clipSeconds(30, 1000, 1000 + 120000), 30);
  assert.equal(clipSeconds(30, 1000, 1000 + 12500), 12);
  assert.equal(clipSeconds(30, 0, 5000), 30);
});

test('the hotkey says why it cannot save', () => {
  const on = replaySettings({ replayBuffer: true });
  assert.equal(saveState({ settings: replaySettings({}) }), 'off');
  assert.equal(saveState({ settings: on, gameOpen: false }), 'waiting');
  assert.equal(saveState({ settings: on, gameOpen: true, available: false }), 'missing');
  assert.equal(saveState({ settings: on, gameOpen: true, running: false }), 'starting');
  assert.equal(saveState({ settings: on, gameOpen: true, failed: true }), 'failed');
  assert.equal(saveState({ settings: on, gameOpen: true, running: true }), 'save');
  for (const reason of ['replay-off', 'replay-waiting', 'replay-starting', 'replay-failed', 'missing-recorder']) {
    const feedback = feedbackFor('replay', { ok: false, reason });
    assert.equal(feedback.tone, 'error', reason);
    assert.ok(feedback.title, reason);
  }
});

test('a saved clip shows in the island, stays longer and plays on press', () => {
  const feedback = feedbackFor('replay', { ok: true, reason: 'ok', path: '/v/Clips/a.mp4', seconds: 30 });
  assert.deepEqual(feedback, { tone: 'success', title: 'Clip saved', detail: 'Last 30 s', path: '/v/Clips/a.mp4' });
  const event = toolResultEvent(feedback);
  assert.equal(event.path, '/v/Clips/a.mp4');
  assert.equal(openablePath(event), '/v/Clips/a.mp4');
  assert.equal(transientMs(event), FILE_RESULT_MS);
  assert.equal(transientFrom(event, 100).until, 100 + FILE_RESULT_MS);
  const view = activityPresentation(event);
  assert.equal(view.hoverTitle, 'Play');
  assert.equal(view.hoverIcon, 'media/play-arrow');
  // A result without a file keeps the short hold and opens nothing.
  const plain = toolResultEvent(feedbackFor('ocr', { ok: true, words: 2 }));
  assert.equal(openablePath(plain), '');
  assert.equal(transientMs(plain), TRANSIENT_MS);
  assert.equal(activityPresentation(plain).hoverIcon, undefined);
  // A failure never carries a file.
  assert.equal(toolResultEvent({ tone: 'error', title: 'x', path: '/v/a.mp4' }).path, undefined);
});

test('the save key is a capture hotkey on Alt+F10', () => {
  const item = findAction(ACTIONS, 'capture-replay');
  assert.equal(item.group, 'capture');
  assert.equal(item.defaultKeys, 'Alt+F10');
  assert.equal(item.command, undefined, 'handled by FeatureShortcuts, not Desktop.command');
});
