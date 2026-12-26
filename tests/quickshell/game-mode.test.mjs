import assert from 'node:assert/strict';
import test from 'node:test';
import {
  advanceGame, enterEffects, gameDefaults, gamemodeCommand, parseSyncOptions, syncChanges, syncCommands,
  syncReadCommand, tearingWindowCommand, gameElapsedSeconds, gameKey, gameReason, gameSettings, gamePresence, gameStateText, heldSince,
  idleGame, isPlayWorkspace, knownGames, playSpaceMove, playSpaceReturn, stepGame, trackGames, validGameRules, withGameRule,
} from '../../quickshell/logic/game-mode.mjs';
import { configureGameRules, isRecognizedGameClass } from '../../quickshell/logic/game-identification.mjs';
import { focusState, focusSettings } from '../../quickshell/logic/notification-focus.mjs';
import { activityPresentation, islandActivity } from '../../quickshell/logic/island-activities.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

test('a game is found by the first rule that matches, and fullscreen alone is never one', () => {
  assert.equal(gameReason({ class: 'steam_app_1245620' }), 'steam');
  assert.equal(gameReason({ class: 'gamescope' }), 'gamescope');
  assert.equal(gameReason({ class: 'firefox', contentType: 'game' }), 'content-type');
  assert.equal(gameReason({ class: 'cs2' }), 'known');
  assert.equal(gameReason({ class: 'supertuxkart' }, { categories: ['Game', 'ArcadeGame'] }), 'category');
  assert.equal(gameReason({ class: 'mpv', fullscreen: 2 }), '', 'a film is not a game');
  assert.equal(gameReason({ class: 'mpv', contentType: 'video' }), '');
  assert.equal(gameReason(null), '');
});

test('a launcher is not a game, although its desktop entry has the category', () => {
  for (const name of ['heroic', 'net.lutris.Lutris', 'steam', 'EpicGamesLauncher', 'goverlay', 'io.github.Faugus.faugus-launcher'])
    assert.equal(gameReason({ class: name }, { categories: ['Game'] }), '', name);
  assert.equal(gameReason({ class: 'heroic' }, { categories: ['Game'], rules: { heroic: 'game' } }), 'rule', 'the person decides');
  assert.equal(gameReason({ class: 'steam_app_10' }, { categories: ['Game'] }), 'steam');
});

test("the person's rule wins in both directions", () => {
  const rules = { 'steam_app_10': 'never', 'my-emulator': 'game' };
  assert.equal(gameReason({ class: 'steam_app_10', contentType: 'game' }, { rules }), '');
  assert.equal(gameReason({ class: 'My-Emulator' }, { rules }), 'rule');
  assert.equal(gameReason({ class: 'other', initialClass: 'my-emulator' }, { rules }), 'rule');

  assert.deepEqual(withGameRule({}, ' Blender ', 'game'), { blender: 'game' });
  assert.deepEqual(withGameRule({ blender: 'game' }, 'blender', 'auto'), {});
  assert.deepEqual(withGameRule({ a: 'game' }, '', 'never'), { a: 'game' });
  assert.equal(validGameRules({ a: 'game', b: 'never' }), true);
  for (const bad of [null, [], { a: 'auto' }, { A: 'game' }, { '': 'game' }]) assert.equal(validGameRules(bad), false);
  assert.equal(gameKey('  Steam_App_1 '), 'steam_app_1');
});

test('the overview and the switcher follow the same rules as the mode', () => {
  try {
    configureGameRules({ 'my-emulator': 'game', cs2: 'never' });
    assert.equal(isRecognizedGameClass('My-Emulator'), true);
    assert.equal(isRecognizedGameClass('cs2'), false);
    assert.equal(isRecognizedGameClass('gamescope'), true);
  } finally { configureGameRules({}); }
  assert.equal(isRecognizedGameClass('cs2'), true);
  assert.equal(isRecognizedGameClass('my-emulator'), false);
});

test('settings default on (tearing off) and a damaged rules object is ignored', () => {
  assert.deepEqual(gameSettings({}), { enabled: true, playSpace: true, holdNotifications: true, keepAwake: true,
    nightLightOff: true, performance: true, gamemode: true, hideBar: true, adaptiveSync: true, tearing: false, awayQuiet: true, awayPause: false, stayOn: true, holdBackground: true, playTime: true, rules: {} });
  assert.equal(gameSettings({ gameMode: false, gameRules: { A: 'x' } }).enabled, false);
  assert.deepEqual(gameSettings({ gameRules: { A: 'x' } }).rules, {});
  const parsed = parseDocument('interface', '{}');
  assert.equal(parsed.ok, true);
  for (const [key, value] of Object.entries(gameDefaults)) assert.equal(parsed.value[key], value, key);
  assert.deepEqual(parsed.value.gameRules, {});
  assert.equal(parseDocument('interface', '{"gameMode":1}').ok, false);
  assert.equal(parseDocument('interface', '{"gameRules":{"a":"maybe"}}').ok, false);
  assert.equal(parseDocument('interface', '{"gameRules":{"a":"never"}}').ok, true);
});

test('a session plays while the game has the screen, waits while it is open, and ends when it closes', () => {
  const game = { address: '0xa', key: 'steam_app_1', title: 'Ember Run', reason: 'steam' };
  let session = advanceGame(idleGame(), { focused: game, open: ['0xa', '0xb'] }, 1000);
  assert.deepEqual(session, { phase: 'playing', address: '0xa', key: 'steam_app_1', title: 'Ember Run', reason: 'steam', since: 1000 });
  assert.equal(gameElapsedSeconds(session, 62000), 61);

  const away = advanceGame(session, { focused: null, open: ['0xa', '0xb'] }, 5000);
  assert.equal(away.phase, 'away');
  assert.equal(away.since, 1000, 'the clock keeps running');
  assert.equal(advanceGame(away, { focused: null, open: ['0xa'] }, 6000), away, 'nothing changed, same object');

  const back = advanceGame(away, { focused: game, open: ['0xa'] }, 9000);
  assert.equal(back.phase, 'playing');
  assert.equal(back.since, 1000, 'coming back continues the session');

  const other = advanceGame(back, { focused: { address: '0xc', key: 'cs2', title: 'CS2', reason: 'known' }, open: ['0xa', '0xc'] }, 12000);
  assert.equal(other.since, 12000, 'another game starts its own session');

  assert.deepEqual(advanceGame(away, { focused: null, open: ['0xb'] }, 7000), idleGame());
  const idle = idleGame();
  assert.equal(advanceGame(idle, { focused: null, open: [] }, 1), idle);
  assert.equal(gameElapsedSeconds(idleGame(), 99999), 0);
});

test('the mode changes only what it can put back', () => {
  const settings = gameSettings({});
  assert.deepEqual(enterEffects(settings, { night: true, nightAvailable: true, profile: 'balanced', profiles: ['performance', 'balanced'] }),
    { notifications: true, awake: true, night: true, profile: 'balanced', gamemode: 0, bar: '', adaptiveSync: true, tearing: '', pid: 0 });
  // Night light already off, no performance profile on this machine: nothing to change or restore.
  assert.deepEqual(enterEffects(settings, { night: false, nightAvailable: true, profile: 'balanced', profiles: ['balanced', 'power-saver'] }),
    { notifications: true, awake: true, night: false, profile: '', gamemode: 0, bar: '', adaptiveSync: true, tearing: '', pid: 0 });
  assert.equal(enterEffects(settings, { profile: 'performance', profiles: ['performance'] }).profile, '', 'already there');
  const none = { notifications: false, awake: false, night: false, profile: '', gamemode: 0, bar: '', adaptiveSync: false, tearing: '', pid: 0 };
  assert.deepEqual(enterEffects(gameSettings({ gameHoldNotifications: false, gameKeepAwake: false, gameNightLightOff: false,
    gamePerformance: false, gameGamemode: false, gameHideBar: false, gameAdaptiveSync: false, gameTearing: true }),
    { night: true, nightAvailable: true, profile: 'balanced', profiles: ['performance', 'balanced'], pid: 4242, output: 'DP-1', address: 'evil' }),
    { ...none, pid: 4242 }, 'tearing needs a real window address');
  assert.deepEqual(enterEffects(gameSettings({ gameMode: false, gameTearing: true }), { night: true, nightAvailable: true, pid: 4242, output: 'DP-1', address: '0x1a2b' }),
    none);
});

test('other programs can read whether a game is on', () => {
  assert.equal(gamePresence(true, [{}]), 'playing');
  assert.equal(gamePresence(false, [{}]), 'open', 'a game behind other windows still counts');
  assert.equal(gamePresence(false, []), 'none');
  assert.equal(gameStateText('open', 1234), 'open 1234\n');
  assert.equal(enterEffects(gameSettings({ gameGamemode: false }), { pid: 4242 }).pid, 4242);
});

test('a game on an ordinary workspace moves to the first free Play space and returns from it', () => {
  const move = playSpaceMove({ address: '0x1a2b', workspaceId: '3' }, ['1', '3', '9000']);
  assert.deepEqual(move, { workspaceId: '9001', sourceWorkspaceId: '3',
    lua: 'hl.dsp.window.move({ window = "address:0x1a2b", workspace = "9001", follow = true })',
    legacy: 'movetoworkspace 9001,address:0x1a2b' });
  assert.equal(playSpaceMove({ address: '0x1a2b', workspaceId: '9000' }, []), null, 'already in a Play space');
  assert.equal(playSpaceMove({ address: '0x1a2b', workspaceId: 'special:drawer' }, []), null);
  assert.equal(playSpaceMove({ address: 'evil; exec', workspaceId: '3' }, []), null);
  assert.equal(isPlayWorkspace('9000'), true);
  assert.equal(isPlayWorkspace('12'), false);

  const route = { address: '0x1a2b', workspaceId: '9001', sourceWorkspaceId: '3' };
  assert.deepEqual(playSpaceReturn(route, '9001'), { workspaceId: '3',
    lua: 'hl.dsp.focus({ workspace = "3", on_current_monitor = true })', legacy: 'focusworkspaceoncurrentmonitor 3' });
  assert.equal(playSpaceReturn(route, '5'), null, 'the person already went elsewhere');
  assert.equal(playSpaceReturn(null, '9001'), null);
});

test('game mode is one more reason for automatic Do not disturb', () => {
  const settings = focusSettings({ focusFullscreen: false });
  assert.deepEqual(focusState({ settings, game: true }), { active: true, reason: 'game', reasons: ['game'] });
  assert.equal(focusState({ settings, game: true, snoozed: 'game' }).active, false);
  assert.equal(focusState({ settings }).active, false);
  assert.equal(heldSince([{ receivedAt: 5 }, { receivedAt: 20 }, { receivedAt: 30 }, {}], 20), 2);
  assert.equal(heldSince(null, 0), 0);
});

test('the island names a game left in the background and leads back to it', () => {
  const activity = islandActivity({ now: 0, game: { title: 'Ember Run', elapsedSeconds: 3725.9 } });
  assert.deepEqual(activity, { kind: 'game', title: 'Ember Run', elapsedSeconds: 3725, position: 1, count: 1 });
  const view = activityPresentation(activity);
  assert.equal(view.title, 'Ember Run');
  assert.equal(view.hoverTitle, 'Resume');
  assert.equal(view.icon, 'activity/sports-esports');
  assert.equal(view.detail, '01:02:05');
  // A recording and a focus session come first; the timer and file jobs after.
  assert.equal(islandActivity({ recording: true, game: { title: 'x' } }).kind, 'recording');
  assert.equal(islandActivity({ focus: { phase: 'focus', remainingSeconds: 5 }, game: { title: 'x' } }).kind, 'focus');
  assert.equal(islandActivity({ game: { title: 'x' }, timerVisible: true }).kind, 'game');
  assert.equal(islandActivity({ game: null, timerVisible: true }).kind, 'timer');
});

test('the Games list shows rules first-class and names apps as their launchers do', () => {
  assert.deepEqual(knownGames([{ key: 'steam_app_1', name: 'Ember Run' }, { key: 'kitty', name: 'Kitty' }, { key: 'kitty', name: 'dup' }],
    { kitty: 'never', 'old-game': 'game' }),
    [{ key: 'steam_app_1', name: 'Ember Run', rule: 'auto' }, { key: 'kitty', name: 'Kitty', rule: 'never' },
      { key: 'old-game', name: 'old-game', rule: 'game' }]);
  assert.deepEqual(knownGames(null, null), []);
});

test('every open game waits for the island, the last played first, and the wheel goes through them', () => {
  const ember = { phase: 'playing', address: '0xa', key: 'ember', title: 'Ember Run', since: 10 };
  let games = trackGames([], ember, ['0xa', '0xf']);
  assert.deepEqual(games.map(game => game.address), ['0xa']);
  const harbor = { phase: 'away', address: '0xb', key: 'harbor', title: 'Star Harbor', since: 50 };
  games = trackGames(games, harbor, ['0xa', '0xb', '0xf']);
  assert.deepEqual(games.map(game => game.title), ['Star Harbor', 'Ember Run']);
  assert.equal(games[1].since, 10, 'a waiting game keeps its own start');
  // The game that last had the screen closes; the other one still waits though the session is idle.
  games = trackGames(games, idleGame(), ['0xa', '0xf']);
  assert.deepEqual(games.map(game => game.address), ['0xa']);
  assert.deepEqual(trackGames(games, idleGame(), []), []);
  const two = trackGames(trackGames([], ember, ['0xa', '0xb']), harbor, ['0xa', '0xb']);
  assert.equal(stepGame(two, '0xb', 1), '0xa');
  assert.equal(stepGame(two, '0xa', 1), '0xb', 'the wheel wraps around');
  assert.equal(stepGame(two, '0xb', -1), '0xa');
  assert.equal(stepGame(two, 'gone', 1), '0xb');
  assert.equal(stepGame([], '0xa', 1), '');
  const view = activityPresentation(islandActivity({ game: { title: 'Ember Run', elapsedSeconds: 61, position: 2, count: 3 } }));
  assert.equal(view.detail, '01:01 · 2/3');
});

test('GameMode, the bar and tearing name the game\'s own process, screen and window', () => {
  const effects = enterEffects(gameSettings({ gameTearing: true }), { pid: 4242, output: 'DP-1', address: '0x1a2b' });
  assert.equal(effects.gamemode, 4242);
  assert.equal(effects.bar, 'DP-1');
  assert.equal(effects.tearing, '0x1a2b');
  assert.equal(gameDefaults.gameTearing, false, 'tearing is a choice, not a default');
  assert.equal(enterEffects(gameSettings({}), { pid: 4242, address: '0x1a2b' }).tearing, '');
  assert.equal(enterEffects(gameSettings({}), { pid: 1 }).gamemode, 0, 'never init');
  assert.equal(enterEffects(gameSettings({}), { pid: 'x' }).gamemode, 0);

  const command = gamemodeCommand(4242);
  assert.deepEqual(command.slice(0, 2), ['sh', '-c']);
  assert.deepEqual(command.slice(3), ['pentad-gamemode', '4242'], 'the pid is an argument, never part of the script');
  assert.match(command[2], /RegisterGame i "\$1"/);
  assert.match(command[2], /UnregisterGame i "\$1"/);
  assert.match(command[2], /\[ -n "\$ok" \]/, 'only a registration it made is undone');
  assert.match(command[2], /is-active --quiet ananicy-cpp\.service 2>\/dev\/null \|\| \{ .*ok=1; \};/, 'nothing is registered, or undone, beside ananicy-cpp');
  assert.deepEqual(gamemodeCommand(0), []);
  assert.deepEqual(gamemodeCommand('1; reboot'), []);

  assert.deepEqual(tearingWindowCommand('0x1a2b'), ['hyprctl', 'setprop', 'address:0x1a2b', 'immediate', '1']);
  assert.deepEqual(tearingWindowCommand('address:0x1; exec'), []);
});

test('adaptive sync and tearing change only what is off and come back as they were', () => {
  assert.equal(syncReadCommand[0], 'sh');
  const text = '{"option":"misc:vrr","int":0,"set":false}\n\n--\n{"option":"general:allow_tearing","int":1,"set":true}\n';
  assert.deepEqual(parseSyncOptions(text), { vrr: 0, tearing: 1 });
  assert.deepEqual(parseSyncOptions('{"option":"misc:vrr","value":2}\n--\n{"value":false}'), { vrr: 2, tearing: 0 });
  assert.deepEqual(parseSyncOptions('no such option\n--\n'), { vrr: undefined, tearing: undefined });

  const on = { adaptiveSync: true, tearing: '0x1a2b' };
  assert.deepEqual(syncChanges(on, { vrr: 0, tearing: 0 }), { vrr: { from: 0, to: 2 }, tearing: { from: 0, to: 1 } });
  assert.deepEqual(syncChanges(on, { vrr: 1, tearing: 1 }), { vrr: null, tearing: null }, 'already on: the person\'s own setting');
  assert.deepEqual(syncChanges(on, {}), { vrr: null, tearing: null }, 'unread options are left alone');
  assert.deepEqual(syncChanges({ adaptiveSync: false, tearing: '', pid: 0 }, { vrr: 0, tearing: 0 }), { vrr: null, tearing: null });

  const changes = { vrr: { from: 0, to: 2 }, tearing: { from: 0, to: 1 } };
  assert.deepEqual(syncCommands(changes, false), [
    ['hyprctl', 'keyword', 'misc:vrr', '2'], ['hyprctl', 'keyword', 'general:allow_tearing', 'true']]);
  assert.deepEqual(syncCommands(changes, false, true), [
    ['hyprctl', 'keyword', 'misc:vrr', '0'], ['hyprctl', 'keyword', 'general:allow_tearing', 'false']]);
  assert.deepEqual(syncCommands(changes, true), [
    ['hyprctl', 'eval', 'hl.config({ misc = { vrr = 2 }, general = { allow_tearing = true } })']]);
  assert.deepEqual(syncCommands({ vrr: { from: 0, to: 2 }, tearing: null }, true, true), [
    ['hyprctl', 'eval', 'hl.config({ misc = { vrr = 0 } })']]);
  assert.deepEqual(syncCommands({ vrr: null, tearing: null }, true), []);
});
