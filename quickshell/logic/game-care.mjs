// What game mode does around a game rather than for it (services/GameMode.qml):
//
//   background    a game left for another window gets quiet: its sound drops to a fifth and comes
//                 back as it was, and, when the person asks for it, the game is frozen until it has
//                 the screen again;
//   missed        notifications held while the game had the screen are counted, so the island can
//                 say what waited when the game closes;
//   play time     how long the person has played without a break, with an optional reminder after a
//                 chosen time and one at a late hour;
//   staying on    the computer does not go to sleep while a game is open or Steam downloads, and
//                 heavy background work (update checks, wallpaper rotation) waits.
//
// Pure functions only; the service runs the commands they return.

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// Settings → Games choices that are not switches.
export const breakChoices = Object.freeze([0, 60, 90, 120, 180]);
export const lateChoices = Object.freeze(['off', '22:00', '23:00', '00:00', '01:00']);
// Percent of the processor one background service may use while a game is open; 0 is no limit.
export const shareChoices = Object.freeze([5, 10, 25, 50, 0]);
export const careDefaults = Object.freeze({ gameBreakAfter: 120, gameLateAt: 'off', gameBackgroundShare: 10 });

export function validCareChoices(value) {
  const document = isObject(value) ? value : {};
  return breakChoices.includes(document.gameBreakAfter) && lateChoices.includes(document.gameLateAt)
    && shareChoices.includes(document.gameBackgroundShare);
}

export function careSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  return {
    breakAfter: breakChoices.includes(value.gameBreakAfter) ? value.gameBreakAfter : careDefaults.gameBreakAfter,
    lateAt: lateChoices.includes(value.gameLateAt) ? value.gameLateAt : careDefaults.gameLateAt,
    backgroundShare: shareChoices.includes(value.gameBackgroundShare) ? value.gameBackgroundShare : careDefaults.gameBackgroundShare,
  };
}

// Keeps background services to `share` percent of the processor each while it runs
// (tools/pentad_game_limits.py); `pid` is the game's process, whose own unit is left alone.
export function limitsCommand(helpersDir, share, pid) {
  const process = Math.trunc(Number(pid) || 0);
  return helpersDir && share > 0
    ? ['python3', helpersDir + '/pentad_game_limits.py', 'hold', String(process > 1 ? process : 0), String(share)] : [];
}

// --- Background --------------------------------------------------------------------------------

// The games to keep quiet: every game still open that is not the focused window. `games` is the
// service's list ({ address }), `focused` the address of the focused window.
export function backgroundGames(games, focused) {
  return (Array.isArray(games) ? games : [])
    .filter(game => isObject(game) && game.address && game.address !== focused)
    .map(game => String(game.address));
}

// The sound of a game in the background, as a share of its own level.
export const AWAY_VOLUME = 0.2;

// Reads the sound streams and the process tree in one go: pactl's JSON list of sink inputs, a line
// "--", then "pid ppid" per process.
export const audioReadCommand = Object.freeze(['sh', '-c', 'pactl -f json list sink-inputs; echo; echo --; ps -eo pid=,ppid=']);

function processTree(text) {
  const children = new Map();
  for (const line of String(text || '').split('\n')) {
    const match = /^\s*(\d+)\s+(\d+)\s*$/.exec(line);
    if (!match) continue;
    if (!children.has(match[2])) children.set(match[2], []);
    children.get(match[2]).push(match[1]);
  }
  return children;
}

// The process and every process it started, as strings.
export function familyOf(pid, psText) {
  const root = String(Math.trunc(Number(pid)) || '');
  if (!root || root === '0' || root === '1') return [];
  const children = processTree(psText);
  const family = [root], seen = new Set(family);
  for (let i = 0; i < family.length && family.length < 512; i++) {
    for (const child of children.get(family[i]) || []) {
      if (!seen.has(child)) { seen.add(child); family.push(child); }
    }
  }
  return family;
}

const channelValues = volume => isObject(volume)
  ? Object.keys(volume).map(key => Number(volume[key] && volume[key].value)).filter(value => Number.isFinite(value) && value >= 0)
  : [];

// The game's sound streams from audioReadCommand's output: [{ id, volumes }], `volumes` one raw
// value per channel. A stream counts when it belongs to the game's process or one it started.
export function gameStreams(text, pid) {
  const parts = String(text || '').split(/\n--\n/);
  let inputs;
  try {
    inputs = JSON.parse(String(parts[0] || '').trim());
  } catch (error) {
    return [];
  }
  if (!Array.isArray(inputs)) return [];
  const family = new Set(familyOf(pid, parts[1]));
  if (!family.size) return [];
  const streams = [];
  for (const input of inputs) {
    if (!isObject(input) || !Number.isInteger(input.index) || input.index < 0) continue;
    const owner = isObject(input.properties) ? String(input.properties['application.process.id'] || '') : '';
    const volumes = channelValues(input.volume);
    if (family.has(owner) && volumes.length) streams.push({ id: input.index, volumes });
  }
  return streams;
}

const quieter = volumes => volumes.map(value => Math.round(value * AWAY_VOLUME));
const volumeCommand = (id, volumes) => ['pactl', 'set-sink-input-volume', String(id)].concat(volumes.map(value => String(Math.round(value))));

// Lowers each stream; the result says what to put back: { commands, saved: [{ id, volumes, set }] }.
export function quietPlan(streams) {
  const saved = [], commands = [];
  for (const stream of Array.isArray(streams) ? streams : []) {
    const set = quieter(stream.volumes);
    saved.push({ id: stream.id, volumes: stream.volumes.slice(), set });
    commands.push(volumeCommand(stream.id, set));
  }
  return { commands, saved };
}

// Puts each stream back. With `current` (gameStreams read again) a stream whose level the person
// changed meanwhile is theirs and stays; without it, everything saved goes back.
export function restoreCommands(saved, current) {
  const now = Array.isArray(current) ? new Map(current.map(stream => [stream.id, stream.volumes])) : null;
  const commands = [];
  for (const entry of Array.isArray(saved) ? saved : []) {
    if (!isObject(entry) || !Array.isArray(entry.volumes)) continue;
    if (now) {
      const live = now.get(entry.id);
      if (!live || live.length !== entry.set.length || live.some((value, index) => Math.abs(value - entry.set[index]) > 1)) continue;
    }
    commands.push(volumeCommand(entry.id, entry.volumes));
  }
  return commands;
}

// Freezing a game in the background (SIGSTOP) and letting it run again (SIGCONT).
export function signalCommand(pid, freeze) {
  const process = Math.trunc(Number(pid));
  return Number.isInteger(process) && process > 1 ? ['kill', freeze ? '-STOP' : '-CONT', String(process)] : [];
}

// --- Missed notifications ------------------------------------------------------------------------

// The stretches the game had the screen, [[start, end]], `end` 0 while it still has it.
export function addStretch(stretches, playing, now) {
  const list = Array.isArray(stretches) ? stretches.slice() : [];
  const last = list.length ? list[list.length - 1] : null;
  const open = !!last && last[1] === 0;
  if (playing && !open) list.push([now, 0]);
  else if (!playing && open) list[list.length - 1] = [last[0], now];
  else return Array.isArray(stretches) ? stretches : list;
  return list;
}

const within = (time, stretches) => stretches.some(([start, end]) => time >= start && (end === 0 || time < end));

// What arrived while the game had the screen and is still in the notification center:
// { count, apps } with up to three app names, the latest first; null when nothing waits.
export function missedSummary(history, stretches) {
  const ranges = Array.isArray(stretches) ? stretches.filter(range => Array.isArray(range) && range.length === 2) : [];
  if (!ranges.length) return null;
  const records = (Array.isArray(history) ? history : [])
    .filter(record => isObject(record) && Number.isFinite(record.receivedAt) && within(record.receivedAt, ranges))
    .sort((a, b) => b.receivedAt - a.receivedAt);
  if (!records.length) return null;
  const apps = [];
  for (const record of records) {
    const name = String(record.app || '').trim();
    if (name && !apps.includes(name)) apps.push(name);
    if (apps.length === 3) break;
  }
  return { count: records.length, apps };
}

// --- Play time -----------------------------------------------------------------------------------

// A pause this long ends a stretch of play: the break reminder counts from the next game.
export const BREAK_RESETS_MS = 10 * 60 * 1000;

export function idleClock() {
  return { since: 0, lastPlayed: 0, breakReminded: 0, lateReminded: '' };
}

// The play clock after one tick. `since` is when the current stretch of play began; leaving the game
// for a while ends it.
export function advanceClock(clock, playing, now) {
  const current = isObject(clock) ? clock : idleClock();
  if (playing) {
    const fresh = !current.since || (current.lastPlayed && now - current.lastPlayed >= BREAK_RESETS_MS);
    return Object.assign({}, current, fresh ? { since: now, breakReminded: 0 } : {}, { lastPlayed: now });
  }
  if (current.since && now - current.lastPlayed >= BREAK_RESETS_MS)
    return Object.assign({}, current, { since: 0, breakReminded: 0 });
  return current;
}

const minutesOf = text => {
  const match = /^(\d\d):(\d\d)$/.exec(String(text));
  return match ? Number(match[1]) * 60 + Number(match[2]) : null;
};

// A late-hour window runs from the chosen time until five in the morning.
function inLateWindow(minutes, lateAt) {
  const start = minutesOf(lateAt);
  if (start === null) return false;
  const end = 5 * 60;
  return start > end ? minutes >= start || minutes < end : minutes >= start && minutes < end;
}

// What to remind about now, if anything: { reminder: { kind: 'break' | 'late', played }, clock } with
// the clock marked so the same reminder does not come twice. `local` is { minutes, night } where
// `night` names the evening the late window belongs to (one late reminder per night). The break
// reminder repeats each time another full length has passed.
export function playReminder(clock, settings, now, local) {
  const current = isObject(clock) ? clock : idleClock();
  const options = isObject(settings) ? settings : {};
  if (!current.since || current.lastPlayed !== now) return { reminder: null, clock: current };
  const played = Math.max(0, Math.floor((now - current.since) / 1000));
  const step = Number(options.breakAfter) * 60;
  if (step > 0 && played >= step) {
    const due = Math.floor(played / step);
    if (due > (current.breakReminded || 0))
      return { reminder: { kind: 'break', played }, clock: Object.assign({}, current, { breakReminded: due }) };
  }
  const where = isObject(local) ? local : {};
  if (options.lateAt && options.lateAt !== 'off' && inLateWindow(Number(where.minutes), options.lateAt)
      && where.night && current.lateReminded !== where.night)
    return { reminder: { kind: 'late', played }, clock: Object.assign({}, current, { lateReminded: String(where.night) }) };
  return { reminder: null, clock: current };
}

// The evening a moment belongs to: before five in the morning it is still the day before.
export function nightOf(date) {
  const day = new Date(date.getTime());
  if (day.getHours() < 5) day.setDate(day.getDate() - 1);
  return day.getFullYear() + '-' + String(day.getMonth() + 1).padStart(2, '0') + '-' + String(day.getDate()).padStart(2, '0');
}

// --- Staying on ----------------------------------------------------------------------------------

// tools/pentad_game_downloads.py prints { steam: bool, downloading: [{ appid, title }] }.
export function parseDownloads(text) {
  let data;
  try {
    data = JSON.parse(String(text || '').trim());
  } catch (error) {
    return { steam: false, downloading: [] };
  }
  if (!isObject(data)) return { steam: false, downloading: [] };
  const downloading = (Array.isArray(data.downloading) ? data.downloading : [])
    .filter(item => isObject(item) && /^\d+$/.test(String(item.appid)))
    .map(item => ({ appid: String(item.appid), title: String(item.title || '').slice(0, 160) }));
  return { steam: data.steam === true, downloading };
}

// Why the computer must stay on and background work wait: 'game', 'download' or ''.
export function stayOnReason({ games = 0, downloading = 0 } = {}) {
  if (games > 0) return 'game';
  if (downloading > 0) return 'download';
  return '';
}

// --- Between rounds --------------------------------------------------------------------------------

// A game adapter that reports when a round ends (kind "round") lets a break reminder wait for the
// end of the round instead of landing mid-fight. Rounds count as known when one ended in the last
// fifteen minutes; a reminder waits at most five minutes for the next one.
export const ROUNDS_KNOWN_MS = 15 * 60 * 1000;
export const ROUND_WAIT_MS = 5 * 60 * 1000;

// Whether a reminder that is due now should wait for the round to end. Only the break reminder
// waits; the late-hour one is about the clock, not the game.
export function waitsForRound(reminder, lastRound, now) {
  return isObject(reminder) && reminder.kind === 'break' && Number(lastRound) > 0
    && now - Number(lastRound) < ROUNDS_KNOWN_MS;
}

// A held reminder ({ reminder, at }) goes out when a round has ended since it was held or when it
// has waited long enough; the result is the reminder to show now, or null.
export function heldReminder(held, lastRound, now) {
  if (!isObject(held) || !isObject(held.reminder)) return null;
  const at = Number(held.at) || 0;
  if (Number(lastRound) > at || now - at >= ROUND_WAIT_MS) {
    const played = Math.max(0, Number(held.reminder.played) || 0) + Math.max(0, Math.floor((now - at) / 1000));
    return Object.assign({}, held.reminder, { played });
  }
  return null;
}
