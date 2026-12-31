import assert from 'node:assert/strict';
import test from 'node:test';
import {
  activeExport, isPicture, madeAs, bufferBytes, bufferStorage, clipExports, exportKind, EXPORT_SHOWN_MS, captureKind, clampRange, clipSeconds, clipsDirectories, clipsDirectory, tellsFailure, exportJob, formatBytes, formatLength, cutCommand, cutPath,
  copyCommand, gameAudioApps, parseRecorderInfo, usableCodec, gameFolderName, listCommand, moveCommand, revealCommand, versionKey, versionsOf, versionsForKey, groupVersions, replayLabelNotes, trashCommand, pruneList, sortedPlace, soundSource,
  parseCaptures, recordingCommand, replayCommand, replayDefaults, replaySettings, saveSignal, saveState, savedClip,
  screenshotCommand, shouldRecord, stampedName, thumbnailCommand, thumbnailMade, thumbnailPath, THUMBNAIL_WIDTH, videoKbps, SIGRTMIN, SIGUSR1, RAM_LIMIT_BYTES, saveTimeoutMs,
} from '../../quickshell/logic/instant-replay.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';
import { feedbackFor } from '../../quickshell/logic/tool-feedback.mjs';
import { activityPresentation, editablePath, openablePath, toolResultEvent, transientFrom, transientMs, TRANSIENT_MS, FILE_RESULT_MS }
  from '../../quickshell/logic/island-activities.mjs';
import { ACTIONS, findAction } from '../../quickshell/logic/hotkeys.mjs';

test('instant replay is off on a clean install and keeps 30 s of games when turned on', () => {
  assert.equal(replayDefaults.replayBuffer, false);
  assert.equal(defaults.interface.replayBuffer, false);
  const settings = replaySettings({});
  assert.deepEqual(settings, { enabled: false, when: 'games', seconds: 30, audio: true, mic: false, quality: 'high', fps: 60, codec: 'h264',
      audioSource: 'everything', perGame: true, folderLimit: 0, copy: false, sound: true, indicator: true, brand: 'hallmark', shoutMarks: false, momentFrames: true });
  assert.equal(shouldRecord(settings, true), false);
  const on = replaySettings({ replayBuffer: true });
  assert.equal(shouldRecord(on, false), false, 'no game open, nothing kept');
  assert.equal(shouldRecord(on, true), true);
  assert.equal(shouldRecord(replaySettings({ replayBuffer: true, replayWhen: 'always' }), false), true);
});

test('wrong replay values fall back for the service and are refused in the document', () => {
  assert.deepEqual(replaySettings({ replayBuffer: 'yes', replayWhen: 'never', replayLength: 45, replayAudio: 1,
    replayMic: 'on', replayQuality: 'best', replayFps: 144, replayCodec: 'vp9', replayAudioSource: 'chat', replayPerGame: 'yes',
    replayFolderLimit: 7, replayCopy: 1, replaySound: 'on', replayIndicator: null, replayBrand: 'gold' }),
    { enabled: false, when: 'games', seconds: 30, audio: true, mic: false, quality: 'high', fps: 60, codec: 'h264',
      audioSource: 'everything', perGame: true, folderLimit: 0, copy: false, sound: true, indicator: true, brand: 'hallmark', shoutMarks: false, momentFrames: true });
  assert.equal(parseDocument('interface', JSON.stringify({ replayBuffer: true, replayLength: 1200, replayMic: true,
    replayQuality: 'ultra', replayFps: 120, replayCodec: 'av1' })).ok, true);
  assert.equal(parseDocument('interface', JSON.stringify({ replayFps: 144 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayCodec: 'vp9' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayMic: 'yes' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayLength: 45 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayWhen: 'sometimes' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayBuffer: 1 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayAudioSource: 'chat' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayFolderLimit: 7 })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayIndicator: 'yes' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayBrand: 'gold' })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ replayBrand: 'edge' })).ok, true);
  assert.equal(parseDocument('interface', JSON.stringify({ replayAudioSource: 'game', replayFolderLimit: 50,
    replayPerGame: false, replayCopy: true, replaySound: false, replayIndicator: false })).ok, true);
  // An older document without the keys gets the defaults.
  const old = parseDocument('interface', JSON.stringify({ gameMode: true }));
  assert.equal(old.ok, true);
  assert.equal(old.value.replayBuffer, false);
});

test('the buffer encodes on the graphics card at a constant bitrate and records the session on the same recorder', () => {
  const settings = replaySettings({ replayBuffer: true });
  assert.deepEqual(replayCommand({ output: 'DP-1', directory: '/home/a/Videos/Clips', settings, width: 2560, height: 1440 }),
    ['gpu-screen-recorder', '-w', 'DP-1', '-c', 'mp4', '-r', '30', '-replay-storage', 'ram',
      '-f', '60', '-k', 'h264', '-bm', 'cbr', '-q', '17500', '-a', 'default_output',
      '-ro', '/home/a/Videos/Clips', '-o', '/home/a/Videos/Clips']);
  const quiet = replaySettings({ replayBuffer: true, replayAudio: false, replayLength: 120 });
  assert.equal(replayCommand({ output: 'HDMI-A-1', directory: '/v', settings: quiet }).includes('-a'), false);
  assert.equal(replayCommand({ output: '', directory: '/v', settings }), null);
  assert.equal(replayCommand({ output: 'DP-1', directory: 'relative', settings }), null);
  assert.equal(replayCommand({ output: 'DP 1', directory: '/v', settings }), null);
  assert.equal(replayCommand({ output: 'DP-1', directory: '/v', settings: Object.assign({}, settings, { seconds: 45 }) }), null);
});

test('the microphone is its own audio track', () => {
  const both = replaySettings({ replayBuffer: true, replayMic: true });
  const command = replayCommand({ output: 'DP-1', directory: '/v', settings: both });
  assert.deepEqual(command.slice(command.indexOf('-a'), command.indexOf('-ro')), ['-a', 'default_output', '-a', 'default_input']);
  const micOnly = replaySettings({ replayAudio: false, replayMic: true });
  const solo = recordingCommand({ output: 'DP-1', path: '/v/Recording_1.mp4', settings: micOnly });
  assert.deepEqual(solo.slice(solo.indexOf('-a')), ['-a', 'default_input', '-o', '/v/Recording_1.mp4']);
  // Never merged into one track with |.
  assert.equal(command.some(part => part.includes('|')), false);
});

test('bitrate follows screen, frame rate, quality and format; long buffers move to the disk', () => {
  assert.equal(videoKbps({ width: 1920, height: 1080, fps: 60, quality: 'high' }), 10000);
  assert.equal(videoKbps({ width: 1920, height: 1080, fps: 60, quality: 'high', codec: 'hevc' }), 6500);
  assert.equal(videoKbps({ width: 3840, height: 2160, fps: 120, quality: 'ultra' }), 100000, 'capped');
  assert.equal(videoKbps({ width: 1280, height: 720, fps: 30, quality: 'standard' }), 4000, 'floor');
  assert.equal(videoKbps({}), videoKbps({ width: 1920, height: 1080 }), 'unknown size counts as 1080p');
  const short = replaySettings({ replayBuffer: true, replayLength: 120 });
  assert.equal(bufferStorage(short, 2560, 1440), 'ram');
  assert.ok(bufferBytes(short, 2560, 1440) < RAM_LIMIT_BYTES);
  const long = replaySettings({ replayBuffer: true, replayLength: 1200 });
  assert.equal(bufferStorage(long, 2560, 1440), 'disk');
  assert.equal(replayCommand({ output: 'DP-1', directory: '/v', settings: long, width: 2560, height: 1440 })[8], 'disk');
  assert.equal(formatBytes(bufferBytes(short, 2560, 1440)), '264 MB');
  assert.equal(formatBytes(2.62e9), '2.6 GB');
  assert.equal(formatLength(30), '30 s');
  assert.equal(formatLength(1200), '20 min');
  assert.equal(formatLength(90), '1:30 min');
  assert.equal(formatLength(120, (source, args) => '[' + source.replace('{count}', args.count) + ']'), '[2 min]');
});

test('a lone recording and a game screenshot write to stamped files', () => {
  const settings = replaySettings({});
  const date = new Date(2026, 11, 4, 1, 2, 3);
  assert.equal(stampedName('Recording', date, 'mp4'), 'Recording_2026-12-04_01-02-03.mp4');
  assert.deepEqual(recordingCommand({ output: 'DP-1', path: '/v/Recording_x.mp4', settings, width: 1920, height: 1080 }),
    ['gpu-screen-recorder', '-w', 'DP-1', '-c', 'mp4', '-f', '60', '-k', 'h264', '-bm', 'cbr', '-q', '10000',
      '-a', 'default_output', '-o', '/v/Recording_x.mp4']);
  assert.equal(recordingCommand({ output: 'DP-1', path: 'x.mp4', settings }), null);
  assert.deepEqual(screenshotCommand({ output: 'DP-1', path: '/v/Screenshot_x.png' }), ['grim', '-t', 'png', '-o', 'DP-1', '/v/Screenshot_x.png']);
  assert.equal(screenshotCommand({ output: '', path: '/v/a.png' }), null);
  assert.equal(screenshotCommand({ output: 'DP-1', path: '/v/a.jpg' }), null);
});

test('quick saves offer the recorder\'s fixed stretches shorter than the buffer', () => {
  assert.equal(saveSignal(30), SIGRTMIN + 2);
  assert.equal(saveSignal(600), SIGRTMIN + 5);
  assert.equal(saveSignal(0), SIGUSR1, 'the whole buffer');
});

test('the overlay lists the newest captures of the clips folder', () => {
  const text = [
    '1700000010.5\t1000\t/v/Clips/Replay_2026-12-04_01-00-00.mp4',
    '1700000030.0\t2000\t/v/Clips/Video_2026-12-04_01-05-00.mp4',
    '1700000020.0\t300\t/v/Clips/Screenshot_2026-12-04_01-02-00.png',
    '1700000040.0\t5\t/v/Clips/notes.txt',
    '1700000050.0\t5\t/v/Clips/.partial.mp4',
    '1700000060.0\t5\t/v/Other/Replay.mp4',
    'garbage',
  ].join('\n');
  const list = parseCaptures(text, '/v/Clips', 10);
  assert.deepEqual(list.map(item => item.kind), ['recording', 'screenshot', 'clip']);
  assert.equal(list[0].modified, 1700000030000);
  assert.equal(list[0].bytes, 2000);
  assert.equal(parseCaptures(text, '/v/Clips', 1).length, 1);
  assert.equal(captureKind('/v/Recording_1.mp4'), 'recording');
  assert.equal(captureKind('/v/Replay_1.mkv'), 'clip');
  assert.equal(captureKind('/v/a.txt'), '');
  const thumb = thumbnailPath('/c/pentad/clips', list[2]);
  assert.match(thumb, /^\/c\/pentad\/clips\/[0-9a-f]+\.jpg$/);
  assert.notEqual(thumbnailPath('/c', Object.assign({}, list[2], { modified: 1 })), thumb, 'a changed file gets a new picture');
  assert.equal(thumbnailPath('/c', list[1]), '/v/Clips/Screenshot_2026-12-04_01-02-00.png');
});

test('clip pictures are made large enough to stay sharp on a 4K hub', () => {
  assert.ok(THUMBNAIL_WIDTH >= 1280);
  const argv = thumbnailCommand('/v/Clips/Replay_1.mp4', '/c/a.jpg');
  assert.ok(argv.includes('scale=' + THUMBNAIL_WIDTH + ':-2:flags=lanczos'), 'scaled down to the shown width, never up from a small one');
  assert.equal(argv[argv.indexOf('-q:v') + 1], '2', 'little JPEG loss');
  assert.equal(argv.at(-1), '/c/a.jpg');
});

test('a thumbnail already in the cache counts as made, whatever exit code ffmpeg uses for it', () => {
  assert.equal(thumbnailMade(0, ''), true);
  assert.equal(thumbnailMade(1, ''), true, 'older ffmpeg leaves with 1 when it will not overwrite');
  assert.equal(thumbnailMade(239, "File '/c/a.jpg' already exists. Exiting."), true, 'newer ffmpeg leaves with the EEXIST code');
  assert.equal(thumbnailMade(239, 'Invalid data found when processing input'), false);
  assert.equal(thumbnailMade(187, ''), false);
});

test('the clip editor hands trims, GIFs and vertical videos to the file tools', () => {
  const capture = { path: '/v/Clips/Replay #1.mp4', kind: 'clip', modified: 1, bytes: 42 };
  assert.deepEqual(clampRange(-3, 50, 30, 1), { start: 0, end: 30 });
  assert.deepEqual(clampRange(29.8, 30, 30, 1), { start: 29, end: 30 });
  assert.deepEqual(clampRange(5, 5.2, 30, 1), { start: 5, end: 6 });
  const trim = exportJob('trim', capture, { start: 2, end: 12.34 }, 30);
  assert.equal(trim.actionId, 'media.trim');
  assert.deepEqual(trim.options, { start: '2.0', end: '12.3', precise: 'yes' });
  assert.equal(trim.inputs[0].uri, 'file:///v/Clips/Replay%20%231.mp4');
  assert.equal(trim.source, 'clip');
  const gif = exportJob('gif', capture, { start: 0, end: 30 }, 30);
  assert.deepEqual(gif.options, { width: '480', fps: '15' }, 'the whole clip needs no window');
  assert.equal(exportJob('vertical', capture, { start: 1, end: 9 }, 30).actionId, 'media.vertical');
  assert.equal(exportJob('blur', capture, null, 30), null);
  assert.equal(exportJob('gif', { path: '/v/a.png', kind: 'screenshot' }, null, 0), null);
});

test('clips go to Clips in the Videos folder, or ~/Videos/Clips', () => {
  assert.equal(clipsDirectory('/home/a/Filme\n', '/home/a'), '/home/a/Filme/Clips');
  assert.equal(clipsDirectory('', '/home/a'), '/home/a/Videos/Clips');
  assert.equal(clipsDirectory('/home/a', '/home/a'), '/home/a/Videos/Clips', 'an unset folder reports the home folder');
  assert.equal(clipsDirectory('', ''), '');
});

test('Clips in the home folder stands in for a Videos folder that cannot be used', () => {
  assert.deepEqual(clipsDirectories('/mnt/drive/Videos', '/home/a'), ['/mnt/drive/Videos/Clips', '/home/a/Clips']);
  assert.deepEqual(clipsDirectories('', '/home/a/'), ['/home/a/Videos/Clips', '/home/a/Clips']);
  assert.deepEqual(clipsDirectories('/v', ''), ['/v/Clips']);
  assert.deepEqual(clipsDirectories('', ''), []);
});

test('the same problem is told once, and again when a key asked for it', () => {
  assert.equal(tellsFailure('No folder', '', false), true);
  assert.equal(tellsFailure('No folder', 'No folder', false), false);
  assert.equal(tellsFailure('Another problem', 'No folder', false), true);
  assert.equal(tellsFailure('No folder', 'No folder', true), true);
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

test('a saved clip shows in the island, stays longer and opens the clip editor on press', () => {
  const feedback = feedbackFor('replay', { ok: true, reason: 'ok', path: '/v/Clips/a.mp4', seconds: 30 });
  assert.deepEqual(feedback, { tone: 'success', title: 'Clip saved', detail: 'Last 30 s', path: '/v/Clips/a.mp4', edit: true });
  assert.equal(feedbackFor('replay', { ok: true, path: '/v/a.mp4', seconds: 300 }).detail, 'Last 5 min');
  const event = toolResultEvent(feedback);
  assert.equal(event.path, '/v/Clips/a.mp4');
  assert.equal(openablePath(event), '/v/Clips/a.mp4');
  assert.equal(editablePath(event), '/v/Clips/a.mp4');
  assert.equal(transientMs(event), FILE_RESULT_MS);
  assert.equal(transientFrom(event, 100).until, 100 + FILE_RESULT_MS);
  const view = activityPresentation(event);
  assert.equal(view.hoverTitle, 'Edit');
  assert.equal(view.hoverIcon, 'tools/content-cut');
  // A session recording edits too; a screenshot opens; a screen recording of an area plays.
  const recording = toolResultEvent(feedbackFor('game-record', { ok: true, path: '/v/Clips/Video_1.mp4' }));
  assert.equal(editablePath(recording), '/v/Clips/Video_1.mp4');
  assert.equal(feedbackFor('game-record', { ok: true }), null, 'a start is shown as the recording itself');
  const shot = toolResultEvent(feedbackFor('game-shot', { ok: true, path: '/v/Clips/Screenshot_1.png' }));
  assert.equal(shot.title, 'Screenshot saved');
  assert.equal(editablePath(shot), '');
  assert.equal(activityPresentation(shot).hoverTitle, 'Open');
  const area = toolResultEvent(feedbackFor('record', { ok: true, message: 'Recording stopped', path: '/v/r.mp4' }));
  assert.equal(activityPresentation(area).hoverTitle, 'Play');
  for (const reason of ['missing-grim', 'record-failed', 'no-screen'])
    assert.equal(feedbackFor('game-shot', { ok: false, reason }).tone, 'error', reason);
  // A result without a file keeps the short hold and opens nothing.
  const plain = toolResultEvent(feedbackFor('ocr', { ok: true, words: 2 }));
  assert.equal(openablePath(plain), '');
  assert.equal(transientMs(plain), TRANSIENT_MS);
  assert.equal(activityPresentation(plain).hoverIcon, undefined);
  // A failure never carries a file.
  assert.equal(toolResultEvent({ tone: 'error', title: 'x', path: '/v/a.mp4' }).path, undefined);
});

test('game capture keys are capture hotkeys where gamers expect them', () => {
  const keys = { 'capture-replay': 'Alt+F10', 'capture-game-record': 'Alt+F9', 'capture-game-screenshot': 'Alt+F1',
    'capture-game-mark': 'Alt+F8', 'capture-game-note': 'Alt+F7', 'game-overlay': 'Alt+Z' };
  for (const id of Object.keys(keys)) {
    const item = findAction(ACTIONS, id);
    assert.equal(item.group, 'capture', id);
    assert.equal(item.defaultKeys, keys[id], id);
    assert.equal(item.command, undefined, 'handled by FeatureShortcuts, not Desktop.command');
  }
  const used = ACTIONS.map(item => item.defaultKeys).filter(Boolean);
  assert.equal(new Set(used).size, used.length, 'no two defaults share a key');
});

test('game-only sound records the game\'s own streams and nothing else', () => {
  assert.equal(soundSource(undefined), 'default_output');
  assert.equal(soundSource([]), '');
  assert.equal(soundSource(['wine64-preloader', 'Cyberpunk2077.exe']), 'app:wine64-preloader|app:Cyberpunk2077.exe');
  assert.equal(soundSource(['bad|name', 'ok']), 'app:ok');
  const settings = replaySettings({ replayBuffer: true, replayAudioSource: 'game', replayMic: true });
  const game = replayCommand({ output: 'DP-1', directory: '/home/a/Videos/Clips', settings, width: 1920, height: 1080, apps: ['game.exe'] });
  assert.deepEqual(game.filter((part, index) => game[index - 1] === '-a'), ['app:game.exe', 'default_input']);
  const none = replayCommand({ output: 'DP-1', directory: '/home/a/Videos/Clips', settings, width: 1920, height: 1080, apps: [] });
  assert.deepEqual(none.filter((part, index) => none[index - 1] === '-a'), ['default_input'], 'no game: only the microphone');
  // Streams of the game and its children (Proton), not of Discord.
  const inputs = [
    { index: 1, properties: { 'application.process.id': '200', 'application.name': 'wine64-preloader', 'application.process.binary': 'game.exe' } },
    { index: 2, properties: { 'application.process.id': '300', 'application.name': 'Discord' } },
    { index: 3, properties: { 'application.process.id': '100', 'application.name': 'steam' } },
  ];
  const text = JSON.stringify(inputs) + '\n--\n100 1\n200 100\n300 1\n';
  assert.deepEqual(gameAudioApps(text, [100]), ['wine64-preloader', 'game.exe', 'steam']);
  assert.deepEqual(gameAudioApps(text, [200]), ['wine64-preloader', 'game.exe']);
  assert.deepEqual(gameAudioApps('not json', [200]), []);
});

test('captures sort into one folder per game, and the overlay lists them', () => {
  assert.equal(gameFolderName('Half-Life 2'), 'Half-Life 2');
  assert.equal(gameFolderName('AC/DC: Live\n'), 'AC DC: Live');
  assert.equal(gameFolderName('..'), '');
  assert.equal(gameFolderName('.hidden'), 'hidden');
  assert.equal(gameFolderName('x'.repeat(200)).length, 80);
  assert.deepEqual(sortedPlace('/v/Clips/Replay_1.mp4', '/v/Clips', 'Dota 2'), { folder: '/v/Clips/Dota 2', path: '/v/Clips/Dota 2/Replay_1.mp4' });
  assert.equal(sortedPlace('/v/Clips/Replay_1.mp4', '/v/Clips', ''), null, 'no game: stays');
  assert.equal(sortedPlace('/v/Clips/Dota 2/Replay_1.mp4', '/v/Clips', 'Dota 2'), null, 'already sorted');
  assert.deepEqual(moveCommand('/v/Clips/Replay_1.mp4', '/v/Clips/Dota 2').slice(-2), ['/v/Clips/Dota 2', '/v/Clips/Replay_1.mp4']);
  assert.ok(moveCommand('a', 'b')[2].includes('mv -n'), 'never replaces a file');
  assert.deepEqual(listCommand('/v/Clips').slice(0, 6), ['find', '/v/Clips', '-mindepth', '1', '-maxdepth', '2']);
  const listed = parseCaptures('3\t10\t/v/Clips/Dota 2/Replay_a.mp4\n2\t10\t/v/Clips/Replay_b.mp4\n1\t10\t/v/Clips/a/b/Replay_c.mp4\n', '/v/Clips', 10);
  assert.deepEqual(listed.map(item => item.game), ['Dota 2', '']);
});

test('the clips folder keeps to its size limit by deleting the oldest of Pentad\'s own captures', () => {
  const GB = 1e9;
  const captures = [
    { path: '/c/Replay_1.mp4', modified: 1, bytes: 4 * GB },
    { path: '/c/my-edit.mp4', modified: 2, bytes: 4 * GB },
    { path: '/c/Replay_0-trimmed.mp4', modified: 0, bytes: 0 },
    { path: '/c/Game/Video_2.mp4', modified: 3, bytes: 4 * GB },
    { path: '/c/Replay_4.mp4', modified: 4, bytes: 4 * GB },
  ];
  assert.deepEqual(pruneList(captures, 0), [], 'no limit');
  assert.deepEqual(pruneList(captures, 10), ['/c/Replay_1.mp4', '/c/Game/Video_2.mp4']);
  assert.deepEqual(pruneList(captures, 1), ['/c/Replay_1.mp4', '/c/Game/Video_2.mp4'], 'the newest and the person\'s own files stay');
});

test('a clip copies as a file, fits in 10 MB for chat, and a save can make a sound', () => {
  assert.deepEqual(copyCommand('/v/Clips/My clip #1.mp4'), ['wl-copy', '--type', 'text/uri-list', 'file:///v/Clips/My%20clip%20%231.mp4\r\n']);
  const job = exportJob('share', { path: '/v/Clips/Replay_1.mp4', kind: 'clip', bytes: 5 }, { start: 2, end: 12 }, 30);
  assert.equal(job.actionId, 'media.fit');
  assert.deepEqual(job.options, { start: '2.0', end: '12.0', size: '10' });
  assert.equal(exportJob('share', { path: '/v/Clips/Shot.png', kind: 'screenshot' }, null, 0), null);
});

test('the recorder says what the card can encode, and an unsupported codec falls back to H.264', () => {
  const amd = parseRecorderInfo('WARNING: radv is not a conformant Vulkan implementation\nsection=system_info\ndisplay_server|wayland\nsupports_app_audio|yes\n'
    + 'section=gpu_info\nvendor|amd\ncard_path|/dev/dri/card1\nsection=video_codecs\nh264\nh264_software\nhevc\nhevc_hdr\nav1\nav1_vulkan\n'
    + 'section=video_yuv444\nh264_software\nsection=capture_options\nDP-1|2560x1440\nportal\n');
  assert.equal(amd.vendor, 'amd');
  assert.equal(amd.appAudio, true);
  assert.deepEqual(amd.codecs, ['h264', 'h264_software', 'hevc', 'hevc_hdr', 'av1', 'av1_vulkan']);
  const gtx = parseRecorderInfo('section=system_info\nsupports_app_audio|no\nsection=gpu_info\nvendor|nvidia\nsection=video_codecs\nh264\nhevc\n');
  assert.equal(gtx.vendor, 'nvidia');
  assert.equal(gtx.appAudio, false);
  assert.equal(usableCodec('av1', gtx.codecs), 'h264');
  assert.equal(usableCodec('hevc', gtx.codecs), 'hevc');
  assert.equal(usableCodec('av1', null), 'av1', 'nothing known: the choice stands');
  assert.equal(usableCodec('h264', ['hevc']), 'hevc');
  assert.deepEqual(parseRecorderInfo('').codecs, null);
});

test('a vertical video can keep the whole picture over a blurred copy', async () => {
  const { exportJob } = await import('../../quickshell/logic/instant-replay.mjs');
  const clip = { path: '/c/Replay_1.mp4', kind: 'clip', bytes: 10 };
  const whole = exportJob('verticalWhole', clip, null, 0);
  assert.equal(whole.actionId, 'media.vertical');
  assert.equal(whole.options.fit, 'blur');
  assert.equal(exportJob('vertical', clip, null, 0).options.fit, undefined, 'the plain one still crops');
});

test('a vertical video carries the person\'s marks and the game whose logo goes on them', async () => {
  const { exportJob } = await import('../../quickshell/logic/instant-replay.mjs');
  const clip = { path: '/c/Counter-Strike 2/Replay_1.mp4', kind: 'clip', bytes: 10, game: 'Counter-Strike 2' };
  // Where the marks go is the person's layout (interface.videoMarks), read by the helper itself.
  assert.deepEqual(exportJob('vertical', clip, null, 0, true).options, { marks: 'on', game: 'Counter-Strike 2' });
  assert.equal(exportJob('verticalWhole', clip, null, 0).options.marks, 'on', 'marked unless asked not to be');
  assert.deepEqual(exportJob('vertical', clip, null, 0, false).options, { marks: 'off' });
  assert.equal(exportJob('vertical', { path: '/c/Replay_2.mp4', kind: 'clip' }, null, 0, true).options.game, undefined);
  assert.equal(exportJob('share', clip, null, 0, true).options.marks, undefined, 'only vertical videos are marked');
});

test('a vertical video takes the person\'s title, tidied and cut to two lines\' worth', async () => {
  const { exportJob, TITLE_MAX } = await import('../../quickshell/logic/instant-replay.mjs');
  const clip = { path: '/c/Replay_1.mp4', kind: 'clip', bytes: 10 };
  assert.equal(exportJob('vertical', clip, null, 0, 'off', '  ace   on\nmirage ').options.title, 'ace on mirage');
  assert.equal(exportJob('verticalWhole', clip, null, 0, 'hallmark', 'x'.repeat(200)).options.title.length, TITLE_MAX);
  assert.equal(exportJob('vertical', clip, null, 0, 'edge', '   ').options.title, undefined);
  assert.equal(exportJob('trim', clip, null, 0, 'edge', 'clutch').options.title, undefined, 'only vertical videos carry it');
});

test('a screenshot is copied as the picture itself, so a chat pastes the image', async () => {
  const { copyCommand } = await import('../../quickshell/logic/instant-replay.mjs');
  assert.deepEqual(copyCommand('/v/Clips/Shot 1.png'), ['sh', '-c', 'exec wl-copy --type "$1" < "$2"', 'sh', 'image/png', '/v/Clips/Shot 1.png']);
  assert.equal(copyCommand('/v/a.JPG')[4], 'image/jpeg');
  assert.equal(copyCommand('/v/a.webp')[4], 'image/webp');
});

test('a held gamepad arrow moves faster through a clip', async () => {
  const { nudgeSeconds } = await import('../../quickshell/logic/instant-replay.mjs');
  assert.equal(nudgeSeconds(0, true), 0.1);
  assert.equal(nudgeSeconds(5, true), 0.5);
  assert.equal(nudgeSeconds(15, true), 2);
  assert.equal(nudgeSeconds(0, false), 1);
  assert.equal(nudgeSeconds(6, false), 5);
  assert.equal(nudgeSeconds(30, false), 20);
  assert.equal(nudgeSeconds(undefined, false), 1);
});

test('the next picture skips videos, and the ends give null', async () => {
  const { neighbourCapture } = await import('../../quickshell/logic/instant-replay.mjs');
  const list = [
    { path: '/a.png', kind: 'screenshot' }, { path: '/b.mp4', kind: 'clip' },
    { path: '/c.png', kind: 'screenshot' }, { path: '/d.mp4', kind: 'recording' },
  ];
  assert.equal(neighbourCapture(list, '/a.png', 1).path, '/c.png');
  assert.equal(neighbourCapture(list, '/c.png', -1).path, '/a.png');
  assert.equal(neighbourCapture(list, '/c.png', 1), null);
  assert.equal(neighbourCapture(list, '/b.mp4', 1).path, '/d.mp4');
  assert.equal(neighbourCapture(list, '/x', 1), null);
  assert.equal(neighbourCapture(null, '/a.png', 1), null);
});

test('the hub lists the exports of the open clip while they are made, and the finished ones for a while', () => {
  const capture = { path: '/v/Clips/Replay #1.mp4', kind: 'clip', bytes: 10 };
  const job = (id, kind, state, extra) => Object.assign({ id, state, finishedAt: 0, outputs: [], reason: '' }, exportJob(kind, capture, null, 0), extra || {});
  const other = Object.assign(job('x', 'gif', 'running'), { inputs: [{ uri: 'file:///v/Clips/other.mp4' }] });
  const now = 1000000;
  const jobs = [
    job('a', 'trim', 'done', { finishedAt: now - EXPORT_SHOWN_MS - 1 }),
    job('b', 'share', 'failed', { finishedAt: now - 10, reason: 'No ffmpeg' }),
    job('c', 'verticalWhole', 'done', { finishedAt: now - 5, outputs: [{ uri: 'file:///v/Clips/Replay%20%231%20vertical.mp4' }] }),
    job('d', 'gif', 'cancelled', { finishedAt: now }),
    job('e', 'vertical', 'running'),
    job('f', 'gif', 'queued'),
    other,
    Object.assign(job('g', 'gif', 'running'), { source: 'panel' }),
  ];
  assert.equal(exportKind(jobs[2]), 'verticalWhole');
  assert.equal(exportKind(jobs[4]), 'vertical');
  assert.equal(exportKind(jobs[7]), '', 'only jobs the hub started');
  const shown = clipExports(jobs, capture.path, { e: 0.42 }, now, 5);
  assert.deepEqual(shown.map(item => [item.id, item.kind, item.state]),
    [['f', 'gif', 'waiting'], ['e', 'vertical', 'working'], ['c', 'verticalWhole', 'done'], ['b', 'share', 'failed']]);
  assert.equal(shown[0].progress, -1);
  assert.equal(shown[1].progress, 0.42);
  assert.equal(shown[2].output, '/v/Clips/Replay #1 vertical.mp4');
  assert.equal(shown[3].reason, 'No ffmpeg');
  assert.equal(clipExports(jobs, capture.path, {}, now).length, 3, 'three at most by default');
  assert.deepEqual(clipExports(jobs, '', {}, now), []);
  assert.equal(activeExport(jobs, capture.path, 'vertical', { e: 0.5 }).progress, 0.5);
  assert.equal(activeExport(jobs, capture.path, 'verticalWhole', {}), null, 'a finished one is not being made');
});

test('files the hub made from a clip are known by their names, and a GIF is shown as a picture', () => {
  assert.equal(captureKind('/v/Clips/CS2/Replay_1.gif'), 'gif');
  assert.equal(isPicture('gif'), true);
  assert.equal(isPicture('clip'), false);
  assert.equal(madeAs('/v/Clips/CS2/Replay_1-vertical.mp4'), 'vertical');
  assert.equal(madeAs('/v/Clips/CS2/Replay_1-vertical (2).mp4'), 'vertical');
  assert.equal(madeAs('/v/Clips/Replay_1-10mb.mp4'), 'share');
  assert.equal(madeAs('/v/Clips/Replay_1-trimmed.mkv'), 'trim');
  assert.equal(madeAs('/v/Clips/Replay_1.gif'), 'gif');
  assert.equal(madeAs('/v/Clips/Replay_1.mp4'), '');
  assert.equal(exportJob('vertical', { path: '/v/a.gif', kind: 'gif' }, null, 0), null, 'a GIF is not cut again');
  assert.equal(parseCaptures('1\t5\t/v/Clips/CS2/Replay_1.gif\n', '/v/Clips', 10)[0].kind, 'gif');
});

test('revealCommand selects the file in the file manager, else opens its folder', () => {
  const argv = revealCommand('/home/a/Videos/Clips/My Game/Replay_1#2.mp4');
  assert.equal(argv[0], 'sh');
  assert.match(argv[2], /FileManager1\.ShowItems "array:string:\$1"/);
  assert.match(argv[2], /\|\| exec xdg-open "\$2"$/);
  assert.equal(argv[4], 'file:///home/a/Videos/Clips/My%20Game/Replay_1%232.mp4');
  assert.equal(argv[5], '/home/a/Videos/Clips/My Game');
  assert.equal(revealCommand('/Replay.mp4')[5], '/');
  assert.deepEqual(revealCommand(''), []);
  assert.deepEqual(revealCommand('relative.mp4'), []);
});

test('versionKey ties every export of a clip to that clip', () => {
  for (const name of ['Replay_1.mp4', 'Replay_1-trimmed.mp4', 'Replay_1-vertical.mp4', 'Replay_1-10mb.mp4', 'Replay_1.gif',
    'Replay_1-trimmed-vertical (2).mp4', 'Replay_1 (3).gif'])
    assert.equal(versionKey('/c/CS2/' + name), '/c/CS2/Replay_1');
  assert.notEqual(versionKey('/c/CS2/Replay_1.mp4'), versionKey('/c/Replay_1.mp4'));
  assert.notEqual(versionKey('/c/Replay_10.mp4'), versionKey('/c/Replay_1.mp4'));
});

test('groupVersions folds versions into the clip, original first, newest member sets the order', () => {
  const captures = [
    { path: '/c/Replay_1.gif', kind: 'gif', modified: 6 },
    { path: '/c/Replay_1-vertical.mp4', kind: 'clip', modified: 5 },
    { path: '/c/Shot.png', kind: 'screenshot', modified: 4 },
    { path: '/c/Replay_2.mp4', kind: 'clip', modified: 3 },
    { path: '/c/Replay_1.mp4', kind: 'clip', modified: 1 },
  ];
  const groups = groupVersions(captures);
  assert.deepEqual(groups.map(group => [group.lead.path, group.versions.length]),
    [['/c/Replay_1.mp4', 3], ['/c/Shot.png', 1], ['/c/Replay_2.mp4', 1]]);
  assert.deepEqual(versionsOf(captures, '/c/Replay_1.gif').map(item => item.path),
    ['/c/Replay_1.mp4', '/c/Replay_1.gif', '/c/Replay_1-vertical.mp4']);
  // The original gone: the newest version leads.
  assert.equal(groupVersions(captures.filter(item => item.path !== '/c/Replay_1.mp4'))[0].lead.path, '/c/Replay_1.gif');
  assert.deepEqual(versionsOf(captures, '/c/Shot.png'), []);
});

test('trashCommand moves only an absolute path to the trash', () => {
  assert.deepEqual(trashCommand('/c/-x.mp4'), ['gio', 'trash', '--', '/c/-x.mp4']);
  assert.deepEqual(trashCommand('x.mp4'), []);
});

test('a buffer of an hour or two keeps the whole session on the disk', () => {
  const hour = replaySettings({ replayBuffer: true, replayLength: 3600, replayQuality: 'standard', replayFps: 30 });
  assert.equal(hour.seconds, 3600);
  assert.equal(bufferStorage(hour, 1280, 720), 'disk');
  assert.equal(bufferStorage(replaySettings({ replayBuffer: true, replayLength: 30 }), 1920, 1080), 'ram');
  assert.equal(formatLength(3600), '1 h');
  assert.equal(formatLength(7200), '2 h');
  assert.equal(saveTimeoutMs(0), 15000);
  assert.equal(saveTimeoutMs(7200), 15000 + 144000);
  assert.equal(parseDocument('interface', JSON.stringify({ replayLength: 7200 })).ok, true);
});


test('replay labels add detail only to collisions and preserve exact paths for routing', () => {
  const items = [
    { path: '/private/a.mp4', label: 'Atlas · 10:42', clues: ['10:42:50'] },
    { path: '/private/b.mp4', label: 'Atlas · 10:42', clues: ['10:42:05'] },
    { path: '/private/c.mp4', label: 'Atlas · 10:43', clues: ['10:43:17'] },
    { path: '/private/d.mp4', label: 'Track · 10:42', clues: ['10:42:50'] },
  ];
  const notes = replayLabelNotes(items, item => item.label, item => item.clues, index => 'Capture ' + index);
  assert.deepEqual(Object.entries(notes), [['/private/a.mp4', '10:42:50'], ['/private/b.mp4', '10:42:05']]);
  assert.ok(Object.values(notes).every(label => !label.includes('/')));
});

test('same-kind versions pick readable unique metadata before numbered fallbacks', () => {
  const items = [
    { path: '/private/q.mp4', label: 'Original', clues: [] },
    { path: '/private/t1.mp4', label: 'Trimmed', clues: ['5 MB', '10:45:15'] },
    { path: '/private/t2.mp4', label: 'Trimmed', clues: ['5 MB', '10:45:15'] },
    { path: '/private/t3.mp4', label: 'Trimmed', clues: ['5 MB', '10:45:17'] },
    { path: '/private/t4.mp4', label: 'Trimmed', clues: ['11 MB', '10:45:15'] },
    { path: '/private/a1.mp4', label: 'Vertical', clues: ['', ''] },
    { path: '/private/a2.mp4', label: 'Vertical', clues: ['', ''] },
  ];
  const notes = replayLabelNotes(items, item => item.label, item => item.clues, index => 'Version ' + index);
  assert.equal(notes['/private/q.mp4'], undefined, 'the unique original has no added noise');
  assert.equal(notes['/private/t4.mp4'], '11 MB');
  assert.equal(notes['/private/t3.mp4'], '10:45:17');
  assert.equal(notes['/private/t1.mp4'], '5 MB  ·  Version 1');
  assert.equal(notes['/private/t2.mp4'], '5 MB  ·  Version 2');
  assert.equal(notes['/private/a1.mp4'], 'Version 1');
  assert.equal(notes['/private/a2.mp4'], 'Version 2');
  assert.equal(items[0].label,'Original');
});


test('a repeated version switch can keep the same group key, including a dotted clip name', () => {
  const paths = ['/v/Atlas.v2.mp4', '/v/Atlas.v2-trimmed.mp4', '/v/Atlas.v2-trimmed (2).mp4', '/v/Atlas.mp4'];
  const captures = paths.map((path, index) => ({ path, modified: index, kind: 'clip' }));
  const key = versionKey(paths[0]);
  assert.equal(key, '/v/Atlas.v2');
  assert.equal(versionKey(paths[2]), key);
  assert.deepEqual(versionsForKey(captures, key).map(item => item.path), [paths[0], paths[2], paths[1]]);
  assert.deepEqual(versionsOf(captures, paths[2]), versionsForKey(captures, key));
});

test('a stretch is cut out of a saved clip by its distance from the end', () => {
  assert.deepEqual(cutCommand('/h/pentad_clip_cut.py', '/c/Replay_x.mp4', { back: 40.25, length: 15, end: 1800000000000.4 }),
    ['python3', '/h/pentad_clip_cut.py', '/c/Replay_x.mp4', '--back', '40.250', '--length', '15.000', '--end', '1800000000000']);
  assert.equal(cutCommand('/h/x.py', '/c/a.mp4', { back: 5, length: 15, end: 1 }), null);
  assert.equal(cutCommand('', '/c/a.mp4', { back: 20, length: 15, end: 1 }), null);
  assert.equal(cutPath('{"ok": true, "path": "/c/Replay_y.mp4"}', '/c'), '/c/Replay_y.mp4');
  assert.equal(cutPath('{"ok": true, "path": "/etc/y.mp4"}', '/c'), '');
  assert.equal(cutPath('{"ok": false, "reason": "gone"}', '/c'), '');
  assert.equal(cutPath('Traceback', '/c'), '');
});
