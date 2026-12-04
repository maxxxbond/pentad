// The shell driven by a gamepad (services/Gamepad.qml, helper tools/pentad_gamepad.py). Qt-free.
//
// The helper reads gamepads without grabbing them, so a game always gets every button. The shell
// answers only outside games: while a game or any other fullscreen window has the focus and no Pentad
// surface is open, every button is left to it. Nothing answers behind a lock screen either.
//
// Home (the guide button, or View and Menu held together) opens the game library, Spotlight with
// the games source; Home again closes whatever the gamepad opened. Steam takes the guide button for
// itself while it runs, so then only View + Menu is Home. Inside a surface:
//
//   d-pad, left stick   move the selection, held down it repeats
//   A                   open or run the selection
//   B                   back, and closes the surface at its first page
//   Menu                the selection's actions (Spotlight)
//   LB, RB              the previous or next surface: Windows (the Win+Tab board), Games, Island
export const gamepadDefaults = Object.freeze({ gamepadShell: true });
export const BUTTONS = Object.freeze(['a', 'b', 'lb', 'rb', 'view', 'menu', 'guide', 'up', 'down', 'left', 'right']);
export const SURFACES = Object.freeze(['windows', 'games', 'island']);
export const HOME_HOLD_MS = 500;
export const REPEAT_DELAY_MS = 400;
export const REPEAT_MS = 110;
export const GAMES_QUERY = 'game ';
const DIRECTIONS = Object.freeze(['up', 'down', 'left', 'right']);
const MOVES = Object.freeze(['up', 'down', 'previous', 'next']);

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

export function gamepadEnabled(preferences) {
  return isObject(preferences) && typeof preferences.gamepadShell === 'boolean'
    ? preferences.gamepadShell : gamepadDefaults.gamepadShell;
}

// One line of the helper's output, checked, or null.
export function parseGamepadLine(line) {
  let value;
  try { value = JSON.parse(String(line || '')); } catch (error) { return null; }
  if (!isObject(value)) return null;
  if (value.event === 'devices') {
    const names = Array.isArray(value.names) ? value.names.filter(name => typeof name === 'string').map(name => name.slice(0, 80)).slice(0, 16) : [];
    const denied = Number.isSafeInteger(value.denied) && value.denied > 0 ? value.denied : 0;
    return { event: 'devices', count: names.length, names, denied };
  }
  if ((value.event !== 'press' && value.event !== 'release') || !BUTTONS.includes(value.button)) return null;
  return { event: value.event, button: value.button, locked: value.locked === true, steam: value.steam === true };
}

// Which part of the shell the gamepad speaks to now. `state` is what the service sees:
//   spotlight { visible, query }, navigation { mode }, island (its menu is open),
//   playing (game mode has a game on screen), fullscreen (the focused window covers its screen).
export function gamepadContext(state) {
  const value = isObject(state) ? state : {};
  const spotlight = isObject(value.spotlight) ? value.spotlight : {};
  const mode = isObject(value.navigation) ? value.navigation.mode : '';
  if (spotlight.visible === true) return String(spotlight.query || '').startsWith(GAMES_QUERY.trim()) ? 'games' : 'search';
  if (mode === 'overview') return 'windows';
  if (value.island === true) return 'island';
  if (value.playing === true || value.fullscreen === true) return 'game';
  return 'idle';
}

// The surface a context belongs to, or '' outside any.
export function surfaceOf(context) {
  if (context === 'games' || context === 'search') return 'games';
  return context === 'windows' || context === 'island' ? context : '';
}

// The surface LB (-1) or RB (1) leads to from `current`; the row wraps around.
export function nextSurface(current, step) {
  const index = SURFACES.indexOf(current);
  const from = index < 0 ? SURFACES.indexOf('games') : index;
  return SURFACES[(from + (step < 0 ? SURFACES.length - 1 : 1)) % SURFACES.length];
}

// What one button press does in a context: a command for the service, or '' for nothing.
//   home, up, down, previous, next, accept, back, actions, surface-previous, surface-next
export function gamepadCommand(context, button, { steam = false } = {}) {
  if (context === 'game' || !BUTTONS.includes(button)) return '';
  if (button === 'guide') return steam ? '' : 'home';
  if (context === 'idle') return '';
  if (button === 'lb') return 'surface-previous';
  if (button === 'rb') return 'surface-next';
  if (button === 'a') return 'accept';
  if (button === 'b') return 'back';
  if (context === 'games' || context === 'search') {
    if (button === 'menu') return 'actions';
    return button === 'up' || button === 'down' ? button : '';
  }
  if (context === 'island') return button === 'left' ? 'previous' : button === 'right' ? 'next' : '';
  if (context === 'windows' && DIRECTIONS.includes(button)) return button === 'up' || button === 'left' ? 'previous' : 'next';
  return '';
}

// Whether a held button repeats its command.
export function repeats(command) { return MOVES.includes(command); }

// Whether the buttons held now make the Home chord.
export function homeChord(held) {
  const list = Array.isArray(held) ? held : [];
  return list.includes('view') && list.includes('menu');
}

// The held buttons after one press or release, in press order.
export function heldAfter(held, event) {
  const list = Array.isArray(held) ? held.filter(button => BUTTONS.includes(button)) : [];
  if (!isObject(event) || !BUTTONS.includes(event.button)) return list;
  const without = list.filter(button => button !== event.button);
  return event.event === 'press' ? without.concat([event.button]) : without;
}

// The line under the switch in Settings → Games: which pads the shell reads. `text` is English
// source text with `{names}` or `{count}` filled through the translator by the view.
export function gamepadStatus({ connected = [], denied = 0 } = {}) {
  const names = Array.isArray(connected) ? connected.filter(name => typeof name === 'string' && name) : [];
  if (denied > 0) return { text: 'A gamepad is connected but cannot be read. Log out and back in, or check its permissions.', args: {}, error: true };
  if (!names.length) return { text: 'No gamepad connected', args: {}, error: false };
  return { text: '{names}', args: { names: names.join(', ') }, error: false };
}
