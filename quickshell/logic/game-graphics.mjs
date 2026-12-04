// Graphics for games (Settings → Games → Graphics): FSR upscaling through Gamescope, a frame limit and
// low latency, for every game or per game. The values live in the interface document; the launcher
// helper (tools/pentad_play.py, `pentad play -- <command>`) reads them when a game starts, because
// Gamescope has to start the game itself. A profile keeps only the fields that differ from the defaults.
//
//   interface.gameProfiles { "<game>": { upscale?: "off" | <quality>, fpsLimit?: <limit>, lowLatency?: bool } }
//
// Game keys are the ids of Spotlight's games source: steam-<appid>, heroic-<runner>-<app>, lutris-<id>.

export const upscaleQualities = Object.freeze(['ultra', 'quality', 'balanced', 'performance']);
// How much smaller the game renders than the screen, per quality (AMD's FSR scale factors).
export const upscaleRatios = Object.freeze({ ultra: 1.3, quality: 1.5, balanced: 1.7, performance: 2 });
export const fpsLimits = Object.freeze([0, 30, 40, 45, 60, 72, 90, 120, 144, 165, 240]);
export const maxGameProfiles = 500;
export const qualityLabels = Object.freeze({ ultra: 'FSR Ultra quality', quality: 'FSR Quality', balanced: 'FSR Balanced', performance: 'FSR Performance' });

export const graphicsDefaults = Object.freeze({
  gameUpscale: false,
  gameUpscaleQuality: 'quality',
  gameUpscaleSharpness: 50,
  gameFpsLimit: 0,
  gameLowLatency: false,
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
  if (!validGameKey(key) || !['upscale', 'fpsLimit', 'lowLatency'].includes(field)) return next;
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
  if (value.upscale || value.fpsLimit > 0 || value.lowLatency) return true;
  return Object.values(isObject(value.profiles) ? value.profiles : {}).some(profile =>
    (profile.upscale !== undefined && profile.upscale !== 'off') || profile.fpsLimit > 0 || profile.lowLatency === true);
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
  return parts.length ? parts : [{ text: 'Uses the defaults' }];
}

