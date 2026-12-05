import test from 'node:test';
import assert from 'node:assert/strict';
import {
  addPlayTime, advanceHighlights, dayOf, downloadActivity, highlightSeconds, hubDefaults, hubSettings,
  idleTracker, keepSpans, keyFromClass, mixChanges, parseDownloadProgress, parseGsi, parseKeys, parsePlayTime,
  playTotals, redactions, reelClips, reelJob, sessionSummary, shiftDay, temperatureStats, validateHub, withSpan,
} from '../../quickshell/logic/game-hub.mjs';
import { LENGTHS, SAVE_WINDOWS } from '../../quickshell/logic/instant-replay.mjs';
import {
  graphicsSettings, profileSummary, refreshTarget, replayLengths, shellProfile, validGameProfiles, withGameProfile,
} from '../../quickshell/logic/game-graphics.mjs';
import { effectiveRule, validRules, withRule } from '../../quickshell/logic/notification-focus.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

test('the hub settings have defaults and refuse wrong values', () => {
  assert.doesNotThrow(() => validateHub(Object.assign({}, hubDefaults)));
  assert.throws(() => validateHub(Object.assign({}, hubDefaults, { gameHighlights: '2k' })));
  assert.throws(() => validateHub(Object.assign({}, hubDefaults, { replayPrivacy: 'yes' })));
  assert.equal(hubSettings({}).highlights, '3k');
  assert.equal(hubSettings({ gameHighlights: 'ace', gameSummary: false }).summary, false);
  assert.equal(parseDocument('interface', JSON.stringify({ gameHighlights: 'nope' })).ok, false);
});

test('a game profile also keeps the replay length, refresh rate and sound levels', () => {
  assert.deepEqual(replayLengths, LENGTHS);
  assert.equal(validGameProfiles({ 'steam-730': { replayLength: 60, refresh: 'max', voiceLevel: 50, musicLevel: 0 } }), true);
  assert.equal(validGameProfiles({ 'steam-730': { replayLength: 45 } }), false);
  assert.equal(validGameProfiles({ 'steam-730': { refresh: 59 } }), false);
  assert.equal(validGameProfiles({ 'steam-730': { voiceLevel: 33 } }), false);
  let profiles = withGameProfile({}, 'steam-730', 'refresh', 240);
  profiles = withGameProfile(profiles, 'steam-730', 'musicLevel', 25);
  assert.deepEqual(profiles, { 'steam-730': { refresh: 240, musicLevel: 25 } });
  const settings = graphicsSettings({ gameProfiles: profiles });
  assert.deepEqual(shellProfile(settings, 'steam-730'), { replayLength: 0, refresh: 240, voiceLevel: -1, musicLevel: 25 });
  assert.deepEqual(shellProfile(settings, 'steam-1'), { replayLength: 0, refresh: '', voiceLevel: -1, musicLevel: -1 });
  assert.deepEqual(profileSummary({ replayLength: 120, refresh: 'max', voiceLevel: 50 }).map(part => part.text),
    ['Replay {length}', 'Fastest refresh', 'Voice {percent}%']);
});

test('the refresh rate for a game is the fastest mode at the screen size, or the one at or below the choice', () => {
  const output = { width: 2560, height: 1440, refresh: 144, modes: [
    { width: 2560, height: 1440, refresh: 300 }, { width: 2560, height: 1440, refresh: 240 }, { width: 2560, height: 1440, refresh: 144 },
    { width: 2560, height: 1440, refresh: 60 }, { width: 1920, height: 1080, refresh: 360 }] };
  assert.equal(refreshTarget(output, 'max'), 300);
  assert.equal(refreshTarget(output, 240), 240);
  assert.equal(refreshTarget(output, 165), 0);
  assert.equal(refreshTarget(output, 280), 240);
  assert.equal(refreshTarget(Object.assign({}, output, { refresh: 300 }), 'max'), 0);
  assert.equal(refreshTarget(output, ''), 0);
});

test('calls and chosen apps pass automatic Do not disturb', () => {
  assert.equal(validRules({ discord: 'through' }), true);
  assert.deepEqual(withRule({}, 'discord', 'through'), { discord: 'through' });
  assert.equal(effectiveRule({}, { app: 'Phone', category: 'call.incoming' }, true), 'through');
  assert.equal(effectiveRule({}, { app: 'Phone', category: 'x-gnome.call' }, true), 'through');
  assert.equal(effectiveRule({}, { app: 'Phone', category: 'callback' }, true), 'show');
  assert.equal(effectiveRule({}, { app: 'Phone', category: 'call' }, false), 'show');
  assert.equal(effectiveRule({ phone: 'quiet' }, { app: 'Phone', category: 'call' }, true), 'quiet');
});

test('games are found by window class or by the key their process was started with', () => {
  assert.equal(keyFromClass('steam_app_730'), 'steam-730');
  assert.equal(keyFromClass('cs2'), '');
  assert.deepEqual(parseKeys('{"123":"steam-730","45":"","x":"y"}'), { 123: 'steam-730', 45: '' });
  assert.deepEqual(parseKeys('nope'), {});
});

test('voice chat and music are set to the game\'s levels once each', () => {
  const streams = [{ id: '1', app: 'discord' }, { id: '2', app: 'spotify' }, { id: '3', app: 'firefox' }];
  const roleOf = stream => ({ discord: 'voice', spotify: 'music' })[stream.app] || '';
  assert.deepEqual(mixChanges(streams, { voiceLevel: 50, musicLevel: 0 }, [], roleOf), [{ id: '1', volume: 0.5 }, { id: '2', volume: 0 }]);
  assert.deepEqual(mixChanges(streams, { voiceLevel: 50, musicLevel: -1 }, ['1'], roleOf), []);
});

const payload = (round, kills, extra = {}) => ({
  auth: { token: 'abc' }, provider: { appid: 730, steamid: '7' },
  map: { phase: 'live', round }, round: { phase: extra.phase || 'live' },
  player: { steamid: extra.spectating ? '8' : '7', state: { round_kills: kills, health: extra.health === undefined ? 100 : extra.health },
    match_stats: { mvps: extra.mvps || 0 } },
});

test('only the playing person\'s CS2 state with the token counts', () => {
  assert.equal(parseGsi(payload(3, 1), 'other'), null);
  assert.equal(parseGsi(Object.assign(payload(3, 1), { provider: { appid: 570 } }), 'abc'), null);
  assert.equal(parseGsi(payload(3, 1, { spectating: true }), 'abc').own, false);
  assert.deepEqual(parseGsi(payload(3, 2), 'abc'), { own: true, live: true, roundNumber: 3, roundPhase: 'live', roundKills: 2, mvps: 0, health: 100 });
});

test('a multi-kill is saved once it settles, the round ends, or the player dies', () => {
  const settings = hubSettings({ gameHighlights: '3k' });
  let tracker = idleTracker();
  const step = (facts, now) => {
    const result = advanceHighlights(tracker, parseGsi(facts, 'abc'), now, settings);
    tracker = result.tracker;
    return result.save;
  };
  assert.equal(step(payload(4, 1), 10000), null);
  assert.equal(step(payload(4, 2), 14000), null);
  assert.equal(step(payload(4, 3), 20000), null);
  assert.equal(step(payload(4, 3), 23000), null);
  const save = step(payload(4, 3), 26000);
  assert.deepEqual(save, { label: '3k', kills: 3, seconds: 22 });
  assert.equal(step(payload(4, 4), 27000), null, 'one clip per round');
  // A new round starts over; dying ends the wait.
  assert.equal(step(payload(5, 3), 40000), null);
  assert.equal(step(payload(5, 3, { health: 0 }), 41000).label, '3k');
  // Spectating never saves.
  tracker = idleTracker();
  assert.equal(step(payload(6, 5, { spectating: true, phase: 'over' }), 50000), null);
});

test('an ace and an MVP round', () => {
  let result = advanceHighlights(idleTracker(), parseGsi(payload(1, 5, { phase: 'over' }), 'abc'), 1000, hubSettings({ gameHighlights: 'ace' }));
  assert.equal(result.save.label, 'ace');
  const mvp = hubSettings({ gameHighlights: 'ace', gameHighlightMvp: true });
  result = advanceHighlights(idleTracker(), parseGsi(payload(2, 0), 'abc'), 1000, mvp);
  result = advanceHighlights(result.tracker, parseGsi(payload(2, 1), 'abc'), 2000, mvp);
  result = advanceHighlights(result.tracker, parseGsi(payload(2, 1, { mvps: 1, phase: 'over' }), 'abc'), 9000, mvp);
  assert.equal(result.save.label, 'mvp');
});

test('a highlight is saved with the shortest fixed stretch that covers it', () => {
  assert.equal(highlightSeconds(19, SAVE_WINDOWS, 120), 30);
  assert.equal(highlightSeconds(45, SAVE_WINDOWS, 120), 60);
  assert.equal(highlightSeconds(45, SAVE_WINDOWS, 60), 0);
  assert.equal(highlightSeconds(5, SAVE_WINDOWS, 30), 10);
});

test('graphics card temperatures are averaged', () => {
  assert.deepEqual(temperatureStats([60, 70, 80, 0, 'x']), { average: 70, peak: 80 });
  assert.equal(temperatureStats([]), null);
});

test('the summary needs a minute of play and says only what is known', () => {
  assert.equal(sessionSummary({ title: 'CS2', played: 30 }), null);
  assert.deepEqual(sessionSummary({ title: 'CS2', played: 3600, captures: 2, highlights: 1 }),
    { kind: 'game-summary', title: 'CS2', played: 3600, captures: 2, highlights: 1 });
  assert.deepEqual(sessionSummary({ title: 'CS2', played: 3600, frames: { fps: 250, low1: 140 }, temperature: { average: 70, peak: 81 } }),
    { kind: 'game-summary', title: 'CS2', played: 3600, captures: 0, highlights: 0, fps: 250, low1: 140, temperature: 70, peak: 81 });
});

test('play time is kept per game and day for 60 days', () => {
  let history = parsePlayTime('{"games":{"steam-730":{"title":"CS2","days":{"2026-09-01":100,"bad":5}}}}');
  assert.deepEqual(history.games['steam-730'].days, { '2026-09-01': 100 });
  history = addPlayTime(history, 'steam-730', 'Counter-Strike 2', '2026-12-05', 600);
  history = addPlayTime(history, 'steam-730', 'Counter-Strike 2', '2026-12-05', 60);
  history = addPlayTime(history, 'steam-730', 'Counter-Strike 2', '2026-12-01', 3600);
  assert.deepEqual(history.games['steam-730'].days, { '2026-12-05': 660, '2026-12-01': 3600 });
  assert.deepEqual(playTotals(history, 'steam-730', '2026-12-05'), { today: 660, week: 4260 });
  assert.deepEqual(playTotals(history, 'steam-1', '2026-12-05'), { today: 0, week: 0 });
  assert.equal(shiftDay('2026-03-01', -1), '2026-02-28');
  assert.equal(dayOf(new Date(2026, 0, 9)), '2026-01-09');
  assert.deepEqual(parsePlayTime('nope'), { games: {} });
});

test('Steam downloads show their progress on the island', () => {
  const progress = parseDownloadProgress(JSON.stringify({ steam: true,
    downloading: [{ appid: '730', title: 'Counter-Strike 2', done: 25, total: 100, phase: 'update' }, { appid: 'x' }],
    shaders: [{ appid: '570', title: 'Dota 2' }] }));
  assert.equal(progress.downloading.length, 1);
  assert.deepEqual(downloadActivity(progress), { title: 'Counter-Strike 2', count: 1, progress: 0.25, shaders: false, done: 25, total: 100 });
  assert.deepEqual(downloadActivity({ downloading: [], shaders: progress.shaders }),
    { title: 'Dota 2', count: 1, progress: null, shaders: true, done: 0, total: 0 });
  assert.equal(downloadActivity({ downloading: [], shaders: [] }), null);
  assert.deepEqual(parseDownloadProgress('x'), { steam: false, downloading: [], shaders: [] });
});

test('the highlights of the day join today\'s clips in order', () => {
  const now = new Date(2026, 11, 5, 23, 0).getTime();
  const today = new Date(2026, 11, 5, 20, 0).getTime();
  const captures = [
    { path: '/c/Replay_2.mp4', kind: 'clip', modified: today + 2000, bytes: 1 },
    { path: '/c/Replay_1.mp4', kind: 'clip', modified: today + 1000, bytes: 1 },
    { path: '/c/Recording_1.mp4', kind: 'recording', modified: today },
    { path: '/c/Replay_0.mp4', kind: 'clip', modified: today - 86400000 },
    { path: '/c/Highlights_2026-12-05.mp4', kind: 'clip', modified: today + 3000 },
  ];
  const clips = reelClips(captures, now);
  assert.deepEqual(clips.map(clip => clip.path), ['/c/Replay_1.mp4', '/c/Replay_2.mp4']);
  const job = reelJob(clips, path => 'file://' + path, now);
  assert.equal(job.actionId, 'media.reel');
  assert.equal(job.options.name, 'Highlights_2026-12-05');
  assert.equal(job.inputs.length, 2);
  assert.equal(reelJob(clips.slice(0, 1), path => path, now), null);
});

test('private surfaces are blurred only where and while they showed', () => {
  let spans = withSpan([], 'popups:DP-1', { output: 'DP-1', x: 2100, y: 60, width: 440, height: 300 }, 10000);
  assert.equal(withSpan(spans, 'popups:DP-1', { output: 'DP-1', x: 2100, y: 60, width: 440, height: 300 }, 11000), spans);
  spans = withSpan(spans, 'popups:DP-1', null, 14000);
  spans = withSpan(spans, 'polkit:HDMI-A-1', { output: 'HDMI-A-1', x: 0, y: 0, width: 1920, height: 1080 }, 15000);
  assert.deepEqual(redactions(spans, 'DP-1', 0, 30000), [{ from: 9.4, to: 14.6, x: 2100, y: 60, width: 440, height: 300 }]);
  assert.deepEqual(redactions(spans, 'DP-1', 20000, 30000), []);
  assert.equal(redactions(spans, 'HDMI-A-1', 0, 30000)[0].to, 30);
  assert.equal(keepSpans(spans, 2000000, 60000).length, 1);
});
