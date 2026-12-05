// The game hub (services/GameHub.qml): what the shell does with and after a game besides game mode.
//
//   settings      the hub's switches in Settings → Games;
//   game keys     which Spotlight game a window is (steam-730, heroic-gog-…), so its own profile applies;
//   sound mix     voice chat and music set to the game's levels when its streams show up;
//   highlights    Counter-Strike 2 tells Pentad about kills and rounds (Game State Integration), and a
//                 3K, 4K, ace or MVP round is saved as a clip without a key press;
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

export const highlightChoices = Object.freeze(['off', '3k', '4k', 'ace']);
export const hubDefaults = Object.freeze({
  gameCallsThrough: true,
  gameHighlights: '3k',
  gameHighlightMvp: false,
  gameSummary: true,
  gameFrameStats: true,
  gameDownloads: true,
  replayPrivacy: true,
});
const hubToggles = ['gameCallsThrough', 'gameHighlightMvp', 'gameSummary', 'gameFrameStats', 'gameDownloads', 'replayPrivacy'];

// The interface document's hub keys, checked; throws on a wrong value (logic/config.mjs).
export function validateHub(value) {
  for (const key of hubToggles)
    if (typeof value[key] !== 'boolean') throw new Error(`Invalid ${key}`);
  if (!highlightChoices.includes(value.gameHighlights)) throw new Error('Invalid automatic highlights');
}

export function hubSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const flag = key => typeof value[key] === 'boolean' ? value[key] : hubDefaults[key];
  return {
    callsThrough: flag('gameCallsThrough'),
    highlights: highlightChoices.includes(value.gameHighlights) ? value.gameHighlights : hubDefaults.gameHighlights,
    highlightMvp: flag('gameHighlightMvp'),
    summary: flag('gameSummary'),
    frameStats: flag('gameFrameStats'),
    downloads: flag('gameDownloads'),
    privacy: flag('replayPrivacy'),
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

// --- Counter-Strike 2 highlights ------------------------------------------------------------------

export const CS2_APPID = '730';
// tools/pentad_gsi.py writes CS2's config for this port and listens on it.
export const GSI_PORT = 31377;
// A multi-kill counts as finished this long after its last kill, unless the round ends first.
export const SETTLE_MS = 6000;
// Kept before the first kill.
export const LEAD_MS = 6000;
const thresholds = { '3k': 3, '4k': 4, ace: 5 };

// One payload from CS2 → the facts the highlights need, or null when it is not about the person
// playing (spectating, the main menu) or not from Pentad's config.
export function parseGsi(payload, token) {
  if (!isObject(payload)) return null;
  if (token && (!isObject(payload.auth) || payload.auth.token !== token)) return null;
  const provider = isObject(payload.provider) ? payload.provider : {};
  const player = isObject(payload.player) ? payload.player : {};
  if (String(provider.appid || '') !== CS2_APPID) return null;
  const own = provider.steamid && player.steamid && String(provider.steamid) === String(player.steamid);
  const round = isObject(payload.round) ? payload.round : {};
  const map = isObject(payload.map) ? payload.map : {};
  const state = isObject(player.state) ? player.state : {};
  const stats = isObject(player.match_stats) ? player.match_stats : {};
  return {
    own: !!own,
    live: map.phase === 'live' || map.phase === 'overtime',
    roundNumber: whole(map.round),
    roundPhase: String(round.phase || ''),
    roundKills: whole(state.round_kills),
    mvps: whole(stats.mvps),
    health: whole(state.health),
  };
}

export function idleTracker() {
  return { round: -1, kills: 0, firstAt: 0, lastAt: 0, saved: false, mvps: -1, mvpAt: 0 };
}

// The tracker after one payload at `now`, and the clip to save now, if any:
// { tracker, save: null | { label, kills, seconds } }. `seconds` covers the whole multi-kill with a
// little before and after; the service picks the save stretch from it.
export function advanceHighlights(tracker, facts, now, settings) {
  let next = Object.assign(idleTracker(), isObject(tracker) ? tracker : {});
  const options = isObject(settings) ? settings : hubSettings({});
  if (!facts || !facts.own || !facts.live) return { tracker: next, save: null };
  if (facts.roundNumber !== next.round) next = Object.assign(idleTracker(), { round: facts.roundNumber, mvps: next.mvps });
  if (facts.roundKills > next.kills) {
    next.kills = facts.roundKills;
    next.lastAt = now;
    if (!next.firstAt) next.firstAt = now;
  }
  let save = null;
  const needed = thresholds[options.highlights] || 0;
  const roundOver = facts.roundPhase === 'over';
  if (needed && !next.saved && next.kills >= needed && (roundOver || facts.health === 0 || now - next.lastAt >= SETTLE_MS)) {
    next.saved = true;
    // The clip ends now, so it reaches back to a little before the first kill.
    save = { label: next.kills >= 5 ? 'ace' : `${next.kills}k`, kills: next.kills,
      seconds: Math.ceil((now - next.firstAt + LEAD_MS) / 1000) };
  }
  // MVP of the round: counted once the stats rise (they arrive after the round ends).
  if (next.mvps >= 0 && facts.mvps > next.mvps && options.highlightMvp && !save && !next.saved && next.kills > 0) {
    next.saved = true;
    save = { label: 'mvp', kills: next.kills, seconds: Math.ceil((now - next.firstAt + LEAD_MS) / 1000) };
  }
  next.mvps = facts.mvps;
  return { tracker: next, save };
}

// The stretch to save for a highlight: the shortest fixed save that covers it, or 0 for the whole
// buffer when none does. `windows` is logic/instant-replay.mjs SAVE_WINDOWS, `buffer` its length.
export function highlightSeconds(seconds, windows, buffer) {
  const fits = (Array.isArray(windows) ? windows : []).map(window => window.seconds)
    .filter(length => length >= seconds && length < buffer).sort((a, b) => a - b);
  return fits.length ? fits[0] : 0;
}

export const highlightTitles = Object.freeze({ '3k': '3 kills', '4k': '4 kills', ace: 'Ace', mvp: 'Round MVP' });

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
  return { games };
}

// The history after `seconds` more of play of one game on `day`; days older than KEEP_DAYS before
// `day` are dropped.
export function addPlayTime(history, key, title, day, seconds) {
  const games = Object.assign({}, isObject(history) && isObject(history.games) ? history.games : {});
  const add = whole(seconds);
  if (!key || !add || !/^\d{4}-\d\d-\d\d$/.test(day)) return { games };
  const cutoff = shiftDay(day, -KEEP_DAYS);
  const game = isObject(games[key]) ? games[key] : { title: '', days: {} };
  const days = {};
  for (const [stamp, value] of Object.entries(game.days || {})) if (stamp >= cutoff) days[stamp] = value;
  days[day] = Math.min(86400, (days[day] || 0) + add);
  games[key] = { title: String(title || game.title || key), days };
  return { games };
}

export function shiftDay(day, delta) {
  const [year, month, date] = String(day).split('-').map(Number);
  return dayOf(new Date(year, month - 1, date + delta));
}

// { today, week } in seconds for one game; the week is the last seven days with today.
export function playTotals(history, key, day) {
  const game = isObject(history) && isObject(history.games) ? history.games[key] : null;
  const days = isObject(game) && isObject(game.days) ? game.days : {};
  const from = shiftDay(day, -6);
  let week = 0;
  for (const [stamp, seconds] of Object.entries(days)) if (stamp >= from && stamp <= day) week += seconds;
  return { today: days[day] || 0, week };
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
      phase: ['download', 'install', 'update'].includes(item.phase) ? item.phase : 'download' })),
    shaders: games(data.shaders).map(item => ({ appid: String(item.appid), title: String(item.title || '').slice(0, 160) })),
  };
}

// What the island says about Steam: { title, count, progress (0..1 or null), shaders } or null.
export function downloadActivity(progress) {
  if (!isObject(progress)) return null;
  const downloading = Array.isArray(progress.downloading) ? progress.downloading : [];
  const shaders = Array.isArray(progress.shaders) ? progress.shaders : [];
  if (downloading.length) {
    const first = downloading[0];
    const total = downloading.reduce((sum, item) => sum + item.total, 0);
    const done = downloading.reduce((sum, item) => sum + Math.min(item.done, item.total), 0);
    return { title: first.title, count: downloading.length, progress: total > 0 ? done / total : null, shaders: false,
      done, total };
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
