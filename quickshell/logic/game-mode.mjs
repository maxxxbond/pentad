// Game mode (services/GameMode.qml). A game is found by the first rule that matches:
//
//   1. the person's own rule for the app: interface.gameRules { "<class>": "game" | "never" };
//   2. the window's Wayland content type, when the compositor reports "game";
//   3. Steam and Proton (steam_app_<id>) and Gamescope;
//   4. the known game classes in game-identification.mjs;
//   5. the app's desktop entry carrying the category "Game" (Lutris, Heroic and Bottles write one).
//
// A fullscreen window alone is never enough: a film or slides are not a game. The mode is on while a
// game covers the screen and has the focus; with the game still open but out of focus the session is
// "away", so the island can offer the way back, and every effect is undone until the game returns.
import { isRecognizedGameClass } from './game-identification.mjs';

export const gameDefaults = Object.freeze({
  gameMode: true,
  gamePlaySpace: true,
  gameHoldNotifications: true,
  gameKeepAwake: true,
  gameNightLightOff: true,
  gamePerformance: true,
});
export const gameToggleKeys = Object.freeze(Object.keys(gameDefaults));
export const gameRuleValues = Object.freeze(['auto', 'game', 'never']);
export const maxGameRules = 200;
const maxKeyLength = 128;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// The key a rule is stored under: the window class, lower case.
export function gameKey(value) {
  return String(value || '').trim().toLocaleLowerCase().slice(0, maxKeyLength);
}

export function validGameRules(value) {
  if (!isObject(value)) return false;
  const entries = Object.entries(value);
  return entries.length <= maxGameRules && entries.every(([key, rule]) =>
    key !== '' && key.length <= maxKeyLength && key === gameKey(key) && (rule === 'game' || rule === 'never'));
}

// The rules after one change; "auto" removes the entry.
export function withGameRule(rules, key, rule) {
  const next = Object.assign({}, isObject(rules) ? rules : {});
  const name = gameKey(key);
  if (!name) return next;
  if (rule === 'game' || rule === 'never') next[name] = rule;
  else delete next[name];
  return next;
}

export function gameSettings(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const flag = key => typeof value[key] === 'boolean' ? value[key] : gameDefaults[key];
  return {
    enabled: flag('gameMode'),
    playSpace: flag('gamePlaySpace'),
    holdNotifications: flag('gameHoldNotifications'),
    keepAwake: flag('gameKeepAwake'),
    nightLightOff: flag('gameNightLightOff'),
    performance: flag('gamePerformance'),
    rules: validGameRules(value.gameRules) ? value.gameRules : {},
  };
}

// Why a window is a game, or '' when it is not. `client` carries what Hyprland reports for the window
// (class, initialClass, contentType) and `categories` the categories of its desktop entry.
export function gameReason(client, { rules = {}, categories = [] } = {}) {
  if (!isObject(client)) return '';
  const keys = [client.class, client.appClass, client.initialClass, client.appId].map(gameKey).filter(Boolean);
  const ruled = keys.map(key => isObject(rules) ? rules[key] : undefined).find(rule => rule === 'game' || rule === 'never');
  if (ruled) return ruled === 'game' ? 'rule' : '';
  if (gameKey(client.contentType) === 'game') return 'content-type';
  if (keys.some(key => /^steam_app_\d+$/.test(key))) return 'steam';
  if (keys.some(key => key === 'gamescope' || key === '.gamescope-wrapped')) return 'gamescope';
  if (keys.some(key => isRecognizedGameClass(key))) return 'known';
  if (Array.isArray(categories) && categories.some(category => gameKey(category) === 'game')) return 'category';
  return '';
}

// Rows for Settings → Games: every app with a rule, then every game seen this session, by name.
export function knownGames(seen, rules) {
  const rows = new Map();
  for (const game of Array.isArray(seen) ? seen : []) {
    const key = gameKey(game && game.key);
    if (key && !rows.has(key)) rows.set(key, { key, name: String(game.name || key), rule: 'auto' });
  }
  if (isObject(rules)) {
    for (const [key, rule] of Object.entries(rules)) {
      if (rule !== 'game' && rule !== 'never') continue;
      rows.set(key, { key, name: rows.has(key) ? rows.get(key).name : key, rule });
    }
  }
  return Array.from(rows.values()).sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
    || a.key.localeCompare(b.key));
}

export function idleGame() {
  return { phase: 'idle', address: '', key: '', title: '', reason: '', since: 0 };
}

// The session after one look at the desktop. `focused` is the focused window when it is a game that
// covers the screen ({ address, key, title, reason }), else null; `open` lists the addresses of every
// open window. A second game taking the screen starts a new session.
export function advanceGame(session, { focused = null, open = [] } = {}, now = 0) {
  const current = isObject(session) ? session : idleGame();
  if (focused && focused.address) {
    const same = current.phase !== 'idle' && current.address === focused.address;
    return { phase: 'playing', address: String(focused.address), key: gameKey(focused.key),
      title: String(focused.title || current.title || ''), reason: String(focused.reason || ''),
      since: same ? current.since : now };
  }
  if (current.phase !== 'idle' && Array.isArray(open) && open.includes(current.address))
    return current.phase === 'away' ? current : Object.assign({}, current, { phase: 'away' });
  return current.phase === 'idle' ? current : idleGame();
}

// Every game still open, the one last played first: { address, key, title, since }. The session names
// only the game that last had the screen; a game it replaced keeps waiting here until it closes, so the
// island can lead back to each of them. `open` lists the addresses of every open window.
export function trackGames(games, session, open) {
  const alive = new Set((Array.isArray(open) ? open : []).map(String));
  let list = (Array.isArray(games) ? games : []).filter(game => isObject(game) && alive.has(String(game.address)));
  if (isObject(session) && session.phase !== 'idle' && session.address && alive.has(String(session.address))) {
    const entry = { address: String(session.address), key: String(session.key || ''), title: String(session.title || ''),
      since: Number(session.since) || 0 };
    list = [entry].concat(list.filter(game => game.address !== entry.address));
  }
  return list;
}

// The waiting game `step` places from `address` (the island's mouse wheel), wrapping around; the first
// game when `address` is not among them.
export function stepGame(games, address, step) {
  const list = Array.isArray(games) ? games : [];
  if (!list.length) return '';
  const index = list.findIndex(game => game.address === address);
  if (index < 0) return String(list[0].address);
  const next = ((index + Math.trunc(step || 0)) % list.length + list.length) % list.length;
  return String(list[next].address);
}

export function gameElapsedSeconds(session, now) {
  return isObject(session) && session.phase !== 'idle' && session.since > 0
    ? Math.max(0, Math.floor((now - session.since) / 1000)) : 0;
}

// What the mode changes when a game takes the screen, given the switches and the machine as it is
// now. Each entry says what to put back afterwards, so nothing the person set by hand is lost: night
// light is switched off only when it was on, and the power profile changes only when "performance"
// exists and is not already chosen.
export function enterEffects(settings, { night = false, nightAvailable = false, profile = '', profiles = [] } = {}) {
  const options = settings || gameSettings({});
  if (!options.enabled) return { notifications: false, awake: false, night: false, profile: '' };
  return {
    notifications: options.holdNotifications,
    awake: options.keepAwake,
    night: options.nightLightOff && nightAvailable && night === true,
    profile: options.performance && Array.isArray(profiles) && profiles.includes('performance')
      && profile && profile !== 'performance' ? String(profile) : '',
  };
}

// How many notifications arrived since the session began; the summary at its end counts them.
export function heldSince(history, since) {
  return (Array.isArray(history) ? history : [])
    .filter(record => record && Number.isFinite(record.receivedAt) && record.receivedAt >= since).length;
}

// The Play space. A game that takes the screen on an ordinary workspace moves to a workspace of its
// own, numbered from 9000, so the work it covered stays where it was and the overview shows the game
// in its Play column. A game already alone on a Play workspace stays.
export const PLAY_SPACE_START = 9000;
const addressPattern = /^0x[\da-f]{1,16}$/i;
const workspacePattern = /^[1-9]\d{0,9}$/;

export function isPlayWorkspace(workspaceId) {
  return workspacePattern.test(String(workspaceId)) && Number(workspaceId) >= PLAY_SPACE_START;
}

// Where to move the game: { workspaceId, sourceWorkspaceId, lua, legacy }, or null when it stays.
// `taken` lists the workspace ids in use.
export function playSpaceMove(client, taken) {
  if (!isObject(client) || !addressPattern.test(String(client.address))) return null;
  const source = String(client.workspaceId || '');
  if (!workspacePattern.test(source) || isPlayWorkspace(source)) return null;
  const used = new Set((Array.isArray(taken) ? taken : []).map(String));
  let id = PLAY_SPACE_START;
  while (used.has(String(id)) && id < PLAY_SPACE_START + 1000) id++;
  if (used.has(String(id))) return null;
  const window = 'address:' + client.address;
  return { workspaceId: String(id), sourceWorkspaceId: source,
    lua: 'hl.dsp.window.move({ window = ' + JSON.stringify(window) + ', workspace = ' + JSON.stringify(String(id)) + ', follow = true })',
    legacy: 'movetoworkspace ' + id + ',' + window };
}

// The way back when the game closes: the workspace it came from, but only while the person is still
// looking at the now empty Play workspace. Anywhere else they have already moved on.
export function playSpaceReturn(route, focusedWorkspaceId) {
  if (!isObject(route) || String(focusedWorkspaceId) !== String(route.workspaceId)
      || !workspacePattern.test(String(route.sourceWorkspaceId))) return null;
  const source = String(route.sourceWorkspaceId);
  return { workspaceId: source,
    lua: 'hl.dsp.focus({ workspace = ' + JSON.stringify(source) + ', on_current_monitor = true })',
    legacy: 'focusworkspaceoncurrentmonitor ' + source };
}
