import test from 'node:test';
import assert from 'node:assert/strict';
import {
  effectiveProfile, gamescopeSharpness, graphicsDefaults, graphicsSettings, launchHookWanted, profileRows, renderSize,
  validateGraphics, validGameKey, validGameProfiles, withGameProfile,
} from '../../quickshell/logic/game-graphics.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const valid = Object.assign({}, graphicsDefaults, { gameProfiles: {} });

test('game keys follow the ids of the Spotlight games source', () => {
  for (const key of ['steam-570', 'lutris-12', 'heroic-legendary-Fortnite', 'heroic-gog-1207658924', 'heroic-sideload-a.b_c'])
    assert.equal(validGameKey(key), true, key);
  for (const key of ['steam-', 'steam-abc', 'heroic-epic-x', 'heroic-gog-a b', 'heroic-gog-a/b', 'lutris-1 ', '', 7])
    assert.equal(validGameKey(key), false, String(key));
});

test('profiles hold only known fields with known values', () => {
  assert.equal(validGameProfiles({ 'steam-1': { upscale: 'off', fpsLimit: 60, lowLatency: false } }), true);
  assert.equal(validGameProfiles({ 'steam-1': { upscale: 'max' } }), false);
  assert.equal(validGameProfiles({ 'steam-1': { fpsLimit: 61 } }), false);
  assert.equal(validGameProfiles({ 'steam-1': { sharpness: 50 } }), false);
  assert.equal(validGameProfiles({ 'nope': {} }), false);
  assert.equal(validGameProfiles([]), false);
});

test('the interface document checks every graphics key', () => {
  assert.doesNotThrow(() => validateGraphics(valid));
  for (const [key, value] of [['gameUpscale', 1], ['gameUpscaleQuality', 'ultra performance'], ['gameUpscaleSharpness', 101],
    ['gameUpscaleSharpness', 2.5], ['gameFpsLimit', 59], ['gameLowLatency', 'on'], ['gameProfiles', { 'steam-1': { upscale: 1 } }]])
    assert.throws(() => validateGraphics(Object.assign({}, valid, { [key]: value })), undefined, key);
  const parsed = parseDocument('interface', JSON.stringify({ gameUpscale: true, gameProfiles: { 'steam-570': { fpsLimit: 144 } } }));
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.gameUpscaleQuality, 'quality');
  assert.equal(parseDocument('interface', JSON.stringify({ gameFpsLimit: 1000 })).ok, false);
});

test('a profile overrides the defaults field by field', () => {
  const settings = graphicsSettings({ gameUpscale: true, gameUpscaleQuality: 'balanced', gameFpsLimit: 120,
    gameProfiles: { 'steam-570': { upscale: 'off' }, 'steam-730': { fpsLimit: 0, lowLatency: true } } });
  assert.deepEqual(effectiveProfile(settings, 'steam-570'), { upscale: 'off', sharpness: 50, fpsLimit: 120, lowLatency: false, custom: true });
  assert.deepEqual(effectiveProfile(settings, 'steam-730'), { upscale: 'balanced', sharpness: 50, fpsLimit: 0, lowLatency: true, custom: true });
  assert.deepEqual(effectiveProfile(settings, 'steam-1'), { upscale: 'balanced', sharpness: 50, fpsLimit: 120, lowLatency: false, custom: false });
  assert.equal(effectiveProfile(graphicsSettings({}), 'steam-1').upscale, 'off');
  assert.equal(effectiveProfile(graphicsSettings({ gameUpscale: 'yes', gameProfiles: 7 }), 'steam-1').upscale, 'off');
});

test('changing a field keeps the rest, and default removes it', () => {
  let profiles = withGameProfile({}, 'steam-570', 'upscale', 'performance');
  profiles = withGameProfile(profiles, 'steam-570', 'fpsLimit', 60);
  assert.deepEqual(profiles, { 'steam-570': { upscale: 'performance', fpsLimit: 60 } });
  profiles = withGameProfile(profiles, 'steam-570', 'upscale', 'default');
  assert.deepEqual(profiles, { 'steam-570': { fpsLimit: 60 } });
  assert.deepEqual(withGameProfile(profiles, 'steam-570', 'fpsLimit', 'default'), {});
  assert.deepEqual(withGameProfile(profiles, 'steam-570', 'fpsLimit', 61), profiles);
  assert.deepEqual(withGameProfile(profiles, 'bad key', 'fpsLimit', 60), profiles);
  assert.deepEqual(withGameProfile(profiles, 'steam-570', 'sharpness', 60), profiles);
});

test('launchers get the launch option only while some game would change', () => {
  assert.equal(launchHookWanted(graphicsSettings({})), false);
  assert.equal(launchHookWanted(graphicsSettings({ gameProfiles: { 'steam-1': { upscale: 'off', lowLatency: false } } })), false);
  assert.equal(launchHookWanted(graphicsSettings({ gameProfiles: { 'steam-1': { upscale: 'ultra' } } })), true);
  assert.equal(launchHookWanted(graphicsSettings({ gameFpsLimit: 60 })), true);
  assert.equal(launchHookWanted(graphicsSettings({ gameUpscale: true })), true);
});

test('the game renders at the FSR scale of the screen, in even pixels', () => {
  assert.deepEqual(renderSize(2560, 1440, 'quality'), { width: 1706, height: 960 });
  assert.deepEqual(renderSize(3840, 2160, 'performance'), { width: 1920, height: 1080 });
  assert.deepEqual(renderSize(1920, 1080, 'ultra'), { width: 1476, height: 830 });
  assert.equal(renderSize(0, 1080, 'quality'), null);
  assert.equal(renderSize(1920, 1080, 'native'), null);
  assert.equal(gamescopeSharpness(100), 0);
  assert.equal(gamescopeSharpness(0), 20);
  assert.equal(gamescopeSharpness(50), 10);
  assert.equal(gamescopeSharpness('x'), 10);
});

test('the per-game list shows installed games and profiles of removed ones', () => {
  const rows = profileRows([{ id: 'steam-2', title: 'beta', subtitle: 'Steam', icon: '/i.jpg' }, { id: 'steam-1', title: 'Alpha' },
    { id: 'app-firefox', title: 'Firefox' }, { id: 'steam-1', title: 'Again' }], { 'lutris-9': { fpsLimit: 60 }, 'steam-2': {} });
  assert.deepEqual(rows.map(row => [row.key, row.title, row.installed]),
    [['steam-1', 'Alpha', true], ['steam-2', 'beta', true], ['lutris-9', 'lutris-9', false]]);
  assert.equal(rows[1].icon, '/i.jpg');
  assert.deepEqual(profileRows(null, null), []);
});

test('launcher rows tell what is done and what waits for the launcher to close', async () => {
  const { launcherRows } = await import('../../quickshell/logic/game-graphics.mjs');
  const report = { launchers: [{ id: 'steam', state: 'hooked', games: 3 }, { id: 'heroic', state: 'waiting' },
    { id: 'lutris', state: 'absent' }, { id: 'other', state: 'hooked' }] };
  const rows = launcherRows(report, true);
  assert.deepEqual(rows.map(row => [row.id, row.count, row.other || row.status]),
    [['steam', 3, '{count} games ready'], ['heroic', 0, 'Quit {name} to finish']]);
  assert.match(rows[1].help, /adds its launch option/);
  assert.match(launcherRows({ launchers: [{ id: 'heroic', state: 'waiting' }] }, false)[0].help, /takes its launch option out/);
  assert.deepEqual(launcherRows({ launchers: [{ id: 'steam', state: 'hooked', games: 3 }] }, false), []);
  const error = launcherRows({ launchers: [{ id: 'lutris', state: 'error', reason: 'python-yaml is missing' }] }, true)[0];
  assert.deepEqual([error.error, error.args.reason], [true, 'python-yaml is missing']);
  assert.match(launcherRows({ launchers: [{ id: 'steam', state: 'flatpak' }] }, true)[0].help, /Flatpak/);
  assert.deepEqual(launcherRows(null, true), []);
});

test('a game line names only what differs from the defaults', async () => {
  const { profileSummary } = await import('../../quickshell/logic/game-graphics.mjs');
  assert.deepEqual(profileSummary({}), [{ text: 'Uses the defaults' }]);
  assert.deepEqual(profileSummary({ upscale: 'balanced', fpsLimit: 60, lowLatency: true }),
    [{ text: 'FSR Balanced' }, { text: '{fps} FPS', args: { fps: 60 } }, { text: 'Low latency' }]);
  assert.deepEqual(profileSummary({ upscale: 'off', fpsLimit: 0, lowLatency: false }),
    [{ text: 'No upscaling' }, { text: 'No frame limit' }, { text: 'Normal latency' }]);
});
