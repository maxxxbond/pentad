import assert from 'node:assert/strict';
import test from 'node:test';
import { defaults, parseDocument, slots } from '../../quickshell/logic/config.mjs';
import { template as marksTemplate } from '../../quickshell/logic/video-marks.mjs';
import { widgetSlots, validateManifest } from '../../quickshell/logic/plugin-manifest.mjs';
import { readFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

test('config module uses syntax accepted by Qt', (t) => {
  const args = [fileURLToPath(new URL('../../quickshell/logic/config.mjs', import.meta.url))];
  const options = { encoding: 'utf8', timeout: 10000 };
  let result = spawnSync('qmllint', args, options);
  if (result.error?.code === 'ENOENT') result = spawnSync('/usr/lib/qt6/bin/qmllint', args, options);
  if (result.error?.code === 'ENOENT') return t.skip('qmllint is unavailable');
  assert.equal(result.status, 0, result.error?.message || result.stderr || result.stdout);
});

test('Spotlight retains emoji preferences and rejects unsupported languages', () => {
  assert.deepEqual(parseDocument('spotlight', '{}').value, defaults.spotlight);
  assert.deepEqual(parseDocument('spotlight', '{"emoji":{"languages":["de_DE","fr","de"]}}').value.emoji.languages, ['de', 'fr']);
  assert.equal(parseDocument('spotlight', '{"emoji":{"languages":["unsupported"]}}').ok, false);
  assert.equal(parseDocument('spotlight', '{"emoji":{"languages":[]}}').ok, false);
});

test('migration preserves unknown placements and settings while normalizing legacy zones', () => {
  const result = parseDocument('layout', JSON.stringify({ ...defaults.layout, widgets: [
    { instanceId: 'author-instance', moduleId: 'author.unknown', slot: 'left', enabled: true, settings: { custom: 7 } },
  ] }));
  assert.equal(result.ok, true);
  assert.deepEqual(result.value.widgets[0], { instanceId: 'author-instance', moduleId: 'author.unknown', slot: 'telemetry', enabled: true, settings: { custom: 7 } });
  assert.equal(parseDocument('layout', JSON.stringify({ ...result.value, widgets: [result.value.widgets[0], result.value.widgets[0]] })).ok, false);
});
test('invalid reload produces an error, never a substituted successful config', () => {
  assert.equal(parseDocument('theme', '{broken').ok, false);
  assert.equal(parseDocument('theme', JSON.stringify({ ...defaults.theme, accent: 'red' })).ok, false);
  assert.equal(parseDocument('layout', '{"schemaVersion":2}').ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockLayout: 'diagonal' })).ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockLayout: 'emphasis' })).ok, true);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockSize: 30 })).ok, false);
  assert.ok(parseDocument('layout', '{"schemaVersion":1,"barHeight":40}').value.widgets.some(widget => widget.instanceId === 'clock-main'));
});
test('clock, battery, workspace, interface and Spotlight options are validated and default for old documents', () => {
  const layout = parseDocument('layout', '{"schemaVersion":1,"barHeight":40}').value;
  assert.deepEqual([layout.clockFormat, layout.clockDate, layout.showBatteryPercent, layout.workspaceCount], ['24h', 'day-month', false, 5]);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockFormat: '12h', clockDate: 'month-day' })).ok, true);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockFormat: '36h' })).ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, clockDate: 'long' })).ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, showBatteryPercent: 'yes' })).ok, false);
  assert.equal(layout.showDeviceBattery, true);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, showDeviceBattery: 1 })).ok, false);
  // The transparent bar is off for old documents and only takes a boolean.
  assert.equal(layout.barTransparent, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, barTransparent: true })).value.barTransparent, true);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, barTransparent: 'yes' })).ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, workspaceCount: 9 })).ok, false);
  assert.equal(parseDocument('layout', JSON.stringify({ ...defaults.layout, workspaceCount: 1 })).ok, true);

  assert.equal(parseDocument('interface', '{}').value.language, 'auto', 'the language follows the system by default');
  assert.equal(parseDocument('interface', '{"language":"pt-BR"}').value.language, 'pt-BR');
  for (const language of ['english', '', 'x y', 'de-', 7]) assert.equal(parseDocument('interface', JSON.stringify({ language })).ok, false, String(language));
  assert.deepEqual(parseDocument('interface', '{"language":"de"}').value,
    { language: 'de', firstDayOfWeek: 'auto', levelOverlay: true, notificationTimeout: 7, notificationPopups: 3, stashWindow: 'overlay',
      barMenus: 'speed', notificationStyle: 'toast', notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true });
  assert.equal(parseDocument('interface', '{"firstDayOfWeek":"sunday","levelOverlay":false}').ok, true);
  assert.equal(parseDocument('interface', '{"firstDayOfWeek":"friday"}').ok, false);
  assert.equal(parseDocument('interface', '{"levelOverlay":1}').ok, false);
  assert.equal(parseDocument('interface', '{"notificationTimeout":1}').ok, false);
  assert.equal(parseDocument('interface', '{"notificationPopups":6}').ok, false);

  // Bar menus: an interface document written before the setting existed keeps every value and gets
  // the default; the saved choice survives a round trip; anything else is rejected.
  const older = { language: 'en', firstDayOfWeek: 'monday', levelOverlay: false, notificationTimeout: 12, notificationPopups: 2 };
  assert.deepEqual(parseDocument('interface', JSON.stringify(older)).value, Object.assign({}, older, { stashWindow: 'overlay', barMenus: 'speed', notificationStyle: 'toast', notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true }));
  const memory = parseDocument('interface', JSON.stringify(Object.assign({}, older, { barMenus: 'memory' })));
  assert.equal(memory.ok, true);
  assert.deepEqual(memory.value, Object.assign({}, older, { stashWindow: 'overlay', barMenus: 'memory', notificationStyle: 'toast', notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true }));
  assert.equal(parseDocument('interface', JSON.stringify(memory.value)).value.barMenus, 'memory');
  assert.equal(parseDocument('interface', '{"barMenus":"fast"}').ok, false);
  assert.equal(parseDocument('interface', '{"barMenus":true}').ok, false);

  assert.deepEqual(parseDocument('spotlight', '{"emoji":{"languages":["de"]}}').value,
    { emoji: { languages: ['de'] }, calculator: true, webSearch: true, webEngine: 'duckduckgo', clipboardEnter: 'paste', pasteShortcut: 'auto',
      windows: true, fileIndex: true, layoutFallback: false, useGameActivity: false, presentation: { profile:'default', width:'preset', density:'preset', homeTiles:'preset', preview:'preset', surface:'theme', selection:'theme', corners:'theme' }, sources: { ssh: true, vscode: true, tmux: true, obsidian: true, captures: true, games: true, snippets: true } });
  assert.equal(parseDocument('spotlight', '{"webSearch":false,"webEngine":"brave"}').value.webEngine, 'brave');
  assert.equal(parseDocument('spotlight', '{"webEngine":"altavista"}').ok, false);
  assert.equal(parseDocument('spotlight', '{"calculator":"no"}').ok, false);
  assert.deepEqual(parseDocument('spotlight', '{"sources":{"ssh":false,"example.hosts":false},"windows":false}').value.sources,
    { ssh: false, vscode: true, tmux: true, obsidian: true, captures: true, games: true, snippets: true, 'example.hosts': false });
  assert.equal(parseDocument('spotlight', '{"sources":{"ssh":"off"}}').ok, false);
  assert.equal(parseDocument('spotlight', '{"fileIndex":1}').ok, false);
  assert.equal(parseDocument('spotlight', '{"layoutFallback":true}').value.layoutFallback, true);
  assert.equal(parseDocument('spotlight', '{"layoutFallback":"false"}').ok, false);
  assert.equal(parseDocument('spotlight', '{"useGameActivity":"true"}').ok, false);
  assert.equal(parseDocument('spotlight', '{"useGameActivity":true}').value.useGameActivity, true);
});
test('interface.stashWindow defaults to overlay, keeps window and rejects anything else', () => {
  assert.equal(defaults.interface.stashWindow, 'overlay');
  assert.equal(parseDocument('interface', '{}').value.stashWindow, 'overlay');
  const window = parseDocument('interface', JSON.stringify({ ...defaults.interface, stashWindow: 'window' }));
  assert.equal(window.ok, true);
  assert.equal(window.value.stashWindow, 'window');
  assert.equal(parseDocument('interface', JSON.stringify(window.value)).value.stashWindow, 'window');
  const floating = parseDocument('interface', '{"stashWindow":"floating"}');
  assert.equal(floating.ok, false);
  assert.equal(floating.reason, 'invalid');
  assert.equal(parseDocument('interface', '{"stashWindow":null}').ok, false);

  const old = { language: 'en', firstDayOfWeek: 'sunday', levelOverlay: false, notificationTimeout: 12, notificationPopups: 5 };
  const parsed = parseDocument('interface', JSON.stringify(old));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value, { ...old, stashWindow: 'overlay', barMenus: 'speed', notificationStyle: 'toast', notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true });
});
test('interface.notificationStyle defaults to toast, keeps every style and rejects anything else', () => {
  assert.equal(defaults.interface.notificationStyle, 'toast');
  assert.equal(parseDocument('interface', '{}').value.notificationStyle, 'toast');
  for (const style of ['toast', 'bold', 'line', 'source']) {
    const parsed = parseDocument('interface', JSON.stringify({ ...defaults.interface, notificationStyle: style }));
    assert.equal(parsed.ok, true, style);
    assert.equal(parseDocument('interface', JSON.stringify(parsed.value)).value.notificationStyle, style);
  }
  assert.equal(parseDocument('interface', '{"notificationStyle":"glass"}').ok, false);
  assert.equal(parseDocument('interface', '{"notificationStyle":null}').ok, false);
});

test('interface.notificationStack defaults to the deck, keeps the list and rejects anything else', () => {
  assert.equal(defaults.interface.notificationStack, 'deck');
  assert.equal(parseDocument('interface', '{}').value.notificationStack, 'deck');
  const list = parseDocument('interface', JSON.stringify({ ...defaults.interface, notificationStack: 'list' }));
  assert.equal(list.ok, true);
  assert.equal(list.value.notificationStack, 'list');
  assert.equal(parseDocument('interface', '{"notificationStack":"pile"}').ok, false);
  assert.equal(parseDocument('interface', '{"notificationStack":null}').ok, false);
});
test('interface.superKeyLogo defaults to the Pentad logo, keeps every symbol and rejects anything else', () => {
  assert.equal(defaults.interface.superKeyLogo, 'pentad');
  assert.equal(parseDocument('interface', '{}').value.superKeyLogo, 'pentad');
  for (const logo of ['pentad', 'tux', 'text']) {
    const parsed = parseDocument('interface', JSON.stringify({ ...defaults.interface, superKeyLogo: logo }));
    assert.equal(parsed.ok, true, logo);
    assert.equal(parsed.value.superKeyLogo, logo);
    assert.equal(parseDocument('interface', JSON.stringify(parsed.value)).value.superKeyLogo, logo);
  }
  for (const garbage of ['"arch"', '"Tux"', '""', 'null', 'true', '1', '["tux"]', '{"logo":"tux"}']) {
    const parsed = parseDocument('interface', `{"superKeyLogo":${garbage}}`);
    assert.equal(parsed.ok, false, garbage);
    assert.equal(parsed.reason, 'invalid', garbage);
  }

  // A document written before the setting existed needs no migration: every value stays and the
  // key takes its default.
  const old = { language: 'de', firstDayOfWeek: 'saturday', levelOverlay: false, notificationTimeout: 20, notificationPopups: 1,
    stashWindow: 'window', barMenus: 'memory', notificationStyle: 'line' };
  const parsed = parseDocument('interface', JSON.stringify(old));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value, { ...old, notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true });
  // A choice survives next to keys this version does not know.
  const newer = parseDocument('interface', JSON.stringify({ ...old, superKeyLogo: 'tux', futureKey: 3 }));
  assert.deepEqual(newer.value, { ...old, notificationStack: 'deck', superKeyLogo: 'tux', polkitAgent: true, voiceTypingProvider: 'auto', notificationRules: {}, focusFullscreen: true, focusScreenShare: true, focusSchedule: false, focusFrom: '22:00', focusTo: '07:00', focusSummary: true, dndMode: 'important', batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true, focusLength: 25, screenTime: true, gameMode: true, gamePlaySpace: true, gameHoldNotifications: true, gameKeepAwake: true, gameNightLightOff: true, gamePerformance: true, gameGamemode: true, gameHideBar: true, gameAdaptiveSync: true, gameTearing: false, gameRules: {}, gameAwayQuiet: true, gameAwayPause: false, gameStayOn: true, gameHoldBackground: true, gameBackgroundShare: 10, gamePlayTime: true, gameBreakAfter: 120, gameLateAt: 'off', replayBuffer: false, replayWhen: 'games', replayLength: 30, replayAudio: true, replayMic: false, replayQuality: 'high', replayFps: 60, replayCodec: 'h264', replayAudioSource: 'everything', replayPerGame: true, replayFolderLimit: 0, replayCopy: false, replaySound: true, replayIndicator: true, replayBrand: 'hallmark', replayShoutMarks: false, replayMomentFrames: true, videoMarks: marksTemplate('stamp'), gameUpscale: false, gameUpscaleQuality: 'quality', gameUpscaleSharpness: 50, gameFpsLimit: 0, gameLowLatency: false, gameLatestDlss: false, gameScreen: '', gameFullscreen: false, gameProfiles: {}, gameCallsThrough: true, gameHighlights: 'big', gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHubShelf: 'covers', gameHubColour: 'game', gameHubCutouts: true, gameDiagnostics: true, gameSaveBackups: true, gameWeekCard: true, gameFriends: false, dragMotion: false, dragRing: true, gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF', windowMode: 'tile', settingsWindow: 'float', windowBorders: 'pentad', sendFiles: 'auto', idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true, sounds: true, soundVolume: 60, soundCapture: true, soundRecording: true, soundNotifications: true, soundVolumeKeys: false, soundRatchet: true, soundDevices: true, soundErrors: true, assistantChat: true, futureKey: 3 });
});
test('interface.polkitAgent is on by default, keeps a choice and rejects anything else', () => {
  assert.equal(defaults.interface.polkitAgent, true);
  assert.equal(parseDocument('interface', '{}').value.polkitAgent, true);
  assert.equal(parseDocument('interface', '{"polkitAgent":false}').value.polkitAgent, false);
  for (const garbage of ['"no"', 'null', '0', '[]']) {
    const parsed = parseDocument('interface', `{"polkitAgent":${garbage}}`);
    assert.equal(parsed.ok, false, garbage);
  }
});
test('notification rules and automatic Do not disturb default for old documents and reject bad values', () => {
  const parsed = parseDocument('interface', '{}');
  assert.deepEqual(parsed.value.notificationRules, {});
  assert.equal(parsed.value.focusFullscreen, true);
  assert.equal(parsed.value.focusSchedule, false);
  const kept = parseDocument('interface', JSON.stringify({ notificationRules: { discord: 'off' }, focusSchedule: true, focusFrom: '21:30', focusTo: '06:45' }));
  assert.equal(kept.ok, true);
  assert.deepEqual(kept.value.notificationRules, { discord: 'off' });
  assert.equal(kept.value.focusFrom, '21:30');
  for (const garbage of [{ notificationRules: { discord: 'mute' } }, { notificationRules: [] }, { focusFrom: '25:00' },
    { focusTo: '' }, { focusFullscreen: 'yes' }])
    assert.equal(parseDocument('interface', JSON.stringify(garbage)).ok, false, JSON.stringify(garbage));
});
test('legacy weather location settings migrate to widget fields without changing placement identity', () => {
  const result = parseDocument('layout', JSON.stringify({ ...defaults.layout, widgets: [
    { instanceId: 'weather-main', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true,
      settings: { location: { name: 'Kyiv', country: 'Ukraine', region: 'Kyiv City', latitude: 50.45,
        longitude: 30.52, timezone: 'Europe/Kyiv' }, units: 'fahrenheit' } },
  ] }));
  assert.equal(result.ok, true);
  assert.deepEqual(result.value.widgets[0], { instanceId: 'weather-main', moduleId: 'pentad.weather',
    slot: 'sidebar-left', enabled: true, settings: { city: 'Kyiv', country: 'Ukraine', region: 'Kyiv City',
      latitude: 50.45, longitude: 30.52, timezone: 'Europe/Kyiv', units: 'fahrenheit' } });
});
test('chat placements gain a model source: own endpoint stays custom, the rest use the registry', () => {
  const legacyDefault = { provider: 'api', baseUrl: '', model: '', credentialRef: 'pentad-chat-api', apiKeyEnv: '' };
  const working = { provider: 'api', baseUrl: 'https://api.openai.com/v1', model: 'gpt-4o', credentialRef: 'pentad-chat-api', apiKeyEnv: 'OPENAI_API_KEY', _margin: 4 };
  const ollama = { provider: 'ollama', baseUrl: 'http://127.0.0.1:11434', model: '' };
  const placement = (instanceId, settings) => ({ instanceId, moduleId: 'pentad.chat', slot: 'sidebar-left', enabled: true, settings });
  const input = { ...defaults.layout, widgets: [
    placement('chat-main', legacyDefault), placement('chat-work', working), placement('chat-local', ollama),
    placement('chat-empty', {}), placement('chat-chosen', { ...working, modelSource: 'registry' }),
    { instanceId: 'weather-main', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true, settings: { city: 'Kyiv' } },
  ] };
  const result = parseDocument('layout', JSON.stringify(input));
  assert.equal(result.ok, true, result.message);
  const settingsOf = id => result.value.widgets.find(item => item.instanceId === id).settings;
  // Lossless: every legacy key survives, only modelSource is added.
  assert.deepEqual(settingsOf('chat-main'), { ...legacyDefault, modelSource: 'registry' });
  assert.deepEqual(settingsOf('chat-work'), { ...working, modelSource: 'custom' });
  assert.deepEqual(settingsOf('chat-local'), { ...ollama, modelSource: 'custom' });
  assert.deepEqual(settingsOf('chat-empty'), { modelSource: 'registry' });
  assert.deepEqual(settingsOf('chat-chosen'), { ...working, modelSource: 'registry' }, 'a stored choice wins');
  assert.deepEqual(settingsOf('weather-main'), { city: 'Kyiv' }, 'other widgets gain nothing');
  // Idempotent: parsing the result again changes nothing.
  assert.deepEqual(parseDocument('layout', JSON.stringify(result.value)).value, result.value);
  // A fresh install (no widgets key) uses the registry.
  const fresh = parseDocument('layout', JSON.stringify({ schemaVersion: 1, barHeight: 40 }));
  assert.equal(fresh.value.widgets.find(item => item.instanceId === 'chat-main').settings.modelSource, 'registry');
  assert.equal(defaults.layout.widgets.find(item => item.instanceId === 'chat-main').settings.modelRole, 'chat');
});
test('the default chat placement validates against the chat manifest', async () => {
  const manifest = JSON.parse(await readFile(new URL('../../quickshell/widgets/chat/manifest.json', import.meta.url), 'utf8'));
  const { validateSettings } = await import('../../quickshell/logic/plugin-manifest.mjs');
  const placement = defaults.layout.widgets.find(item => item.instanceId === 'chat-main');
  assert.equal(validateSettings(manifest, placement.settings).ok, true);
  assert.deepEqual(placement.settings, manifest.defaults);
});
test('organizer state is strict and preserves its bounded document shape', () => {
  const value = { schemaVersion: 1, tab: 'tasks', collapsed: true,
    tasks: [{ id: 'one', text: 'Task', done: false, createdAt: 10 }] };
  assert.deepEqual(parseDocument('organizer', JSON.stringify(value)), { ok: true, value: { ...value, localEvents: [] } });
  assert.equal(parseDocument('organizer', JSON.stringify({ ...value, tasks: [
    value.tasks[0], value.tasks[0],
  ] })).ok, false);
});

test('Tailscale is a VPN profile: the default menu has no launcher and saved launcher placements are dropped', () => {
  assert.equal(defaults.layout.controlCenter.items.some(item => item.definitionId === 'tailscale'), false);
  const layout = structuredClone(defaults.layout);
  layout.controlCenter.items.push({ instanceId: 'tailscale', definitionId: 'tailscale', template: 'compact',
    columnSpan: 3, rowSpan: 1, visible: true });
  const original = defaults.layout.controlCenter.items;
  const result = parseDocument('layout', JSON.stringify(layout));
  assert.equal(result.ok, true);
  assert.deepEqual(result.value.controlCenter.items, original);
  assert.equal(parseDocument('layout', JSON.stringify(result.value)).value.controlCenter.items.length, original.length);
  layout.controlCenter.items.push({ instanceId: 'x', definitionId: 'record', template: 'icon',
    columnSpan: 1, rowSpan: 1, visible: true });
  assert.equal(parseDocument('layout', JSON.stringify(layout)).ok, false);
});

test('full custom menus stay valid without exceeding placement capacity', () => {
  const layout = structuredClone(defaults.layout);
  layout.controlCenter.items = Array.from({ length: 64 }, (_, i) => ({
    instanceId: 'wifi-' + i, definitionId: 'network', template: 'icon', columnSpan: 1, rowSpan: 1, visible: true,
  }));
  const result = parseDocument('layout', JSON.stringify(layout));
  assert.equal(result.ok, true);
  assert.deepEqual(result.value.controlCenter.items, layout.controlCenter.items);
});

test('old layout gains menu defaults in memory and preserves widget identity', () => {
  const result = parseDocument('layout', '{"schemaVersion":1,"barHeight":40}');
  assert.equal(result.ok, true);
  assert.equal(result.value.controlCenter.version, 1);
  assert.equal(result.value.controlCenter.items.find(item => item.definitionId === 'bluetooth').template, 'row');
  assert.equal(result.value.audioPresentation, 'range-horizontal');
  assert.equal(result.value.clockLayout, 'stacked');
  assert.equal(result.value.clockSize, 18);
  assert.ok(result.value.widgets.some(widget => widget.instanceId === 'clock-main'));
});

test('appearance changes are validated without changing device state or widget settings', () => {
  const layout = structuredClone(defaults.layout);
  const bluetooth = layout.controlCenter.items.find(item => item.definitionId === 'bluetooth');
  bluetooth.template = 'icon';
  bluetooth.columnSpan = 1;
  bluetooth.rowSpan = 1;
  layout.audioPresentation = 'range-vertical';
  const result = parseDocument('layout', JSON.stringify(layout));
  assert.equal(result.ok, true, result.message);
  assert.equal(result.value.controlCenter.items.find(item => item.instanceId === bluetooth.instanceId).template, 'icon');
  assert.deepEqual(result.value.widgets, defaults.layout.widgets);
  layout.controlCenter.items[0].template = 'range-vertical';
  assert.equal(parseDocument('layout', JSON.stringify(layout)).ok, false);
  assert.equal(defaults.layout.controlCenter.items[0].template, 'row');
});

test('runtime menu rejects unsupported controls and invalid audio templates before saving', () => {
  const layout = structuredClone(defaults.layout);
  layout.controlCenter.items[0].definitionId = 'record';
  assert.equal(parseDocument('layout', JSON.stringify(layout)).ok, false);
  layout.controlCenter = defaults.layout.controlCenter;
  layout.audioPresentation = 'arbitrary-qml';
  assert.equal(parseDocument('layout', JSON.stringify(layout)).ok, false);
});

test('mixer slot agrees across config, manifest and API schema', async () => {
  assert.deepEqual(slots, widgetSlots);
  const manifest = JSON.parse(await readFile(new URL('../../quickshell/widgets/audio-mixer/manifest.json', import.meta.url)));
  for (const slot of ['sidebar-right', 'sidebar-left', 'tools', 'system']) {
    assert.equal(validateManifest(manifest, {slot}).ok, true);
  }
  assert.equal(validateManifest(manifest, {slot: 'center'}).ok, false);
  const fresh = parseDocument('layout', '{}').value.widgets;
  assert.equal(fresh.find(widget => widget.instanceId === 'mixer-main').enabled, false);
  assert.equal(fresh.find(widget => widget.instanceId === 'mixer-bar').enabled, false);
});

test('saved layouts gain disabled mixer choices once without replacing custom placements', () => {
  const custom = {instanceId: 'my-mixer', moduleId: 'pentad.audio-mixer', slot: 'sidebar-right', enabled: true, settings: {}};
  const occupied = {instanceId: 'mixer-bar', moduleId: 'author.custom', slot: 'tools', enabled: false, settings: {value: 7}};
  const saved = parseDocument('layout', JSON.stringify({widgets: [custom, occupied]}));
  assert.equal(saved.ok, true, saved.message);
  assert.deepEqual(saved.value.widgets.slice(0, 2), [custom, occupied]);
  const old = parseDocument('layout', JSON.stringify({widgets: []}));
  assert.equal(old.ok, true, old.message);
  assert.deepEqual(old.value.widgets.map(widget => [widget.instanceId, widget.enabled]),
    [['mixer-main', false], ['mixer-bar', false], ['player-main', true], ['pinned-tiles-main', true], ['tray-main', true],
      ['status-main', true], ['focus-main', true], ['work-main', true]]);
  assert.deepEqual(parseDocument('layout', JSON.stringify(old.value)).value, old.value);
  const toggled = structuredClone(old.value);
  toggled.widgets[0].enabled = true;
  assert.deepEqual(parseDocument('layout', JSON.stringify(toggled)).value, toggled);
});

test('saved layouts get the player back on the island panel once', () => {
  const fresh = parseDocument('layout', '{}').value.widgets.filter(widget => widget.moduleId === 'pentad.player');
  assert.deepEqual(fresh, [{instanceId: 'player-main', moduleId: 'pentad.player', slot: 'island-panel', enabled: true, settings: {}}]);
  const old = parseDocument('layout', JSON.stringify({widgets: []}));
  assert.equal(old.ok, true, old.message);
  assert.equal(old.value.widgets.filter(widget => widget.moduleId === 'pentad.player').length, 1);
  assert.deepEqual(parseDocument('layout', JSON.stringify(old.value)).value, old.value, 'the migration runs once');
  const moved = {instanceId: 'my-player', moduleId: 'pentad.player', slot: 'sidebar-left', enabled: true, settings: {}};
  const kept = parseDocument('layout', JSON.stringify({widgets: [moved]}));
  assert.deepEqual(kept.value.widgets.filter(widget => widget.moduleId === 'pentad.player'), [moved], 'a placed player is not added twice');
  const off = Object.assign({}, fresh[0], {enabled: false});
  assert.deepEqual(parseDocument('layout', JSON.stringify({widgets: [off]})).value.widgets.filter(widget => widget.moduleId === 'pentad.player'), [off], 'a player turned off stays off');
});

test('saved layouts get focus and work widgets in front of the clock once', () => {
  const clock = {instanceId: 'clock-main', moduleId: 'pentad.clock', slot: 'system', enabled: true, settings: {defaultDurationSeconds: 1500}};
  const old = parseDocument('layout', JSON.stringify({widgets: [clock]}));
  assert.equal(old.ok, true, old.message);
  const system = old.value.widgets.filter(widget => widget.slot === 'system').map(widget => widget.instanceId);
  assert.deepEqual(system, ['pinned-tiles-main', 'tray-main', 'status-main', 'focus-main', 'work-main', 'clock-main']);
  assert.deepEqual(parseDocument('layout', JSON.stringify(old.value)).value, old.value, 'the migration runs once');
  const off = {instanceId: 'focus-main', moduleId: 'pentad.focus', slot: 'system', enabled: false, settings: {}};
  const kept = parseDocument('layout', JSON.stringify({widgets: [off, clock]})).value.widgets.filter(widget => widget.moduleId === 'pentad.focus');
  assert.deepEqual(kept, [off], 'a focus widget turned off stays off');
});

test('saved layouts get the pinned tiles, the tray and the status icons as widgets once, where they stood', () => {
  const clock = {instanceId: 'clock-main', moduleId: 'pentad.clock', slot: 'system', enabled: true, settings: {'_order_right': 3}};
  const weather = {instanceId: 'weather-main', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true, settings: {}};
  const old = parseDocument('layout', JSON.stringify({widgets: [weather, clock]}));
  assert.equal(old.ok, true, old.message);
  const system = old.value.widgets.filter(widget => widget.slot === 'system').map(widget => widget.instanceId);
  assert.deepEqual(system, ['pinned-tiles-main', 'tray-main', 'status-main', 'focus-main', 'work-main', 'clock-main'],
    'in front of the right section, as the bar drew them before the clock');
  assert.ok(old.value.widgets.filter(widget => system.slice(0, 3).includes(widget.instanceId)).every(widget => widget.enabled
    && JSON.stringify(widget.settings) === '{}'));
  assert.deepEqual(parseDocument('layout', JSON.stringify(old.value)).value, old.value, 'the migration runs once');
  const off = {instanceId: 'tray-main', moduleId: 'pentad.tray', slot: 'system', enabled: false, settings: {}};
  const moved = {instanceId: 'my-status', moduleId: 'pentad.status', slot: 'navigation', enabled: true, settings: {}};
  const kept = parseDocument('layout', JSON.stringify({widgets: [off, moved, clock]})).value.widgets;
  assert.deepEqual(kept.filter(widget => widget.moduleId === 'pentad.tray'), [off], 'a tray taken off stays off');
  assert.deepEqual(kept.filter(widget => widget.moduleId === 'pentad.status'), [moved], 'status icons moved elsewhere stay there');
  assert.equal(kept.filter(widget => widget.moduleId === 'pentad.pinned-tiles').length, 1);
});

test('the models document parses through the shared document path and merges nested sections', () => {
  assert.deepEqual(defaults.models.providers, []);
  assert.deepEqual(defaults.models.roles, { chat: '', fast: '', vision: '', embed: '', translate: '' });
  const empty = parseDocument('models', '{}');
  assert.equal(empty.ok, true, empty.message);
  assert.deepEqual(empty.value, defaults.models);
  const saved = parseDocument('models', JSON.stringify({
    providers: [{ id: 'local', kind: 'ollama', name: 'Ollama', baseUrl: 'http://127.0.0.1:11434' }],
    roles: { chat: 'local/qwen3.5:9b' }, worker: { cacheMiB: 16 }, future: true,
  }));
  assert.equal(saved.ok, true, saved.message);
  assert.equal(saved.value.roles.chat, 'local/qwen3.5:9b');
  assert.equal(saved.value.roles.embed, '');
  assert.deepEqual(saved.value.worker, { idleExitSeconds: 600, cacheMiB: 16 });
  assert.equal(saved.value.future, true);
  assert.deepEqual(parseDocument('models', JSON.stringify(saved.value)).value, saved.value);
});

test('an invalid models document is rejected loudly, not replaced with defaults', () => {
  const remoteHttp = parseDocument('models', JSON.stringify({ providers: [{ id: 'far', kind: 'ollama', baseUrl: 'http://example.com:11434' }] }));
  assert.equal(remoteHttp.ok, false);
  assert.equal(remoteHttp.reason, 'invalid');
  assert.match(remoteHttp.message, /provider "far" baseUrl must use https/);
  assert.equal(parseDocument('models', JSON.stringify({ providers: [{ id: 'x', kind: 'nope', baseUrl: 'https://example.com' }] })).reason, 'invalid');
  assert.equal(parseDocument('models', '[]').reason, 'invalid');
  assert.equal(parseDocument('models', '{broken').reason, 'invalid');
});

test('the displays document keeps valid profiles and rejects broken ones', () => {
  const empty = parseDocument('displays', '{}');
  assert.equal(empty.ok, true);
  assert.deepEqual(empty.value, { schemaVersion: 1, restore: true, profiles: {} });
  const output = { enabled: true, width: 1920, height: 1080, refresh: 60, x: 0, y: 0, scale: 1, transform: 0, vrr: 0 };
  const kept = parseDocument('displays', JSON.stringify({ schemaVersion: 1, restore: false, profiles: { 'DP-1': { saved: 'x', outputs: { 'DP-1': output } } } }));
  assert.equal(kept.ok, true);
  assert.equal(kept.value.restore, false);
  assert.equal(parseDocument('displays', JSON.stringify({ profiles: { 'DP-1': { outputs: { 'DP-1': Object.assign({}, output, { scale: 9 }) } } } })).ok, false);
  assert.equal(parseDocument('displays', JSON.stringify({ restore: 'yes' })).ok, false);
});

test('the input document keeps valid overrides only', () => {
  assert.deepEqual(parseDocument('input', '{}').value, { schemaVersion: 1, overrides: {}, gestures: {} });
  assert.equal(parseDocument('input', JSON.stringify({ overrides: { repeat_rate: 40, kb_layout: 'us,ua' } })).ok, true);
  assert.equal(parseDocument('input', JSON.stringify({ overrides: { repeat_rate: 'fast' } })).ok, false);
});

test('the input document keeps known gesture switches and drops the rest', () => {
  const parsed = parseDocument('input', JSON.stringify({ overrides: { repeat_rate: 40 },
    gestures: { board: false, workspaces: true, pinch: true, other: 'yes' } }));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value.gestures, { board: false, workspaces: true });
  assert.deepEqual(parsed.value.overrides, { repeat_rate: 40 }, 'a bad gesture never costs the overrides');
  assert.deepEqual(parseDocument('input', JSON.stringify({ gestures: [1] })).value.gestures, {});
});

test('the calendars document keeps valid sources only', () => {
  assert.deepEqual(parseDocument('calendars', '{}').value, { schemaVersion: 1, sources: [], reminders: true, defaultReminder: 10 });
  const source = { id: 'home', kind: 'ics', label: 'Home', url: 'https://example.org/a.ics', user: '', color: '#4FA3F7', enabled: true };
  assert.equal(parseDocument('calendars', JSON.stringify({ sources: [source], reminders: false })).ok, true);
  assert.equal(parseDocument('calendars', JSON.stringify({ sources: [Object.assign({}, source, { id: '../x' })] })).ok, false);
});

test('interface battery care: warnings on and no extra screen-off delay by default, choices validated', () => {
  assert.equal(defaults.interface.batteryWarnings, true);
  assert.equal(defaults.interface.batteryScreenOff, 'same');
  assert.equal(parseDocument('interface', '{"batteryScreenOff":"5"}').value.batteryScreenOff, '5');
  assert.equal(parseDocument('interface', '{"batteryScreenOff":5}').ok, false);
  assert.equal(parseDocument('interface', '{"batteryWarnings":"no"}').ok, false);
});

test('interface.sessionRestore asks by default and accepts off and auto only', () => {
  assert.equal(defaults.interface.sessionRestore, 'ask');
  assert.deepEqual([defaults.interface.focusLength, defaults.interface.screenTime], [25, true]);
  assert.equal(parseDocument('interface', '{"focusLength":50}').value.focusLength, 50);
  assert.equal(parseDocument('interface', '{"focusLength":7}').ok, false);
  assert.equal(parseDocument('interface', '{"screenTime":"no"}').ok, false);
  assert.equal(parseDocument('interface', '{"sessionRestore":"auto"}').value.sessionRestore, 'auto');
  assert.equal(parseDocument('interface', '{"sessionRestore":true}').ok, false);
});

test('chat voice provider persists and accepts only known providers or automatic/off', () => {
  assert.equal(parseDocument('interface', '{}').value.voiceTypingProvider, 'auto');
  for (const voiceTypingProvider of ['auto','off','voxtype','handy']) {
    const value = parseDocument('interface', JSON.stringify({ voiceTypingProvider }));
    assert.equal(value.ok, true);
    assert.equal(parseDocument('interface', JSON.stringify(value.value)).value.voiceTypingProvider, voiceTypingProvider);
  }
  for (const voiceTypingProvider of ['other', null, [], true])
    assert.equal(parseDocument('interface', JSON.stringify({ voiceTypingProvider })).ok, false);
});

test('window transparency is one slider that starts solid, and an old switch that was off stays solid', () => {
  const theme = changes => parseDocument('theme', JSON.stringify(changes));
  const fresh = theme({ schemaVersion: 1 }).value;
  assert.equal(fresh.transparentWindows, true);
  assert.equal(fresh.windowTransparency, 0);
  for (const windowTransparency of [0, 37, 80]) {
    const current = theme({ transparentWindows: true, windowTransparency });
    assert.equal(current.ok, true);
    assert.equal(current.value.windowTransparency, windowTransparency);
    const legacy = theme({ transparentWindows: false, windowTransparency });
    assert.equal(legacy.value.windowTransparency, 0);
    assert.equal(legacy.value.transparentWindows, true);
  }
  for (const windowTransparency of [-1, 81, 1.5, '40', null])
    assert.equal(theme({ windowTransparency }).ok, false);
  assert.equal(theme({ transparentWindows: 'yes' }).ok, false);
});

test('the Ring drag gesture defaults on independently of drag motion and respects an explicit opt-out', () => {
  for (const dragMotion of [true, false]) {
    const old = parseDocument('interface', JSON.stringify({ dragMotion })).value;
    assert.equal(old.dragRing, true);
    assert.equal(old.dragMotion, dragMotion);
    const saved = parseDocument('interface', JSON.stringify({ ...old, dragRing: false })).value;
    assert.equal(saved.dragRing, false);
    assert.equal(saved.dragMotion, dragMotion);
  }
  assert.equal(parseDocument('interface', '{"dragRing":"on"}').ok, false);
});
