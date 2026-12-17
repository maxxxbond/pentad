// Game adapters (services/GameAdapters.qml, tools/pentad_game_adapters.py).
//
// An adapter is a manifest without code that says where a game's data comes from and which moments
// count. Pentad installs it from a link after showing what it may do, writes the game's config,
// listens while the game is open and runs the adapter's rules; a moment arrives here as
// { adapter, rule, kind, label, weight, seconds } and the game hub saves a clip of it.
//
// This module matches adapters to the open game, decides whether a moment becomes a clip (the
// person's threshold and the limits every adapter has), and words permissions and failures.
// Pure functions only.

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// A clip at most every 20 s and 20 an hour from one adapter, and one moment of a kind across
// adapters within 10 s; an adapter that reports more than 30 moments a minute stops for the session.
export const MIN_GAP_MS = 20000;
export const HOUR_LIMIT = 20;
export const SAME_MOMENT_MS = 10000;
export const FLOOD_LIMIT = 30;
export const KINDS = Object.freeze(['multikill', 'ace', 'mvp', 'clutch', 'boss', 'win', 'death', 'achievement', 'round', 'custom']);

// The manifest ids an open game answers to: its key (steam-730, heroic-gog-…) and its window class.
export function gameIds(key, windowClass) {
  const ids = [];
  const text = String(key || '');
  let match = /^steam-(\d{1,12})$/.exec(text);
  if (match) ids.push('steam/' + match[1]);
  match = /^heroic-(legendary|gog|nile)-(\S{1,200})$/.exec(text);
  if (match) ids.push('heroic/' + match[1] + '/' + match[2]);
  match = /^steam_app_(\d{1,12})$/.exec(String(windowClass || '').trim().toLowerCase());
  if (match && ids.indexOf('steam/' + match[1]) < 0) ids.push('steam/' + match[1]);
  return ids;
}

function windowMatches(entry, windowClass) {
  const name = String(windowClass || '').trim().toLowerCase();
  return entry.indexOf('window/') === 0 && name !== '' && name.indexOf(entry.slice(7)) === 0;
}

export function adapterFits(adapter, key, windowClass) {
  if (!isObject(adapter) || !Array.isArray(adapter.games)) return false;
  const ids = gameIds(key, windowClass);
  return adapter.games.some(entry => ids.indexOf(entry) >= 0 || windowMatches(String(entry), windowClass));
}

// The adapters that run for the open games: enabled, intact, and one per game (the first by id),
// so two adapters for the same game never both save clips. `games` is [{ key, windowClass }].
export function runningAdapters(adapters, games) {
  const usable = (Array.isArray(adapters) ? adapters : [])
    .filter(adapter => isObject(adapter) && adapter.enabled === true && !adapter.problem)
    .sort((a, b) => String(a.id).localeCompare(String(b.id)));
  const chosen = [];
  for (const game of Array.isArray(games) ? games : []) {
    const found = usable.find(adapter => adapterFits(adapter, game.key, game.windowClass));
    if (found && chosen.indexOf(found.id) < 0) chosen.push(found.id);
  }
  return chosen;
}

// Window class beginnings that installed adapters claim (window/minecraft), so game mode treats
// those windows as games (logic/game-identification.mjs).
export function windowPrefixes(adapters) {
  const found = [];
  for (const adapter of Array.isArray(adapters) ? adapters : []) {
    if (!isObject(adapter) || adapter.enabled !== true || adapter.problem || !Array.isArray(adapter.games)) continue;
    for (const entry of adapter.games) {
      const text = String(entry);
      if (/^window\/[a-z0-9][a-z0-9 ._-]{2,63}$/.test(text) && found.indexOf(text.slice(7)) < 0) found.push(text.slice(7));
    }
  }
  return found;
}

// One line from `pentad_game_adapters.py run`: { event } | { problem } | { status } | null.
export function parseRunLine(line) {
  let data;
  try {
    data = JSON.parse(String(line || ''));
  } catch (error) {
    return null;
  }
  if (!isObject(data)) return null;
  if (isObject(data.event)) {
    const event = data.event;
    const weight = Number(event.weight);
    const seconds = Math.round(Number(event.seconds));
    if (KINDS.indexOf(event.kind) < 0 || !(weight >= 0 && weight <= 1) || !(seconds >= 1 && seconds <= 600)) return null;
    const label = String(event.label || '').replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 40);
    return { event: { adapter: String(event.adapter || '').slice(0, 104), rule: String(event.rule || '').slice(0, 32),
      kind: event.kind, label: label || 'Highlight', weight, seconds } };
  }
  if (typeof data.problem === 'string') return { problem: data.problem.slice(0, 40), port: Number(data.port) || 0 };
  if (typeof data.status === 'string') return { status: data.status.slice(0, 40) };
  return null;
}

export function idleLimiter() {
  return { saved: {}, recent: [], seen: {}, paused: [] };
}

// Whether a moment becomes a clip at `now` (ms): { save, reason, limiter }. `weight` is the person's
// threshold (logic/game-hub.mjs hubSettings().highlightWeight).
export function decideMoment(limiter, event, now, weight) {
  const state = Object.assign(idleLimiter(), isObject(limiter) ? limiter : {});
  const next = { saved: Object.assign({}, state.saved), recent: state.recent.slice(), seen: Object.assign({}, state.seen),
    paused: state.paused.slice() };
  if (!isObject(event)) return { save: false, reason: 'invalid', limiter: next };
  const adapter = event.adapter;
  if (next.paused.indexOf(adapter) >= 0) return { save: false, reason: 'paused', limiter: next };
  const seen = (next.seen[adapter] || []).filter(at => now - at < 60000).concat([now]);
  next.seen[adapter] = seen;
  if (seen.length > FLOOD_LIMIT) {
    next.paused.push(adapter);
    return { save: false, reason: 'flood', limiter: next };
  }
  if (!(event.weight >= weight)) return { save: false, reason: 'below', limiter: next };
  next.recent = next.recent.filter(item => now - item.at < SAME_MOMENT_MS);
  if (next.recent.some(item => item.kind === event.kind && item.adapter !== adapter)) return { save: false, reason: 'same', limiter: next };
  const saved = (next.saved[adapter] || []).filter(at => now - at < 3600000);
  if (saved.length && now - saved[saved.length - 1] < MIN_GAP_MS) return { save: false, reason: 'gap', limiter: next };
  if (saved.length >= HOUR_LIMIT) return { save: false, reason: 'hour', limiter: next };
  next.saved[adapter] = saved.concat([now]);
  next.recent.push({ adapter, kind: event.kind, at: now });
  return { save: true, reason: '', limiter: next };
}

// What an adapter may do, as English sentences with {placeholders} for the page to translate:
// [{ text, args }], ending with what it may not do.
export function permissionLines(permissions) {
  const lines = [];
  for (const item of Array.isArray(permissions) ? permissions : []) {
    if (!isObject(item)) continue;
    if (item.kind === 'listen-local')
      lines.push({ text: 'Receives what the game sends to this computer', args: {} });
    else if (item.kind === 'game-file-add')
      lines.push({ text: 'Adds a settings file to the game\'s folder', args: {} });
    else if (item.kind === 'read-file')
      lines.push({ text: 'Reads {path}', args: { path: friendlyPath(item.path) } });
    else if (item.kind === 'save-clips')
      lines.push({ text: 'Can save clips from instant replay', args: {} });
  }
  lines.push({ text: 'No network, no other files and no programs', args: {} });
  return lines;
}

export function friendlyPath(path) {
  return String(path || '')
    .replace(/^\$\{home\}\//, '~/')
    .replace(/^\$\{data\}\//, '~/.local/share/')
    .replace(/^\$\{state\}\//, '~/.local/state/')
    .replace(/^\$\{install\}\//, 'the game folder/')
    .replace(/^\$\{prefix\}\//, 'the game\'s Windows folder/');
}

// The permissions of an update that are new, worded like permissionLines (without the closing line).
export function addedLines(added) {
  return permissionLines(added).slice(0, -1);
}

export function shortCommit(commit) {
  return typeof commit === 'string' ? commit.slice(0, 7) : '';
}

// Words for a helper failure, in English; the page translates them.
export function reasonText(reason) {
  return {
    'invalid-url': 'Enter an https:// link to a git repository.',
    'invalid-ref': 'That branch name is not valid.',
    'no-ref': 'That branch does not exist.',
    'not-found': 'No public repository at that link.',
    offline: 'Could not reach the server.',
    timeout: 'Downloading took too long.',
    'no-git': 'Installing from a link needs git.',
    'no-adapter': 'No game adapter (manifest.json with adapterApi) in that repository.',
    'invalid-manifest': 'The adapter\'s manifest is not valid.',
    exists: 'This adapter is already installed.',
    'exists-local': 'An adapter with this name was added by hand. Remove its folder first.',
    'too-large': 'The adapter is too large.',
    symlink: 'The adapter contains links to other files.',
    expired: 'Look the link up again.',
    'consent-changed': 'The adapter changed since you looked. Look it up again.',
    'not-installed': 'This adapter is not installed.',
    local: 'This adapter was added by hand; change its folder instead.',
    changed: 'Its files changed after installing, so it does not run. Install it again.',
    'wrong-folder': 'Its folder does not match its id.',
    'no-previous': 'There is no earlier version to go back to.',
    'game-missing': 'The game is not installed yet. Pentad sets it up once it is.',
    'no-port': 'No free port for the game to send to.',
    'port-busy': 'Another program uses the port. Restart the game after closing it.',
    'not-prepared': 'Not set up yet. Turn it off and on again.',
    io: 'Could not write the game\'s settings file.',
  }[reason] || 'Something went wrong.';
}

export function validLink(value) {
  return typeof value === 'string' && /^https:\/\/[A-Za-z0-9.-]+(?::\d+)?\/\S+$/.test(value.trim()) && value.trim().length <= 500;
}
