// The shell driven by a gamepad (services/Gamepad.qml, helper tools/pentad_gamepad.py). Qt-free.
//
// The helper reads gamepads without grabbing them, so a game always gets every button. The shell
// answers only outside games: while a game or any other fullscreen window has the focus and no Pentad
// surface is open, every button is left to it. Nothing answers behind a lock screen either.
//
// Home (a short press of the guide button, or View and Menu held together) opens the game hub
// (logic/game-library.mjs), over a game too through View + Menu; Home again closes it. Holding the
// guide button opens Steam Big Picture. Settings can leave the guide button to Steam
// (gamepadGuide 'steam'), and a game keeps it either way. Inside a surface:
//
//   d-pad, left stick   move the selection, held down it repeats
//   A                   open or run the selection
//   B                   back, and closes the surface at its first page
//   Menu                the selection's actions (Spotlight)
//   LB, RB              the previous or next surface: Windows (the Win+Tab board), Games, Island;
//                       in the hub, its previous or next tab
//   X                   the hub's second action (save a replay, a game's clips)
export const gamepadDefaults = Object.freeze({ gamepadShell: true, gamepadGuide: 'pentad', gamepadRumble: true, gamepadLightbar: 'accent', gamepadLightbarColor: '#0A84FF' });
export const GUIDE_CHOICES = Object.freeze(['pentad', 'steam']);
// The DualSense light bar: the accent color, dark, or left as the system set it.
export const LIGHTBAR_CHOICES = Object.freeze(['accent', 'custom', 'off', 'keep']);
export const FAMILIES = Object.freeze(['xbox', 'playstation', 'nintendo', 'other']);
export const BUTTONS = Object.freeze(['a', 'b', 'x', 'y', 'lb', 'rb', 'view', 'menu', 'guide', 'up', 'down', 'left', 'right']);
export const SURFACES = Object.freeze(['windows', 'games', 'island']);
export const HOME_HOLD_MS = 500;
export const REPEAT_DELAY_MS = 400;
export const REPEAT_MS = 110;
export const GAMES_QUERY = 'game ';
const DIRECTIONS = Object.freeze(['up', 'down', 'left', 'right']);
const MOVES = Object.freeze(['up', 'down', 'left', 'right', 'previous', 'next']);

import { normalizeColor, vividColor } from './settings-color.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

export function gamepadEnabled(preferences) {
  return isObject(preferences) && typeof preferences.gamepadShell === 'boolean'
    ? preferences.gamepadShell : gamepadDefaults.gamepadShell;
}

// Who the guide button belongs to: 'pentad' (short press the hub, long press Big Picture) or 'steam'.
export function guideOwner(preferences) {
  return isObject(preferences) && GUIDE_CHOICES.includes(preferences.gamepadGuide) ? preferences.gamepadGuide : gamepadDefaults.gamepadGuide;
}

// Whether the pads give a short rumble when the hub opens or its tab changes.
export function rumbleEnabled(preferences) {
  return isObject(preferences) && typeof preferences.gamepadRumble === 'boolean' ? preferences.gamepadRumble : gamepadDefaults.gamepadRumble;
}

export function lightbarChoice(preferences) {
  return isObject(preferences) && LIGHTBAR_CHOICES.includes(preferences.gamepadLightbar) ? preferences.gamepadLightbar : gamepadDefaults.gamepadLightbar;
}

// The color the person chose for the light bar ("custom").
export function lightbarCustom(preferences) {
  const value = isObject(preferences) ? normalizeColor(preferences.gamepadLightbarColor) : '';
  return value || gamepadDefaults.gamepadLightbarColor;
}

// The helper's request for the light bar: '#rrggbb' to paint it, or null to leave it alone. The accent
// is lit at full strength (vividColor): the theme's soft colors look dull as light.
export function lightbarColor(choice, accent, custom) {
  if (choice === 'off') return '#000000';
  if (choice === 'custom') return (normalizeColor(custom) || gamepadDefaults.gamepadLightbarColor).toLowerCase();
  if (choice !== 'accent') return null;
  let text = String(accent || '').trim();
  if (/^#[0-9a-f]{8}$/i.test(text)) text = '#' + text.slice(3);
  const vivid = vividColor(text);
  return vivid ? vivid.toLowerCase() : null;
}

// A pad's name without the words every pad has: "DualSense Wireless Controller" reads "DualSense".
export function shortPadName(name) {
  const text = String(name || '').trim();
  const short = text.replace(/\s+(?:wireless\s+)?(?:controller|gamepad)$/i, '').trim();
  return short || text;
}

// A pad's family from its name, for pads only BlueZ or UPower know (no USB vendor at hand).
export function familyOfName(name) {
  const text = String(name || '').toLowerCase();
  if (/dualsense|dualshock|playstation|ps[345]\b|wireless controller$/.test(text)) return 'playstation';
  if (/xbox|microsoft/.test(text)) return 'xbox';
  if (/nintendo|joy-con|pro controller|switch/.test(text)) return 'nintendo';
  return 'other';
}

// The icon (under assets/icons/material/) for a pad of a family.
export function familyIcon(family) {
  return family === 'playstation' ? 'devices/stadia-controller'
    : family === 'nintendo' ? 'devices/videogame-asset' : 'devices/sports-esports';
}

// "Bluetooth · 15%" or "USB · charging" under a pad's name; `text` translates.
export function padDetail(pad, text = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => args && key in args ? String(args[key]) : match)) {
  if (!isObject(pad)) return '';
  const parts = [];
  if (pad.bus === 'bluetooth') parts.push(text('Bluetooth'));
  else if (pad.bus === 'usb') parts.push(text('USB'));
  if (pad.battery !== null && pad.battery !== undefined) parts.push(pad.charging ? text('{percent}%, charging', { percent: pad.battery }) : `${pad.battery}%`);
  return parts.join(' · ');
}

// What a button is called on a pad of a family, for the hints on screen. A Nintendo pad has A and B
// (and X and Y) the other way round from an Xbox pad: its south button reads B.
const GLYPHS = Object.freeze({
  xbox: { a: 'A', b: 'B', x: 'X', y: 'Y', lb: 'LB', rb: 'RB', view: 'View', menu: 'Menu' },
  playstation: { a: '✕', b: '○', x: '□', y: '△', lb: 'L1', rb: 'R1', view: 'Create', menu: 'Options' },
  nintendo: { a: 'B', b: 'A', x: 'X', y: 'Y', lb: 'L', rb: 'R', view: '−', menu: '+' },
});
// The PlayStation face buttons are drawn as shapes (assets/icons/pentad/pad-*.svg), not as text:
// a font draws ✕ ○ □ △ at different sizes and heights.
const SHAPES = Object.freeze({ a: 'pad-cross', b: 'pad-circle', x: 'pad-square', y: 'pad-triangle' });
export function buttonShape(family, button) {
  return family === 'playstation' ? SHAPES[button] || '' : '';
}

export function buttonGlyph(family, button) {
  const glyphs = GLYPHS[family] || GLYPHS.xbox;
  return glyphs[button] || String(button || '').toUpperCase();
}

// Which family's names to show: the pad that was pressed last, else the first connected one.
export function hintFamily(lastFamily, pads) {
  if (FAMILIES.includes(lastFamily)) return lastFamily;
  const first = Array.isArray(pads) ? pads.find(pad => isObject(pad) && FAMILIES.includes(pad.family)) : null;
  return first ? first.family : 'xbox';
}

function parsePad(value) {
  if (!isObject(value) || typeof value.name !== 'string') return null;
  const battery = Number.isInteger(value.battery) && value.battery >= 0 && value.battery <= 100 ? value.battery : null;
  const id = typeof value.id === 'string' && /^event\d+$/.test(value.id) ? value.id : '';
  return { id, name: value.name.slice(0, 80), family: FAMILIES.includes(value.family) ? value.family : 'other',
    bus: value.bus === 'bluetooth' || value.bus === 'usb' ? value.bus : 'other', battery,
    charging: value.charging === true, rumble: value.rumble === true, lightbar: value.lightbar === true };
}

// The helper's request for a short rumble ("tick" or "confirm") on one pad (its evdev node, such as
// "event23"), or on every pad when `pad` is empty.
export function rumbleRequest(kind, pad) {
  const request = { rumble: kind === 'tick' ? 'tick' : 'confirm' };
  if (typeof pad === 'string' && /^event\d+$/.test(pad)) request.pad = pad;
  return JSON.stringify(request);
}

// One line of the helper's output, checked, or null.
export function parseGamepadLine(line) {
  let value;
  try { value = JSON.parse(String(line || '')); } catch (error) { return null; }
  if (!isObject(value)) return null;
  if (value.event === 'devices') {
    const names = Array.isArray(value.names) ? value.names.filter(name => typeof name === 'string').map(name => name.slice(0, 80)).slice(0, 16) : [];
    const denied = Number.isSafeInteger(value.denied) && value.denied > 0 ? value.denied : 0;
    const pads = Array.isArray(value.pads) ? value.pads.map(parsePad).filter(Boolean).slice(0, 16) : [];
    return { event: 'devices', count: names.length, names, denied, pads };
  }
  if ((value.event !== 'press' && value.event !== 'release') || !BUTTONS.includes(value.button)) return null;
  const event = { event: value.event, button: value.button, locked: value.locked === true, steam: value.steam === true };
  if (value.event === 'press' && FAMILIES.includes(value.family)) event.family = value.family;
  if (value.event === 'press' && typeof value.pad === 'string' && /^event\d+$/.test(value.pad)) event.pad = value.pad;
  return event;
}

// Which part of the shell the gamepad speaks to now. `state` is what the service sees:
//   hub (the game hub is open), spotlight { visible, query }, navigation { mode }, island (its menu is open),
//   playing (game mode has a game on screen), fullscreen (the focused window covers its screen).
export function gamepadContext(state) {
  const value = isObject(state) ? state : {};
  const spotlight = isObject(value.spotlight) ? value.spotlight : {};
  const mode = isObject(value.navigation) ? value.navigation.mode : '';
  if (value.hub === true) return 'hub';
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
//   home, up, down, left, right, previous, next, accept, back, secondary, actions, settings,
//   surface-previous, surface-next, tab-previous, tab-next
// `guide` is guideOwner(); the guide button is Pentad's only while it is 'pentad'.
export function gamepadCommand(context, button, { guide = 'pentad' } = {}) {
  if (context === 'game' || !BUTTONS.includes(button)) return '';
  if (button === 'guide') return guide === 'pentad' ? 'home' : '';
  if (context === 'idle') return '';
  if (context === 'hub') {
    if (button === 'lb') return 'tab-previous';
    if (button === 'rb') return 'tab-next';
    if (button === 'a') return 'accept';
    if (button === 'b') return 'back';
    if (button === 'x') return 'secondary';
    // Menu opens the settings sheet of the tab in view (logic/hub-settings.mjs).
    if (button === 'menu') return 'settings';
    return DIRECTIONS.includes(button) ? button : '';
  }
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
