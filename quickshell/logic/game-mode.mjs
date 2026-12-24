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
  gameGamemode: true,
  gameHideBar: true,
  gameAdaptiveSync: true,
  gameTearing: false,
  gameAwayQuiet: true,
  gameAwayPause: false,
  gameStayOn: true,
  gameHoldBackground: true,
  gameLimitBackground: true,
  gamePlayTime: true,
});
export const gameToggleKeys = Object.freeze(Object.keys(gameDefaults));
export const gameRuleValues = Object.freeze(['auto', 'game', 'never']);
export const maxGameRules = 200;
const maxKeyLength = 128;
const addressPattern = /^0x[\da-f]{1,16}$/i;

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
    gamemode: flag('gameGamemode'),
    hideBar: flag('gameHideBar'),
    adaptiveSync: flag('gameAdaptiveSync'),
    tearing: flag('gameTearing'),
    awayQuiet: flag('gameAwayQuiet'),
    awayPause: flag('gameAwayPause'),
    stayOn: flag('gameStayOn'),
    holdBackground: flag('gameHoldBackground'),
    limitBackground: flag('gameLimitBackground'),
    playTime: flag('gamePlayTime'),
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
// exists and is not already chosen. `pid`, `output` and `address` name the game's process, its screen
// and its window: GameMode is asked for that process, the bar is hidden on that screen only, and
// tearing is allowed for that window only.
export function enterEffects(settings, { night = false, nightAvailable = false, profile = '', profiles = [],
  pid = 0, output = '', address = '' } = {}) {
  const options = settings || gameSettings({});
  const none = { notifications: false, awake: false, night: false, profile: '', gamemode: 0, bar: '',
    adaptiveSync: false, tearing: '', limits: null };
  if (!options.enabled) return none;
  const process = Number(pid);
  const window = String(address || '');
  return {
    notifications: options.holdNotifications,
    awake: options.keepAwake,
    night: options.nightLightOff && nightAvailable && night === true,
    profile: options.performance && Array.isArray(profiles) && profiles.includes('performance')
      && profile && profile !== 'performance' ? String(profile) : '',
    gamemode: options.gamemode && Number.isInteger(process) && process > 1 ? process : 0,
    bar: options.hideBar ? String(output || '') : '',
    adaptiveSync: options.adaptiveSync,
    tearing: options.tearing && addressPattern.test(window) ? window : '',
    limits: options.limitBackground ? { pid: Number.isInteger(process) && process > 1 ? process : 0 } : null,
  };
}

// GameMode (Feral's gamemoded, the "gamemode" package) for the game's process, held for as long as the
// command runs: it registers the process over D-Bus, waits, and unregisters it when stopped. A game
// already started with gamemoderun is registered once only, so its own registration is left alone.
// Without gamemoded the call fails and the command just waits.
const gamemodeCall = 'busctl --user call com.feralinteractive.GameMode /com/feralinteractive/GameMode com.feralinteractive.GameMode';
export function gamemodeCommand(pid) {
  const process = Number(pid);
  if (!Number.isInteger(process) || process <= 1) return [];
  const script = 'ok=; [ "$(' + gamemodeCall + ' RegisterGame i "$1" 2>/dev/null)" = "i 0" ] && ok=1; '
    + 'trap \'[ -n "$ok" ] && ' + gamemodeCall + ' UnregisterGame i "$1" >/dev/null 2>&1; kill $w 2>/dev/null; exit 0\' TERM INT HUP; '
    + 'while :; do sleep 3600 & w=$!; wait $w; done';
  return ['sh', '-c', script, 'pentad-gamemode', String(process)];
}

// What other programs may know about games, one line in $XDG_RUNTIME_DIR/pentad-game.state (and
// `pentad game status`): "playing", "open" (a game waits behind other windows) or "none", then the
// shell's process id, so a reader can tell a line left behind by a shell that died.
export const gameStateFile = 'pentad-game.state';
export function gamePresence(playing, games) {
  return playing ? 'playing' : Array.isArray(games) && games.length ? 'open' : 'none';
}
export function gameStateText(presence, pid) {
  return presence + ' ' + Math.trunc(Number(pid) || 0) + '\n';
}

// Keeps background services to a share of the processor while it runs (tools/pentad_game_limits.py).
export function limitsCommand(helpersDir, limits) {
  return helpersDir && limits ? ['python3', helpersDir + '/pentad_game_limits.py', 'hold', String(limits.pid)] : [];
}

// Adaptive sync and tearing are Hyprland options. The mode reads both first (`syncReadCommand`, two
// JSON answers split by a line "--") and changes only what is off: VRR goes to 2 (fullscreen only),
// so it applies to the game's fullscreen and nothing else, and allow_tearing turns on so the game's
// window, marked "immediate", may tear. Afterwards each option it changed gets its earlier value.
export const syncReadCommand = Object.freeze(['sh', '-c',
  'hyprctl getoption misc:vrr -j; echo; echo --; hyprctl getoption general:allow_tearing -j']);

function optionValue(text) {
  let data;
  try {
    data = JSON.parse(String(text || '').trim());
  } catch (error) {
    return undefined;
  }
  if (!isObject(data)) return undefined;
  const raw = 'int' in data ? data.int : 'value' in data ? data.value : 'data' in data ? data.data
    : 'str' in data ? data.str : undefined;
  if (raw === true || raw === false) return raw ? 1 : 0;
  const number = Number(raw);
  return raw === undefined || raw === null || raw === '' || !Number.isFinite(number) ? undefined : Math.round(number);
}

// { vrr, tearing } as numbers, each undefined when it could not be read.
export function parseSyncOptions(text) {
  const parts = String(text || '').split(/\n--\n/);
  return { vrr: optionValue(parts[0]), tearing: optionValue(parts[1]) };
}

// What to change: { vrr: { from, to } | null, tearing: { from, to } | null }. An option that could
// not be read is left alone.
export function syncChanges(effects, live) {
  const now = isObject(live) ? live : {};
  const plan = isObject(effects) ? effects : {};
  return {
    vrr: plan.adaptiveSync && now.vrr === 0 ? { from: 0, to: 2 } : null,
    tearing: plan.tearing && now.tearing === 0 ? { from: 0, to: 1 } : null,
  };
}

// hyprctl argument lists that set the options to `to` (forward) or back to `from`.
export function syncCommands(changes, usingLua, back = false) {
  const value = change => back ? change.from : change.to;
  const entries = [];
  if (isObject(changes) && isObject(changes.vrr)) entries.push(['misc', 'vrr', String(Math.trunc(value(changes.vrr)))]);
  if (isObject(changes) && isObject(changes.tearing)) entries.push(['general', 'allow_tearing', value(changes.tearing) ? 'true' : 'false']);
  if (!entries.length) return [];
  if (!usingLua) return entries.map(([section, key, item]) => ['hyprctl', 'keyword', section + ':' + key, item]);
  return [['hyprctl', 'eval', 'hl.config({ ' + entries.map(([section, key, item]) => section + ' = { ' + key + ' = ' + item + ' }').join(', ') + ' })']];
}

// Marks the game's window "immediate", the window property that lets it tear.
export function tearingWindowCommand(address) {
  return addressPattern.test(String(address)) ? ['hyprctl', 'setprop', 'address:' + address, 'immediate', '1'] : [];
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
