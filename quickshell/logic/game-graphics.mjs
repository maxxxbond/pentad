// Graphics for games (Settings → Games → Graphics): FSR upscaling through Gamescope, a frame limit and
// low latency, for every game or per game. The values live in the interface document; the launcher
// helper (tools/pentad_play.py, `pentad play -- <command>`) reads them when a game starts, because
// Gamescope has to start the game itself. A profile keeps only the fields that differ from the defaults.
//
//   interface.gameProfiles { "<game>": { upscale?: "off" | <quality>, fpsLimit?: <limit>, lowLatency?: bool,
//                                        replayLength?: <seconds> | "off", replayQuality?: <quality>,
//                                        refresh?: "max" | <Hz>,
//                                        voiceLevel?: <percent>, musicLevel?: <percent>,
//                                        screen?: "auto" | <output>, fullscreen?: bool } }
//
// The first three reach the game through `pentad play`; the rest the shell applies itself while the
// game is open (services/GameHub.qml): its own instant replay length, the screen's refresh rate, and
// how loud voice chat and music play next to it. The screen does both: `pentad play` puts it first in
// the game's list of displays (SDL_VIDEO_DISPLAY_PRIORITY), so the game picks it and its resolution
// itself (an upscaled game renders at that screen's size), and the shell moves the window there if it still opens
// elsewhere. Full screen is the shell's alone: the game's window is made full screen when it opens.
//
//   interface.gameScreen       "" for wherever the game opens, or an output name (DP-1…)
//   interface.gameFullscreen   every game full screen
//
// Game keys are the ids of Spotlight's games source: steam-<appid>, heroic-<runner>-<app>, lutris-<id>.

export const upscaleQualities = Object.freeze(['ultra', 'quality', 'balanced', 'performance']);
// How much smaller the game renders than the screen, per quality (AMD's FSR scale factors).
export const upscaleRatios = Object.freeze({ ultra: 1.3, quality: 1.5, balanced: 1.7, performance: 2 });
export const fpsLimits = Object.freeze([0, 30, 40, 45, 60, 72, 90, 120, 144, 165, 240]);
export const maxGameProfiles = 500;
// Per game only: the instant replay lengths (logic/instant-replay.mjs LENGTHS), the refresh rates a
// game can ask its screen for ("max" is the fastest the screen has at its resolution), and the levels
// of voice chat and music while the game plays.
export const replayLengths = Object.freeze([15, 30, 60, 120, 300, 600, 1200, 3600, 7200]);
// A game's own replay quality (logic/instant-replay.mjs QUALITIES). Its replay length "off" keeps the
// background buffer stopped while that game is open; the record key still records it on purpose.
export const replayQualities = Object.freeze(['standard', 'high', 'ultra']);
export const replayQualityLabels = Object.freeze({ standard: 'Standard', high: 'High', ultra: 'Ultra' });
const replayClipLabels = Object.freeze({ standard: 'Standard clips', high: 'High quality clips', ultra: 'Ultra quality clips' });
export const refreshChoices = Object.freeze(['max', 60, 75, 100, 120, 144, 165, 180, 240, 280, 360]);
export const mixLevels = Object.freeze([0, 10, 25, 50, 75, 100]);
export const profileFields = Object.freeze(['upscale', 'fpsLimit', 'lowLatency', 'replayLength', 'replayQuality', 'refresh',
  'voiceLevel', 'musicLevel', 'screen', 'fullscreen']);
// An output name as Hyprland gives it (DP-1, HDMI-A-1, eDP-1); a profile's "auto" is wherever the game opens.
const outputPattern = /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/;
export const validOutput = value => typeof value === 'string' && outputPattern.test(value);
const validScreenSetting = value => value === '' || validOutput(value);
export const qualityLabels = Object.freeze({ ultra: 'FSR Ultra quality', quality: 'FSR Quality', balanced: 'FSR Balanced', performance: 'FSR Performance' });

export const graphicsDefaults = Object.freeze({
  gameUpscale: false,
  gameUpscaleQuality: 'quality',
  gameUpscaleSharpness: 50,
  gameFpsLimit: 0,
  gameLowLatency: false,
  gameLatestDlss: false,
  gameScreen: '',
  gameFullscreen: false,
});

const keyPattern = /^(?:steam-\d{1,12}|lutris-\d{1,12}|heroic-(?:legendary|gog|nile|sideload)-[^\s/]{1,200})$/;
const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const validSharpness = value => Number.isInteger(value) && value >= 0 && value <= 100;

export function validGameKey(key) {
  return typeof key === 'string' && keyPattern.test(key);
}

export function validProfile(profile) {
  if (!isObject(profile)) return false;
  return Object.entries(profile).every(([field, value]) => {
    if (field === 'upscale') return value === 'off' || upscaleQualities.includes(value);
    if (field === 'fpsLimit') return fpsLimits.includes(value);
    if (field === 'lowLatency') return typeof value === 'boolean';
    if (field === 'replayLength') return value === 'off' || replayLengths.includes(value);
    if (field === 'replayQuality') return replayQualities.includes(value);
    if (field === 'refresh') return refreshChoices.includes(value);
    if (field === 'voiceLevel' || field === 'musicLevel') return mixLevels.includes(value);
    if (field === 'screen') return value === 'auto' || validOutput(value);
    if (field === 'fullscreen') return typeof value === 'boolean';
    return false;
  });
}

export function validGameProfiles(value) {
  if (!isObject(value)) return false;
  const entries = Object.entries(value);
  return entries.length <= maxGameProfiles && entries.every(([key, profile]) => validGameKey(key) && validProfile(profile));
}

// The interface document's graphics keys, checked; throws on a wrong value (logic/config.mjs).
export function validateGraphics(value) {
  if (typeof value.gameUpscale !== 'boolean') throw new Error('Invalid upscaling toggle');
  if (!upscaleQualities.includes(value.gameUpscaleQuality)) throw new Error('Invalid upscaling quality');
  if (!validSharpness(value.gameUpscaleSharpness)) throw new Error('Invalid upscaling sharpness');
  if (!fpsLimits.includes(value.gameFpsLimit)) throw new Error('Invalid frame limit');
  if (typeof value.gameLowLatency !== 'boolean') throw new Error('Invalid low latency toggle');
  if (typeof value.gameLatestDlss !== 'boolean') throw new Error('Invalid latest DLSS toggle');
  if (!validScreenSetting(value.gameScreen)) throw new Error('Invalid game screen');
  if (typeof value.gameFullscreen !== 'boolean') throw new Error('Invalid game full screen toggle');
  if (!validGameProfiles(value.gameProfiles)) throw new Error('Invalid game profiles');
}

export function graphicsSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  return {
    upscale: typeof value.gameUpscale === 'boolean' ? value.gameUpscale : graphicsDefaults.gameUpscale,
    quality: upscaleQualities.includes(value.gameUpscaleQuality) ? value.gameUpscaleQuality : graphicsDefaults.gameUpscaleQuality,
    sharpness: validSharpness(value.gameUpscaleSharpness) ? value.gameUpscaleSharpness : graphicsDefaults.gameUpscaleSharpness,
    fpsLimit: fpsLimits.includes(value.gameFpsLimit) ? value.gameFpsLimit : graphicsDefaults.gameFpsLimit,
    lowLatency: typeof value.gameLowLatency === 'boolean' ? value.gameLowLatency : graphicsDefaults.gameLowLatency,
    latestDlss: typeof value.gameLatestDlss === 'boolean' ? value.gameLatestDlss : graphicsDefaults.gameLatestDlss,
    screen: validScreenSetting(value.gameScreen) ? value.gameScreen : graphicsDefaults.gameScreen,
    fullscreen: typeof value.gameFullscreen === 'boolean' ? value.gameFullscreen : graphicsDefaults.gameFullscreen,
    profiles: validGameProfiles(value.gameProfiles) ? value.gameProfiles : {},
  };
}

// What a game gets when it starts: its own profile over the defaults. `upscale` is "off" or a quality.
export function effectiveProfile(settings, key) {
  const base = isObject(settings) ? settings : graphicsSettings({});
  const own = isObject(base.profiles) && isObject(base.profiles[key]) ? base.profiles[key] : {};
  return {
    upscale: own.upscale !== undefined ? own.upscale : (base.upscale ? base.quality : 'off'),
    sharpness: base.sharpness,
    fpsLimit: own.fpsLimit !== undefined ? own.fpsLimit : base.fpsLimit,
    lowLatency: own.lowLatency !== undefined ? own.lowLatency : base.lowLatency,
    custom: Object.keys(own).length > 0,
  };
}

// The profiles after one change; "default" removes the field, and an empty profile is removed.
export function withGameProfile(profiles, key, field, value) {
  const next = Object.assign({}, isObject(profiles) ? profiles : {});
  if (!validGameKey(key) || !profileFields.includes(field)) return next;
  const own = Object.assign({}, isObject(next[key]) ? next[key] : {});
  if (value === 'default' || value === undefined || value === null) delete own[field];
  else own[field] = value;
  if (!validProfile(own)) return next;
  if (Object.keys(own).length) next[key] = own;
  else delete next[key];
  return next;
}

// Whether the launchers need Pentad's launch option: something has to change when a game starts.
export function launchHookWanted(settings) {
  const value = isObject(settings) ? settings : graphicsSettings({});
  if (value.upscale || value.fpsLimit > 0 || value.lowLatency || value.latestDlss || validOutput(value.screen)) return true;
  return Object.values(isObject(value.profiles) ? value.profiles : {}).some(profile =>
    (profile.upscale !== undefined && profile.upscale !== 'off') || profile.fpsLimit > 0 || profile.lowLatency === true
    || validOutput(profile.screen));
}

// The game's resolution for an output and a quality: even numbers, never above the output.
export function renderSize(width, height, quality) {
  const ratio = upscaleRatios[quality];
  if (!ratio || !(width > 0) || !(height > 0)) return null;
  const even = value => Math.max(2, Math.round(value / ratio / 2) * 2);
  return { width: Math.min(width, even(width)), height: Math.min(height, even(height)) };
}

// Gamescope's FSR sharpness runs from 0 (sharpest) to 20; the setting runs from 0 to 100 (sharpest).
export function gamescopeSharpness(percent) {
  const value = validSharpness(percent) ? percent : graphicsDefaults.gameUpscaleSharpness;
  return Math.round((100 - value) / 5);
}

// Rows for the per-game list: games from Spotlight's source (id, title, icon), then profiles of games
// that are no longer installed, so they can still be reset. Sorted by title.
export function profileRows(games, profiles) {
  const rows = new Map();
  for (const game of Array.isArray(games) ? games : []) {
    if (!isObject(game) || !validGameKey(game.id) || rows.has(game.id)) continue;
    rows.set(game.id, { key: game.id, title: String(game.title || game.id), store: String(game.subtitle || ''),
      icon: typeof game.icon === 'string' ? game.icon : '', installed: true });
  }
  for (const key of Object.keys(isObject(profiles) ? profiles : {})) {
    if (!rows.has(key) && validGameKey(key)) rows.set(key, { key, title: key, store: '', icon: '', installed: false });
  }
  return Array.from(rows.values()).sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: 'base' })
    || a.key.localeCompare(b.key));
}

const launcherNames = Object.freeze({ steam: 'Steam', heroic: 'Heroic', lutris: 'Lutris' });

// Rows for the launcher status under the graphics settings, from the helper's report. A row has a
// short status for the right side (`status`, or `one`/`other`/`count` for services.plural) and a
// longer `help`, both English source text with `args`. Launchers that are not installed are left out.
export function launcherRows(report, wanted) {
  const launchers = isObject(report) && Array.isArray(report.launchers) ? report.launchers : [];
  const rows = [];
  for (const launcher of launchers) {
    if (!isObject(launcher) || !launcherNames[launcher.id] || launcher.state === 'absent') continue;
    const name = launcherNames[launcher.id];
    const row = { id: launcher.id, name, status: '', one: '', other: '', count: 0, help: '', args: { name }, error: false };
    if (launcher.state === 'hooked' && wanted) {
      row.help = 'Its games start through Pentad, so the settings above reach them.';
      if (Number.isInteger(launcher.games)) Object.assign(row, { one: '{count} game ready', other: '{count} games ready', count: launcher.games });
      else row.status = 'Ready';
    } else if (launcher.state === 'waiting') {
      row.status = 'Quit {name} to finish';
      row.help = wanted ? '{name} writes its settings back when it quits, so Pentad adds its launch option once {name} is closed.'
        : '{name} writes its settings back when it quits, so Pentad takes its launch option out once {name} is closed.';
    } else if (launcher.state === 'flatpak') {
      row.status = 'Not supported';
      row.help = 'The Flatpak version of {name} cannot start programs outside its sandbox, so these settings do not reach its games.';
    } else if (launcher.state === 'error') {
      Object.assign(row, { status: 'Not changed', help: 'Could not change its settings: {reason}', error: true });
      row.args = { name, reason: String(launcher.reason || '') };
    } else continue;
    rows.push(row);
  }
  return rows;
}

// "30 s", "2 min" for a replay length.
export function lengthText(seconds) {
  if (seconds >= 3600 && seconds % 3600 === 0) return `${seconds / 3600} h`;
  return seconds < 60 ? `${seconds} s` : `${Math.round(seconds / 60)} min`;
}

// What the shell does for a game while it is open (services/GameHub.qml), from its profile: 0 and ''
// leave the replay length, its quality and the refresh rate as they are, a replay length of -1 keeps
// the buffer stopped for the game, and -1 leaves a sound level alone. `screen`
// is the output the game belongs on ('' for wherever it opens) and `fullscreen` whether its window is
// made full screen; both fall back to the settings for every game.
export function shellProfile(settings, key) {
  const base = isObject(settings) ? settings : graphicsSettings({});
  const own = key && isObject(base.profiles) && isObject(base.profiles[key]) ? base.profiles[key] : {};
  return {
    replayLength: own.replayLength === 'off' ? -1 : replayLengths.includes(own.replayLength) ? own.replayLength : 0,
    replayQuality: replayQualities.includes(own.replayQuality) ? own.replayQuality : '',
    refresh: refreshChoices.includes(own.refresh) ? own.refresh : '',
    voiceLevel: mixLevels.includes(own.voiceLevel) ? own.voiceLevel : -1,
    musicLevel: mixLevels.includes(own.musicLevel) ? own.musicLevel : -1,
    screen: own.screen === 'auto' ? '' : validOutput(own.screen) ? own.screen
      : validScreenSetting(base.screen) ? base.screen : '',
    fullscreen: typeof own.fullscreen === 'boolean' ? own.fullscreen : base.fullscreen === true,
  };
}

// The dispatches that put a game's window where its profile wants it, for hyprland.dispatch(lua,
// legacy), in order: onto the output `profile.screen` (to the workspace shown there) and full screen.
// `window` is { address, monitor (output name), fullscreen (Hyprland's 0-3) }; nothing is sent for
// what is already right. `playWorkspace` is the game's own Play workspace (services/GameMode.qml) when
// it has one: that workspace goes to the screen with it. The legacy dispatches act on the focused
// window, which the game is when it opens and after the move (follow).
export function placementDispatches(window, profile, playWorkspace) {
  if (!isObject(window) || !/^0x[0-9a-fA-F]{1,16}$/.test(String(window.address)) || !isObject(profile)) return [];
  const selector = JSON.stringify('address:' + window.address);
  const steps = [];
  if (validOutput(profile.screen) && validOutput(window.monitor) && window.monitor !== profile.screen) {
    const space = String(playWorkspace || '');
    if (/^\d{1,6}$/.test(space)) steps.push({ lua: 'hl.dsp.workspace.move({ workspace = ' + JSON.stringify(space) + ', monitor = '
      + JSON.stringify(profile.screen) + ' })', legacy: 'moveworkspacetomonitor ' + space + ' ' + profile.screen });
    else steps.push({ lua: 'hl.dsp.window.move({ window = ' + selector + ', monitor = ' + JSON.stringify(profile.screen) + ', follow = true })',
      legacy: 'movewindow mon:' + profile.screen });
  }
  if (profile.fullscreen === true && !(Number(window.fullscreen) >= 2)) {
    steps.push({ lua: 'hl.dsp.window.fullscreen({ window = ' + selector + ', mode = "fullscreen", action = "set" })',
      legacy: 'fullscreenstate 2 -1' });
  }
  return steps;
}

// The refresh rate to switch an output to for a game, or 0 to leave it: "max" is the fastest mode at
// the output's resolution, a number the fastest mode at or below it (else the slowest above).
// `output` is one of logic/display-layout.mjs outputsFrom().
export function refreshTarget(output, wanted) {
  if (!isObject(output) || !Array.isArray(output.modes) || !wanted) return 0;
  const rates = output.modes.filter(mode => mode.width === output.width && mode.height === output.height)
    .map(mode => Number(mode.refresh)).filter(rate => rate > 0).sort((a, b) => b - a);
  if (!rates.length) return 0;
  let rate = rates[0];
  if (wanted !== 'max') {
    const below = rates.filter(item => item <= Number(wanted) + 0.5);
    rate = below.length ? below[0] : rates[rates.length - 1];
  }
  return Math.abs(rate - Number(output.refresh)) < 0.05 ? 0 : rate;
}

// The parts of a game's line in the per-game list, as English source text: what differs from the
// defaults, or "Uses the defaults".
export function profileSummary(profile) {
  const own = isObject(profile) ? profile : {};
  const parts = [];
  if (own.upscale === 'off') parts.push({ text: 'No upscaling' });
  else if (upscaleQualities.includes(own.upscale)) parts.push({ text: qualityLabels[own.upscale] });
  if (own.fpsLimit === 0) parts.push({ text: 'No frame limit' });
  else if (fpsLimits.includes(own.fpsLimit)) parts.push({ text: '{fps} FPS', args: { fps: own.fpsLimit } });
  if (own.lowLatency === true) parts.push({ text: 'Low latency' });
  else if (own.lowLatency === false) parts.push({ text: 'Normal latency' });
  if (own.replayLength === 'off') parts.push({ text: 'Not recorded' });
  else if (replayLengths.includes(own.replayLength)) parts.push({ text: 'Replay {length}', args: { length: lengthText(own.replayLength) } });
  if (replayQualities.includes(own.replayQuality) && own.replayLength !== 'off') {
    parts.push({ text: replayClipLabels[own.replayQuality] });
  }
  if (own.refresh === 'max') parts.push({ text: 'Fastest refresh' });
  else if (refreshChoices.includes(own.refresh)) parts.push({ text: '{hz} Hz', args: { hz: own.refresh } });
  if (mixLevels.includes(own.voiceLevel)) parts.push({ text: 'Voice {percent}%', args: { percent: own.voiceLevel } });
  if (mixLevels.includes(own.musicLevel)) parts.push({ text: 'Music {percent}%', args: { percent: own.musicLevel } });
  if (own.screen === 'auto') parts.push({ text: 'Any screen' });
  else if (validOutput(own.screen)) parts.push({ text: 'On {screen}', args: { screen: own.screen } });
  if (own.fullscreen === true) parts.push({ text: 'Full screen' });
  else if (own.fullscreen === false) parts.push({ text: 'Not forced full screen' });
  return parts.length ? parts : [{ text: 'Uses the defaults' }];
}

