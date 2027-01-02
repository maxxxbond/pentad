// The game hub (services/GameHub.qml): what the shell does with and after a game besides game mode.
//
//   settings      the hub's switches in Settings → Games;
//   game keys     which Spotlight game a window is (steam-730, heroic-gog-…), so its own profile applies;
//   sound mix     voice chat and music set to the game's levels when its streams show up;
//   highlights    a game adapter (logic/game-adapters.mjs) tells Pentad about a moment, and one big
//                 enough is saved as a clip without a key press;
//   summary       when a game closes: how long it ran, its frame rate and 1 % lows (MangoHud's log,
//                 read by tools/pentad_game_stats.py), the graphics card's temperature, and the
//                 captures made meanwhile;
//   play time     hours per game and day, kept for 60 days, for Spotlight and the summary;
//   downloads     Steam's downloads and shader processing, for the island;
//   highlights of the day   today's clips in one video;
//   privacy       popups and password prompts that appeared during a clip are blurred out of it.
//
// Pure functions only; the service runs the commands and keeps the state.

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const whole = value => Math.max(0, Math.floor(Number(value) || 0));

// --- Settings ------------------------------------------------------------------------------------

// How big a moment from a game adapter has to be for a clip of its own (its weight, 0 to 1).
export const highlightChoices = Object.freeze(['off', 'all', 'big', 'best']);
export const highlightThresholds = Object.freeze({ all: 0.25, big: 0.6, best: 0.9 });
// Values from before game adapters, when only Counter-Strike 2 was known.
const legacyHighlights = Object.freeze({ '3k': 'big', '4k': 'big', ace: 'best' });
export const hubDefaults = Object.freeze({
  gameCallsThrough: true,
  gameHighlights: 'big',
  gameSummary: true,
  gameFrameStats: true,
  gameDownloads: true,
  replayPrivacy: true,
  gameHubShelf: 'covers',
  gameHubColour: 'game',
  gameHubCutouts: true,
  gameDiagnostics: true,
  gameSaveBackups: true,
  gameWeekCard: true,
  gameFriends: false,
});
// How the game hub's Games page shows the games: tall box art, or square tiles like a console home.
export const shelfChoices = Object.freeze(['covers', 'icons']);
// Where the colour of a game's page comes from: the game's own art, or the shell's accent.
export const colourChoices = Object.freeze(['game', 'shell']);
const hubToggles = ['gameCallsThrough', 'gameSummary', 'gameFrameStats', 'gameDownloads', 'replayPrivacy'];

// The interface document's hub keys, checked; throws on a wrong value (logic/config.mjs).
export function validateHub(value) {
  for (const key of hubToggles)
    if (typeof value[key] !== 'boolean') throw new Error(`Invalid ${key}`);
  if (!highlightChoices.includes(value.gameHighlights) && !legacyHighlights[value.gameHighlights])
    throw new Error('Invalid automatic highlights');
  // Missing in documents from before the choice existed: read as the default.
  if (value.gameHubShelf !== undefined && !shelfChoices.includes(value.gameHubShelf))
    throw new Error('Invalid game hub shelf');
  if (value.gameHubColour !== undefined && !colourChoices.includes(value.gameHubColour))
    throw new Error('Invalid game hub colour');
  if (value.gameHubCutouts !== undefined && typeof value.gameHubCutouts !== 'boolean')
    throw new Error('Invalid game hub cut-outs');
  if (value.gameDiagnostics !== undefined && typeof value.gameDiagnostics !== 'boolean')
    throw new Error('Invalid game diagnostics');
  if (value.gameSaveBackups !== undefined && typeof value.gameSaveBackups !== 'boolean')
    throw new Error('Invalid save backups');
  if (value.gameWeekCard !== undefined && typeof value.gameWeekCard !== 'boolean')
    throw new Error('Invalid week card');
  if (value.gameFriends !== undefined && typeof value.gameFriends !== 'boolean')
    throw new Error('Invalid friends setting');
}

export function hubSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const flag = key => typeof value[key] === 'boolean' ? value[key] : hubDefaults[key];
  const highlights = highlightChoices.includes(value.gameHighlights) ? value.gameHighlights
    : legacyHighlights[value.gameHighlights] || hubDefaults.gameHighlights;
  return {
    callsThrough: flag('gameCallsThrough'),
    highlights,
    highlightWeight: highlightThresholds[highlights] === undefined ? Infinity : highlightThresholds[highlights],
    summary: flag('gameSummary'),
    frameStats: flag('gameFrameStats'),
    downloads: flag('gameDownloads'),
    privacy: flag('replayPrivacy'),
    shelf: shelfChoices.includes(value.gameHubShelf) ? value.gameHubShelf : hubDefaults.gameHubShelf,
    colour: colourChoices.includes(value.gameHubColour) ? value.gameHubColour : hubDefaults.gameHubColour,
    cutouts: typeof value.gameHubCutouts === 'boolean' ? value.gameHubCutouts : hubDefaults.gameHubCutouts,
    diagnostics: flag('gameDiagnostics'),
    saveBackups: flag('gameSaveBackups'),
    weekCard: flag('gameWeekCard'),
    friends: flag('gameFriends'),
  };
}

// --- Game keys -----------------------------------------------------------------------------------

// A Proton or Steam window class names the app id; anything else needs the process (pentad_play.py keys).
export function keyFromClass(windowClass) {
  const match = /^steam_app_(\d{1,12})$/.exec(String(windowClass || '').trim().toLowerCase());
  return match && match[1] !== '0' ? `steam-${match[1]}` : '';
}

// `pentad_play.py keys PID...` prints { "<pid>": "<key>" | "" }.
export function parseKeys(text) {
  let data;
  try {
    data = JSON.parse(String(text || '').trim());
  } catch (error) {
    return {};
  }
  const keys = {};
  if (!isObject(data)) return keys;
  for (const [pid, key] of Object.entries(data))
    if (/^\d+$/.test(pid) && typeof key === 'string' && key.length <= 220) keys[pid] = key;
  return keys;
}

// --- Sound mix -----------------------------------------------------------------------------------

// The streams to set for the game's levels: voice chat and music streams not set yet in this game
// (`done` lists their ids). `roleOf` gives a stream's role (logic/sound-mix.mjs streamRole).
export function mixChanges(streams, profile, done, roleOf) {
  const levels = { voice: isObject(profile) ? profile.voiceLevel : -1, music: isObject(profile) ? profile.musicLevel : -1 };
  const seen = Array.isArray(done) ? done : [];
  const changes = [];
  for (const stream of Array.isArray(streams) ? streams : []) {
    if (!isObject(stream) || seen.includes(String(stream.id))) continue;
    const role = typeof roleOf === 'function' ? roleOf(stream) : '';
    const level = levels[role];
    if (!(level >= 0)) continue;
    changes.push({ id: String(stream.id), volume: level / 100 });
  }
  return changes;
}

// --- Highlights ---------------------------------------------------------------------------------

// The stretch to save for a highlight: the shortest fixed save that covers it, or 0 for the whole
// buffer when none does. `windows` is logic/instant-replay.mjs SAVE_WINDOWS, `buffer` its length.
export function highlightSeconds(seconds, windows, buffer) {
  const fits = (Array.isArray(windows) ? windows : []).map(window => window.seconds)
    .filter(length => length >= seconds && length < buffer).sort((a, b) => a - b);
  return fits.length ? fits[0] : 0;
}

// --- Summary --------------------------------------------------------------------------------------

// Graphics card temperature samples (°C) → { average, peak }, or null.
export function temperatureStats(samples) {
  const list = (Array.isArray(samples) ? samples : []).map(Number).filter(value => value > 0 && value < 150);
  if (!list.length) return null;
  return { average: Math.round(list.reduce((sum, value) => sum + value, 0) / list.length), peak: Math.round(Math.max(...list)) };
}

// The summary the island shows when a game closes, or null when there is nothing worth saying.
export function sessionSummary({ title = '', played = 0, frames = null, temperature = null, captures = 0, highlights = 0 } = {}) {
  if (!title || whole(played) < 60) return null;
  const summary = { kind: 'game-summary', title: String(title), played: whole(played), captures: whole(captures), highlights: whole(highlights) };
  if (isObject(frames) && frames.fps > 0) Object.assign(summary, { fps: whole(frames.fps), low1: whole(frames.low1) });
  if (isObject(temperature) && temperature.peak > 0) Object.assign(summary, { temperature: whole(temperature.average), peak: whole(temperature.peak) });
  return summary;
}

// --- Play time ------------------------------------------------------------------------------------

export const KEEP_DAYS = 60;
// Finished sessions kept for the game hub's Stats tab.
export const KEEP_SESSIONS = 80;

export function dayOf(date) {
  return date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
}

// The play-time file ($XDG_STATE_HOME/pentad/play-time.json) → { games: { key: { title, days: { day: seconds } } } }.
export function parsePlayTime(text) {
  let data;
  try {
    data = JSON.parse(String(text || ''));
  } catch (error) {
    return { games: {} };
  }
  const games = {};
  const source = isObject(data) && isObject(data.games) ? data.games : {};
  for (const [key, game] of Object.entries(source).slice(0, 2000)) {
    if (!key || key.length > 220 || !isObject(game) || !isObject(game.days)) continue;
    const days = {};
    for (const [day, seconds] of Object.entries(game.days))
      if (/^\d{4}-\d\d-\d\d$/.test(day) && Number.isFinite(seconds) && seconds > 0) days[day] = Math.min(86400, Math.floor(seconds));
    games[key] = { title: String(game.title || key).slice(0, 160), days };
  }
  const recent = (isObject(data) && Array.isArray(data.recent) ? data.recent : []).map(recentSession).filter(Boolean).slice(-KEEP_SESSIONS);
  return { games, recent };
}

// --- Recent sessions (the game hub's Stats tab) ------------------------------------------------------


function recentSession(value) {
  if (!isObject(value) || typeof value.title !== 'string' || !value.title || !(value.ended > 0)) return null;
  const session = { title: value.title.slice(0, 160), key: typeof value.key === 'string' ? value.key.slice(0, 220) : '',
    played: whole(value.played), ended: whole(value.ended) };
  if (value.fps > 0) Object.assign(session, { fps: whole(value.fps), low1: whole(value.low1) });
  // What it left behind, for the week card (logic/game-library.mjs weekRecap).
  if (value.captures > 0) session.captures = whole(value.captures);
  if (value.highlights > 0) session.highlights = whole(value.highlights);
  return session;
}

// The history with one more finished session (a sessionSummary with its game key), the oldest
// dropped past KEEP_SESSIONS.
export function addSession(history, summary, key, ended) {
  const value = isObject(history) ? history : {};
  const session = isObject(summary) ? recentSession(Object.assign({}, summary, { key: String(key || ''), ended })) : null;
  const recent = (Array.isArray(value.recent) ? value.recent : []).concat(session ? [session] : []).slice(-KEEP_SESSIONS);
  return { games: isObject(value.games) ? value.games : {}, recent };
}

// The history after `seconds` more of play of one game on `day`; days older than KEEP_DAYS before
// `day` are dropped.
export function addPlayTime(history, key, title, day, seconds) {
  const games = Object.assign({}, isObject(history) && isObject(history.games) ? history.games : {});
  const recent = isObject(history) && Array.isArray(history.recent) ? history.recent : [];
  const add = whole(seconds);
  if (!key || !add || !/^\d{4}-\d\d-\d\d$/.test(day)) return { games, recent };
  const cutoff = shiftDay(day, -KEEP_DAYS);
  const game = isObject(games[key]) ? games[key] : { title: '', days: {} };
  const days = {};
  for (const [stamp, value] of Object.entries(game.days || {})) if (stamp >= cutoff) days[stamp] = value;
  days[day] = Math.min(86400, (days[day] || 0) + add);
  games[key] = { title: String(title || game.title || key), days };
  return { games, recent };
}

export function shiftDay(day, delta) {
  const [year, month, date] = String(day).split('-').map(Number);
  return dayOf(new Date(year, month - 1, date + delta));
}

function weekTotal(days, from, day) {
  let week = 0;
  for (const stamp of Object.keys(days)) if (stamp >= from && stamp <= day) week += days[stamp];
  return week;
}

// { today, week } in seconds for one game; the week is the last seven days with today.
export function playTotals(history, key, day) {
  const game = isObject(history) && isObject(history.games) ? history.games[key] : null;
  const days = isObject(game) && isObject(game.days) ? game.days : {};
  const from = shiftDay(day, -6);
  const week = weekTotal(days, from, day);
  return { today: days[day] || 0, week };
}

// Weekly ranking totals for the requested keys only, using one local calendar boundary.
// No history is retained; the caller owns the consent and lifetime of the projection.
export function weeklyPlayTotals(history, keys, day) {
  const totals = Object.create(null);
  if (!Array.isArray(keys) || !keys.length) return totals;
  const games = isObject(history) && isObject(history.games) ? history.games : {};
  const from = shiftDay(day, -6);
  for (const key of keys) {
    const game = games[key];
    totals[key] = isObject(game) && isObject(game.days) ? weekTotal(game.days, from, day) : 0;
  }
  return totals;
}

// --- Steam downloads -------------------------------------------------------------------------------

// tools/pentad_game_downloads.py → { steam, downloading: [{ appid, title, done, total, phase }], shaders: [{ appid, title }] }.
export function parseDownloadProgress(text) {
  let data;
  try {
    data = JSON.parse(String(text || '').trim());
  } catch (error) {
    return { steam: false, downloading: [], shaders: [] };
  }
  if (!isObject(data)) return { steam: false, downloading: [], shaders: [] };
  const games = list => (Array.isArray(list) ? list : []).filter(item => isObject(item) && /^\d+$/.test(String(item.appid)));
  return {
    steam: data.steam === true,
    downloading: games(data.downloading).map(item => ({ appid: String(item.appid), title: String(item.title || '').slice(0, 160),
      done: Math.max(0, Number(item.done) || 0), total: Math.max(0, Number(item.total) || 0),
      phase: ['download', 'install', 'update'].includes(item.phase) ? item.phase : 'download',
      art: typeof item.art === 'string' && item.art.startsWith('/') ? item.art.slice(0, 4096) : '' })),
    shaders: games(data.shaders).map(item => ({ appid: String(item.appid), title: String(item.title || '').slice(0, 160) })),
  };
}

// How fast Steam is downloading: the previous sample { done, at, rate, key } and this one give bytes a
// second, eased so one slow manifest write does not swing it. A new set of games or bytes going back
// (Steam moved from downloading to installing) starts over at 0.
export function downloadRate(previous, progress, at) {
  const downloading = isObject(progress) && Array.isArray(progress.downloading) ? progress.downloading : [];
  const key = downloading.map(item => item.appid + ':' + item.phase).join(',');
  const done = downloading.reduce((sum, item) => sum + Math.min(item.done, item.total), 0);
  if (!downloading.length || !isObject(previous) || previous.key !== key || !(at > previous.at) || done < previous.done)
    return { key, done, at, rate: 0 };
  const now = (done - previous.done) / ((at - previous.at) / 1000);
  return { key, done, at, rate: previous.rate > 0 ? previous.rate * 0.5 + now * 0.5 : now };
}

// What the island says about Steam: { title, count, progress (0..1 or null), shaders, done, total, rate,
// art } or null. `rate` is downloadRate's.
export function downloadActivity(progress, rate = 0) {
  if (!isObject(progress)) return null;
  const downloading = Array.isArray(progress.downloading) ? progress.downloading : [];
  const shaders = Array.isArray(progress.shaders) ? progress.shaders : [];
  if (downloading.length) {
    const first = downloading[0];
    const total = downloading.reduce((sum, item) => sum + item.total, 0);
    const done = downloading.reduce((sum, item) => sum + Math.min(item.done, item.total), 0);
    return { title: first.title, count: downloading.length, progress: total > 0 ? done / total : null, shaders: false,
      done, total, rate: Number.isFinite(rate) && rate > 0 ? rate : 0, art: first.art || '' };
  }
  if (shaders.length) return { title: shaders[0].title, count: shaders.length, progress: null, shaders: true, done: 0, total: 0 };
  return null;
}

// --- Highlights of the day -------------------------------------------------------------------------

export const REEL_MAX_CLIPS = 40;

// Today's clips (not recordings or screenshots), oldest first, at most REEL_MAX_CLIPS.
// `captures` is logic/instant-replay.mjs parseCaptures().
export function reelClips(captures, now) {
  const day = dayOf(new Date(now));
  return (Array.isArray(captures) ? captures : [])
    .filter(capture => isObject(capture) && capture.kind === 'clip' && dayOf(new Date(capture.modified)) === day
      && !/(^|\/)Highlights[_-]/.test(capture.path))
    .sort((a, b) => a.modified - b.modified)
    .slice(-REEL_MAX_CLIPS);
}

// The file job that joins them (services/Jobs.qml start()), or null with fewer than two.
export function reelJob(clips, fileUri, now) {
  if (!Array.isArray(clips) || clips.length < 2) return null;
  return {
    toolId: 'pentad.media', actionId: 'media.reel', label: 'Highlights of the day', source: 'clip',
    options: { name: 'Highlights_' + dayOf(new Date(now)) },
    inputs: clips.map(clip => ({ uri: fileUri(clip.path), name: String(clip.path).split('/').pop(), mimeType: 'video/mp4',
      sizeBytes: clip.bytes || 0, kind: 'file' })),
    timeoutMs: 60 * 60 * 1000,
  };
}

// --- Privacy ---------------------------------------------------------------------------------------

// Something private on a screen for a while: { output, from, to (0 while it shows), x, y, width,
// height } in the output's pixels.
export const SPAN_PAD_MS = 600;

// The spans to blur in a capture of `output` that covers [start, end] (ms), in the capture's own
// seconds: [{ from, to, x, y, width, height }]. Overlapping spans of the same box merge.
export function redactions(spans, output, start, end) {
  const list = [];
  for (const span of Array.isArray(spans) ? spans : []) {
    if (!isObject(span) || span.output !== output) continue;
    const from = Math.max(start, span.from - SPAN_PAD_MS);
    const to = Math.min(end, (span.to > 0 ? span.to : end) + SPAN_PAD_MS);
    if (to <= from || !(span.width > 0) || !(span.height > 0)) continue;
    list.push({ from: Math.round((from - start) / 100) / 10, to: Math.round((to - start) / 100) / 10,
      x: whole(span.x), y: whole(span.y), width: whole(span.width), height: whole(span.height) });
  }
  return list;
}

// Spans still worth keeping: open ones and those that ended within `keepMs`.
export function keepSpans(spans, now, keepMs) {
  return (Array.isArray(spans) ? spans : []).filter(span => isObject(span) && (span.to === 0 || now - span.to <= keepMs));
}

// A span opening or closing for `id` (one per surface).
export function withSpan(spans, id, box, now) {
  const list = Array.isArray(spans) ? spans.slice() : [];
  const open = list.findIndex(span => span.id === id && span.to === 0);
  const same = open >= 0 && box && ['output', 'x', 'y', 'width', 'height'].every(key => list[open][key] === box[key]);
  if (same) return spans;
  if (open >= 0) list[open] = Object.assign({}, list[open], { to: now });
  if (box && box.width > 0 && box.height > 0)
    list.push({ id, output: String(box.output), from: now, to: 0, x: whole(box.x), y: whole(box.y), width: whole(box.width), height: whole(box.height) });
  return list;
}

// --- Friends playing ---------------------------------------------------------------------------------

// tools/pentad_steam_friends.py → { ok, playing: [{ id, name, game, appid }], problem }.
export function parseFriends(text) {
  let data;
  try {
    data = JSON.parse(String(text || '').trim());
  } catch (error) {
    return { ok: false, playing: [], problem: 'offline' };
  }
  if (!isObject(data) || data.ok !== true)
    return { ok: false, playing: [], problem: isObject(data) && typeof data.problem === 'string' ? data.problem.slice(0, 20) : 'offline' };
  const playing = (Array.isArray(data.playing) ? data.playing : [])
    .filter(item => isObject(item) && /^7656\d{13}$/.test(String(item.id)) && item.game && /^\d{1,20}$/.test(String(item.appid)))
    .map(item => ({ id: String(item.id), name: String(item.name || item.id).slice(0, 64), game: String(item.game).slice(0, 120), appid: String(item.appid) }));
  return { ok: true, playing, problem: '' };
}

// A friend is told about once per game in this long.
export const FRIEND_QUIET_MS = 30 * 60 * 1000;

// The friends who started a game since the last answer, and the map of when each friend and game was
// last told about ({ "id/appid": ms }). The first answer after the shell starts tells nothing, so a
// restart does not list everyone who already plays.
export function friendsStarted(before, after, told, now) {
  const seen = isObject(told) ? Object.assign({}, told) : {};
  for (const key of Object.keys(seen)) if (now - seen[key] >= FRIEND_QUIET_MS) delete seen[key];
  if (!Array.isArray(before)) return { started: [], told: seen };
  const was = new Set(before.map(item => item.id + '/' + item.appid));
  const started = [];
  for (const item of Array.isArray(after) ? after : []) {
    const key = item.id + '/' + item.appid;
    if (was.has(key) || seen[key]) continue;
    seen[key] = now;
    started.push(item);
  }
  return { started, told: seen };
}

// The island's line for friends who just started playing: one friend, or several in the same game,
// or several in different games ({ kind: 'game-friends', names, game, count, id }).
export function friendsEvent(started) {
  const list = Array.isArray(started) ? started : [];
  if (!list.length) return null;
  const sameGame = list.every(item => item.appid === list[0].appid);
  return { kind: 'game-friends', names: list.slice(0, 3).map(item => item.name), count: list.length,
    game: sameGame ? list[0].game : '', id: list.length === 1 ? list[0].id : '' };
}
