import assert from 'node:assert/strict';
import test from 'node:test';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { captureAudioRoles, moveCommand, recordingCommand, replayCommand, replaySettings } from '../../quickshell/logic/instant-replay.mjs';

test('recorded roles follow the exact audio inputs requested for both recorder paths, not the current preferences', () => {
  for (const [sound, mic, apps, expected] of [
    [false, false, undefined, []], [false, true, undefined, ['mic']],
    [true, false, undefined, ['system']], [true, true, undefined, ['system', 'mic']],
    [true, true, ['Test Game', 'Wine'], ['game', 'mic']], [true, false, ['Test Game'], ['game']],
    [true, true, [], ['mic']], [true, false, [], []]
  ]) {
    const settings = replaySettings({ replayAudio: sound, replayMic: mic });
    const options = { settings, output: 'DP-1', directory: '/clips', path: '/clips/Recording.mp4', apps };
    for (const make of [replayCommand, recordingCommand]) {
      const command = make(options);
      assert.deepEqual(captureAudioRoles(command), expected);
    }
  }
  for (const bad of [null, [], ['unknown', '-a', 'default_input'], ['gpu-screen-recorder', '-a'],
    ['gpu-screen-recorder', '-a', 'future-source', '-a', 'default_input'],
    ['gpu-screen-recorder', '-a', 'default_output|default_input']])
    assert.deepEqual(captureAudioRoles(bad), []);
});

test('sorting never attaches a new replay to an older file with a colliding name', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pentad-roles-move-'));
  try {
    const folder = path.join(root, 'Test Game'), src = path.join(root, 'Replay_1.mp4');
    const dest = path.join(folder, 'Replay_1.mp4');
    fs.mkdirSync(folder);
    fs.writeFileSync(src, 'new');
    fs.writeFileSync(dest, 'different roles');
    const [cmd, ...args] = moveCommand(src, folder);
    assert.notEqual(spawnSync(cmd, args, { timeout: 5000 }).status, 0, 'keep and identify the original path');
    assert.equal(fs.readFileSync(src, 'utf8'), 'new');
    assert.equal(fs.readFileSync(dest, 'utf8'), 'different roles');
    fs.unlinkSync(dest);
    assert.equal(spawnSync(cmd, args, { timeout: 5000 }).status, 0);
    assert.equal(fs.existsSync(src), false);
    assert.equal(fs.readFileSync(dest, 'utf8'), 'new');
  } finally { fs.rmSync(root, { force: true, recursive: true }); }
});
