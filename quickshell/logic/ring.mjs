// The Ring: a round menu of actions that opens under the pointer on a key or a mouse button.
// This module holds its config document (`ring`), its geometry and the rule that turns a pointer
// position into a choice. Qt-free; services/Ring.qml runs the choices and features/ring draws it.
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`.
import { canonical } from './hotkeys.mjs';

export const SCHEMA_VERSION = 1;
// Eight compass places, clockwise from the top. A place keeps its direction when its neighbours
// are empty, so the hand can learn where an action lives.
export const SLOTS = 8;
// A group opens as a second ring outside its piece; five pieces fit beside it without crowding.
export const MAX_GROUP = 5;
export const KINDS = Object.freeze(['action', 'app', 'command', 'keys', 'group']);
const ID = /^[a-z0-9][a-z0-9.-]{0,63}$/;
const APP_ID = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$/;
const MAX_LABEL = 40;
const MAX_COMMAND = 400;

// Radii in pixels at scale 1. `dead` is the calm middle where nothing is chosen.
export const GEOMETRY = Object.freeze({
  inner: 40, outer: 112, subInner: 120, subOuter: 176, gap: 4, round: 5, dead: 28,
  iconRadius: 76, subIconRadius: 148, labelGap: 18, lift: 4,
  subStep: 25 * Math.PI / 180,
});

// The icons a group or a command can carry, by name; paths are under assets/icons/.
export const ICONS = Object.freeze({
  apps: 'material/window/grid-view-symbolic.svg',
  capture: 'material/screenshot-region-symbolic.svg',
  text: 'material/tools/title-symbolic.svg',
  translate: 'material/translate-symbolic.svg',
  tools: 'material/tools/extension-symbolic.svg',
  code: 'material/tools/code-symbolic.svg',
  keyboard: 'material/keyboard-symbolic.svg',
  folder: 'material/tools/folder-open-symbolic.svg',
  web: 'material/network/public-symbolic.svg',
  link: 'material/tools/link-symbolic.svg',
  star: 'material/tools/star-symbolic.svg',
  bolt: 'material/window/bolt-symbolic.svg',
  music: 'material/media/music-note-symbolic.svg',
  image: 'material/tools/image-symbolic.svg',
  video: 'material/videocam-symbolic.svg',
  chat: 'material/tools/chat-bubble-symbolic.svg',
  game: 'material/activity/sports-esports-symbolic.svg',
  settings: 'material/controls/settings-symbolic.svg',
  tune: 'material/tools/tune-symbolic.svg',
  power: 'material/power-symbolic.svg',
});
export const ICON_NAMES = Object.freeze(Object.keys(ICONS));

// The icon of each action of the hotkey registry; an action without one uses its group's.
const ACTION_ICONS = Object.freeze({
  search: 'material/media/search-symbolic.svg',
  clipboard: 'material/screenshot/content-copy-symbolic.svg',
  emoji: 'material/tools/star-symbolic.svg',
  overview: 'material/window/grid-view-symbolic.svg',
  cheatsheet: 'material/keyboard-symbolic.svg',
  tools: 'material/tools/extension-symbolic.svg',
  'activity-list': 'material/tools/format-list-bulleted-symbolic.svg',
  stash: 'material/screenshot/inventory-2-symbolic.svg',
  shelf: 'material/screenshot/inventory-2-symbolic.svg',
  'control-center': 'material/tools/tune-symbolic.svg',
  settings: 'material/controls/settings-symbolic.svg',
  'bar-focus': 'material/window/keyboard-symbolic.svg',
  pip: 'material/window/pip-symbolic.svg',
  'layout-edit': 'material/controls/edit-symbolic.svg',
  'window-next': 'material/window/arrow-forward-symbolic.svg',
  'window-previous': 'material/media/arrow-back-symbolic.svg',
  'application-next': 'material/window/arrow-forward-symbolic.svg',
  'application-previous': 'material/media/arrow-back-symbolic.svg',
  'screenshot-capture': 'material/screenshot-region-symbolic.svg',
  'screenshot-edit': 'material/screenshot/crop-symbolic.svg',
  'screenshot-copy': 'material/screenshot-region-symbolic.svg',
  'screenshot-window': 'material/window/picture-in-picture-symbolic.svg',
  'screenshot-monitor': 'material/devices/desktop-windows-symbolic.svg',
  'capture-record': 'material/videocam-symbolic.svg',
  'capture-record-screen': 'material/activity/screen-share-symbolic.svg',
  'capture-text': 'material/ocr-symbolic.svg',
  'capture-translate': 'material/translate-symbolic.svg',
  'capture-search': 'material/image-search-symbolic.svg',
  'capture-qr': 'material/tools/qr-code-2-symbolic.svg',
  'capture-color': 'material/colorize-symbolic.svg',
  'capture-replay': 'material/activity/replay-symbolic.svg',
  'capture-game-record': 'material/activity/radio-button-checked-symbolic.svg',
  'capture-game-screenshot': 'material/media/photo-camera-symbolic.svg',
  'game-overlay': 'material/activity/sports-esports-symbolic.svg',
  'capture-pin-close': 'material/window/push-pin-symbolic.svg',
  'text-translate': 'material/translate-symbolic.svg',
  'text-clean': 'material/tools/short-text-symbolic.svg',
  'text-upper': 'material/tools/uppercase-symbolic.svg',
  'text-lower': 'material/tools/lowercase-symbolic.svg',
  'text-title': 'material/tools/title-symbolic.svg',
  'text-decode': 'material/tools/code-symbolic.svg',
  'text-json': 'material/tools/data-object-symbolic.svg',
  'text-color': 'material/tools/palette-symbolic.svg',
  'text-timestamp': 'material/tools/schedule-symbolic.svg',
  lock: 'material/lock-symbolic.svg',
  dnd: 'material/notifications-off-symbolic.svg',
  focus: 'material/focus-symbolic.svg',
  'night-light': 'material/controls/bedtime-symbolic.svg',
});
const GROUP_ICONS = Object.freeze({
  shell: 'material/window/grid-view-symbolic.svg', capture: 'material/screenshot-region-symbolic.svg',
  text: 'material/tools/title-symbolic.svg', system: 'material/controls/settings-symbolic.svg',
  tools: 'material/tools/extension-symbolic.svg',
});
const FALLBACK_ICON = 'material/tools/star-symbolic.svg';
// Actions that make no sense on the ring: the ring's own keys, and the switcher that needs Alt held.
const NOT_ON_RING = Object.freeze(['ring', 'ring-button', 'window-next', 'window-previous', 'application-next', 'application-previous']);

function freezeItem(item) {
  if (item && item.kind === 'group') return Object.freeze(Object.assign({}, item, { items: Object.freeze(item.items.map(freezeItem)) }));
  return item ? Object.freeze(Object.assign({}, item)) : null;
}

// What a new ring holds: only actions of the shell itself, so it works on any machine.
export const DEFAULT_SLOTS = Object.freeze([
  { kind: 'action', id: 'overview' },
  { kind: 'group', label: 'Capture', icon: 'capture', items: [
    { kind: 'action', id: 'screenshot-edit' }, { kind: 'action', id: 'screenshot-window' },
    { kind: 'action', id: 'capture-text' }, { kind: 'action', id: 'capture-record' },
    { kind: 'action', id: 'capture-color' }] },
  { kind: 'action', id: 'clipboard' },
  { kind: 'group', label: 'Selected text', icon: 'translate', items: [
    { kind: 'action', id: 'text-translate' }, { kind: 'action', id: 'text-clean' },
    { kind: 'action', id: 'text-upper' }, { kind: 'action', id: 'text-json' }] },
  { kind: 'action', id: 'shelf' },
  { kind: 'group', label: 'Pentad', icon: 'tools', items: [
    { kind: 'action', id: 'tools' }, { kind: 'action', id: 'control-center' }, { kind: 'action', id: 'settings' }] },
  { kind: 'action', id: 'search' },
  { kind: 'action', id: 'dnd' },
].map(freezeItem));

export const defaults = Object.freeze({ schemaVersion: SCHEMA_VERSION, slots: DEFAULT_SLOTS });

function text(value, limit, what) {
  if (value === undefined || value === null) return '';
  if (typeof value !== 'string') throw new Error('Invalid ring ' + what);
  const clean = value.replace(/[\u0000-\u001f\u007f]+/g, ' ').trim();
  if (clean.length > limit) throw new Error('Ring ' + what + ' is too long');
  return clean;
}

function parseItem(input, nested) {
  if (input === null || input === undefined) return null;
  if (typeof input !== 'object' || Array.isArray(input)) throw new Error('Invalid ring piece');
  const kind = input.kind;
  if (kind === 'action') {
    if (typeof input.id !== 'string' || !ID.test(input.id)) throw new Error('Invalid ring action');
    return { kind: kind, id: input.id };
  }
  if (kind === 'app') {
    if (typeof input.id !== 'string' || !APP_ID.test(input.id)) throw new Error('Invalid ring app');
    return { kind: kind, id: input.id };
  }
  if (kind === 'command') {
    const command = text(input.command, MAX_COMMAND, 'command');
    const out = { kind: kind, command: command, label: text(input.label, MAX_LABEL, 'label') };
    const icon = text(input.icon, 32, 'icon');
    if (icon && Object.prototype.hasOwnProperty.call(ICONS, icon)) out.icon = icon;
    return out;
  }
  if (kind === 'keys') {
    const combo = input.combo === '' || input.combo === undefined ? '' : canonical(input.combo);
    if (input.combo && !combo) throw new Error('Invalid ring keys');
    return { kind: kind, combo: combo, label: text(input.label, MAX_LABEL, 'label') };
  }
  if (kind === 'group') {
    if (nested) throw new Error('A ring group cannot hold a group');
    const items = input.items === undefined ? [] : input.items;
    if (!Array.isArray(items) || items.length > MAX_GROUP) throw new Error('Invalid ring group');
    const out = { kind: kind, label: text(input.label, MAX_LABEL, 'label'),
      items: items.map(function(item) { return parseItem(item, true); }).filter(function(item) { return item !== null; }) };
    const icon = text(input.icon, 32, 'icon');
    out.icon = icon && Object.prototype.hasOwnProperty.call(ICONS, icon) ? icon : 'apps';
    return out;
  }
  throw new Error('Unknown ring piece');
}

// { schemaVersion: 1, slots: [piece | null x 8] }. A document without `slots` is a new ring.
export function parseRing(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Ring must be an object');
  if (input.schemaVersion !== undefined && input.schemaVersion !== SCHEMA_VERSION) throw new Error('Unsupported ring version');
  if (input.slots === undefined) return { schemaVersion: SCHEMA_VERSION, slots: DEFAULT_SLOTS.slice() };
  if (!Array.isArray(input.slots) || input.slots.length > SLOTS) throw new Error('Invalid ring');
  const slots = input.slots.map(function(item) { return parseItem(item, false); });
  while (slots.length < SLOTS) slots.push(null);
  return { schemaVersion: SCHEMA_VERSION, slots: slots };
}

export function slotsOf(doc) {
  const slots = doc && Array.isArray(doc.slots) ? doc.slots.slice(0, SLOTS) : DEFAULT_SLOTS.slice();
  while (slots.length < SLOTS) slots.push(null);
  return slots;
}

// A new document with one place set (`item` null empties it).
export function withSlot(doc, index, item) {
  const slots = slotsOf(doc);
  if (index >= 0 && index < SLOTS) slots[index] = item ? parseItem(item, false) : null;
  return { schemaVersion: SCHEMA_VERSION, slots: slots };
}

// A blank piece of a kind, for the editor.
export function blank(kind) {
  if (kind === 'action') return { kind: kind, id: 'search' };
  if (kind === 'app') return { kind: kind, id: '' };
  if (kind === 'command') return { kind: kind, command: '', label: '' };
  if (kind === 'keys') return { kind: kind, combo: '', label: '' };
  if (kind === 'group') return { kind: kind, label: '', icon: 'apps', items: [] };
  return null;
}

// The registry actions a piece may run.
export function ringActions(actions) {
  return (Array.isArray(actions) ? actions : []).filter(function(item) { return NOT_ON_RING.indexOf(item.id) < 0; });
}

function findAction(actions, id) {
  for (const item of Array.isArray(actions) ? actions : []) if (item.id === id) return item;
  return null;
}

// How a piece shows: { label, icon, ready }. `label` is English source text for actions (the view
// translates it) and the user's own words otherwise; `translate` says which. `icon` is a path under
// assets/icons/, or '' for an app, whose icon the view takes from its desktop entry. `ready` is
// false for a piece that cannot run yet (an action that is gone, an empty command).
export function describe(item, actions) {
  if (!item) return { label: '', icon: '', ready: false, translate: false };
  if (item.kind === 'group' && item.drop) return describe(item.drop, actions);
  if (item.kind === 'drop') return { label: item.label, icon: item.icon, ready: true, translate: !item.translated };
  if (item.kind === 'action') {
    const found = findAction(actions, item.id);
    if (!found) return { label: item.id, icon: FALLBACK_ICON, ready: false, translate: false };
    return { label: found.label, icon: ACTION_ICONS[found.id] || GROUP_ICONS[found.group] || FALLBACK_ICON, ready: true,
      translate: found.group !== 'tools' };
  }
  if (item.kind === 'app') return { label: item.id.replace(/\.desktop$/, ''), icon: '', ready: item.id !== '', translate: false };
  if (item.kind === 'command')
    return { label: item.label || item.command, icon: ICONS[item.icon] || ICONS.code, ready: item.command !== '', translate: false };
  if (item.kind === 'keys')
    return { label: item.label || item.combo.split('+').join(' + '), icon: ICONS.keyboard, ready: item.combo !== '', translate: false };
  if (item.kind === 'group')
    return { label: item.label || 'Group', icon: ICONS[item.icon] || ICONS.apps, ready: item.items.length > 0, translate: true };
  return { label: '', icon: '', ready: false, translate: false };
}

// ---- geometry ----

export function slotAngle(index) {
  return -Math.PI / 2 + index * 2 * Math.PI / SLOTS;
}

// The direction of piece `index` of a group of `count` at place `slot`: fanned around the group's own.
export function subAngle(slot, index, count) {
  return slotAngle(slot) + (index - (count - 1) / 2) * GEOMETRY.subStep;
}

function point(radius, angle) {
  return (radius * Math.cos(angle)).toFixed(2) + ' ' + (radius * Math.sin(angle)).toFixed(2);
}

// The outline of a ring piece between two directions and two radii, as an SVG path around (0, 0).
// Neighbours keep a straight gap of `gap` pixels between them. The outline is drawn `round` pixels
// inside the piece; a round-joined stroke of twice that width gives the piece its rounded corners.
export function piecePath(from, to, inner, outer, gap, round) {
  const half = gap / 2 + round;
  const ri = inner + round;
  const ro = outer - round;
  const di = Math.asin(Math.min(1, half / ri));
  const d = Math.asin(Math.min(1, half / ro));
  return 'M ' + point(ri, from + di) + ' L ' + point(ro, from + d)
    + ' A ' + ro + ' ' + ro + ' 0 0 1 ' + point(ro, to - d)
    + ' L ' + point(ri, to - di) + ' A ' + ri + ' ' + ri + ' 0 0 0 ' + point(ri, from + di) + ' Z';
}

export function slotPath(index) {
  const half = Math.PI / SLOTS;
  const angle = slotAngle(index);
  return piecePath(angle - half, angle + half, GEOMETRY.inner, GEOMETRY.outer, GEOMETRY.gap, GEOMETRY.round);
}

export function subPath(slot, index, count) {
  const angle = subAngle(slot, index, count);
  const half = GEOMETRY.subStep / 2;
  return piecePath(angle - half, angle + half, GEOMETRY.subInner, GEOMETRY.subOuter, GEOMETRY.gap, GEOMETRY.round);
}

// The lit rim of the chosen piece: an arc just inside its outer edge.
export function rimPath(angle, halfSpan, radius) {
  const from = angle - halfSpan;
  const to = angle + halfSpan;
  return 'M ' + point(radius, from) + ' A ' + radius + ' ' + radius + ' 0 0 1 ' + point(radius, to);
}

function angleBetween(a, b) {
  let diff = (a - b) % (2 * Math.PI);
  if (diff > Math.PI) diff -= 2 * Math.PI;
  if (diff < -Math.PI) diff += 2 * Math.PI;
  return diff;
}

// The piece of a group under direction `angle`, or -1 outside its fan.
function subAt(angle, slot, count) {
  if (count <= 0) return -1;
  const offset = angleBetween(angle, slotAngle(slot)) / GEOMETRY.subStep + (count - 1) / 2;
  const index = Math.round(offset);
  // Half a piece of forgiveness past either end of the fan.
  if (offset < -1 || offset > count) return -1;
  return Math.max(0, Math.min(count - 1, index));
}

// What the pointer at (dx, dy) from the centre chooses: { slot, sub, group }.
//   slot   the place pointed at, or -1 in the calm middle and over an empty place
//   group  the place whose group is open (its second ring shows), or -1
//   sub    the piece of that group pointed at, or -1
// Only the direction picks a place; the distance matters twice: the middle chooses nothing, and
// past the first ring an open group keeps the pointer, so its fan can be wider than its own place.
// `openGroup` is the group that was open before this move.
export function pick(dx, dy, slots, openGroup) {
  const none = { slot: -1, sub: -1, group: -1 };
  const distance = Math.sqrt(dx * dx + dy * dy);
  if (distance < GEOMETRY.dead) return none;
  const angle = Math.atan2(dy, dx);
  const outside = distance >= GEOMETRY.subInner - GEOMETRY.gap;
  if (outside && openGroup >= 0 && slots[openGroup] && slots[openGroup].kind === 'group')
    return { slot: openGroup, sub: subAt(angle, openGroup, slots[openGroup].items.length), group: openGroup };
  const step = 2 * Math.PI / SLOTS;
  const slot = ((Math.round((angle + Math.PI / 2) / step) % SLOTS) + SLOTS) % SLOTS;
  const item = slots[slot];
  if (!item) return none;
  if (item.kind !== 'group') return { slot: slot, sub: -1, group: -1 };
  return { slot: slot, sub: outside ? subAt(angle, slot, item.items.length) : -1, group: slot };
}

// The place direction (dx, dy) points at, filled or not, or -1 in the calm middle: the editor's pick.
export function placeAt(dx, dy) {
  if (Math.sqrt(dx * dx + dy * dy) < GEOMETRY.dead) return -1;
  const step = 2 * Math.PI / SLOTS;
  return ((Math.round((Math.atan2(dy, dx) + Math.PI / 2) / step) % SLOTS) + SLOTS) % SLOTS;
}

// A group with its piece `index` replaced by `item`, added at the end (index = its length) or,
// with a null `item`, removed.
export function withChild(group, index, item) {
  const items = group.items.slice();
  if (item === null) items.splice(index, 1);
  else if (index >= 0 && index < items.length) items[index] = item;
  else if (items.length < MAX_GROUP) items.push(item);
  return Object.assign({}, group, { items: items });
}

// Whether the editor may save `item` yet: a piece still missing what it runs stays a draft.
export function complete(item) {
  if (!item) return true;
  if (item.kind === 'action') return ID.test(item.id);
  if (item.kind === 'app') return APP_ID.test(item.id);
  if (item.kind === 'group') return item.items.every(complete);
  return KINDS.indexOf(item.kind) >= 0;
}

// The piece a choice runs, or null: a group itself runs nothing.
export function chosen(choice, slots) {
  if (!choice || choice.slot < 0) return null;
  const item = slots[choice.slot];
  if (!item) return null;
  if (item.kind !== 'group') return item;
  return choice.sub >= 0 && choice.sub < item.items.length ? item.items[choice.sub] : null;
}

// Where the ring's centre goes so the whole ring, with an open group, stays on a screen of
// `width` x `height`: the pointer's place, pulled in from the edges.
export function centreFor(x, y, width, height) {
  const margin = GEOMETRY.subOuter + 8;
  const fit = function(value, size) {
    return size < margin * 2 ? size / 2 : Math.max(margin, Math.min(size - margin, value));
  };
  return { x: Math.round(fit(x, width)), y: Math.round(fit(y, height)) };
}

// Hyprland cursorpos and QScreen geometry use layout/logical coordinates, including scale and
// output rotation. Validate against the screen, never a layer window awaiting its configure.
export function cursorOnScreen(cursor, screen) {
  if (!cursor || !screen || ![cursor.x, cursor.y, screen.x, screen.y, screen.width, screen.height].every(Number.isFinite)) return null;
  const x = cursor.x - screen.x;
  const y = cursor.y - screen.y;
  return x >= 0 && y >= 0 && x < screen.width && y < screen.height ? { x: x, y: y } : null;
}

// A late layer configure may correct the initial clamp, but must never move a ring in use.
export function placementFor(origin, width, height, interacted) {
  if (!origin || interacted || width <= 0 || height <= 0) return null;
  const centre = centreFor(origin.x, origin.y, width, height);
  return { centre: centre, armed: centre.x === Math.round(origin.x) && centre.y === Math.round(origin.y) };
}

// Where the name of the chosen piece sits: beside it, away from the centre.
// `side` is 'left' | 'right' | 'above' | 'below' of the anchor point.
export function labelPlace(angle, outerRadius) {
  const radius = outerRadius + GEOMETRY.labelGap;
  const cos = Math.cos(angle);
  const sin = Math.sin(angle);
  const side = cos > 0.35 ? 'right' : cos < -0.35 ? 'left' : sin < 0 ? 'above' : 'below';
  return { x: radius * cos, y: radius * sin, side: side };
}

// The Hyprland arguments that press `combo` in the focused window: { mods: 'CTRL SHIFT', key: 'code:55' }.
// Keys are sent by position (X keycode), so they work on any keyboard layout.
const SEND_CODES = { Space: 65, Tab: 23, Escape: 9, Backspace: 22, Return: 36, Enter: 36, Insert: 118, Delete: 119,
  Print: 107, Home: 110, End: 115, Left: 113, Right: 114, Up: 111, Down: 116, PageUp: 112, PageDown: 117,
  '-': 20, '=': 21, '[': 34, ']': 35, ';': 47, '\'': 48, '`': 49, '\\': 51, ',': 59, '.': 60, '/': 61 };
'1234567890'.split('').forEach(function(digit, index) { SEND_CODES[digit] = 10 + index; });
'QWERTYUIOP'.split('').forEach(function(letter, index) { SEND_CODES[letter] = 24 + index; });
'ASDFGHJKL'.split('').forEach(function(letter, index) { SEND_CODES[letter] = 38 + index; });
'ZXCVBNM'.split('').forEach(function(letter, index) { SEND_CODES[letter] = 52 + index; });
[67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 95, 96].forEach(function(code, index) { SEND_CODES['F' + (index + 1)] = code; });

export function sendKeys(combo) {
  const value = canonical(combo);
  if (!value) return null;
  const parts = value.split('+');
  const key = parts.pop();
  if (!Object.prototype.hasOwnProperty.call(SEND_CODES, key)) return null;
  return { mods: parts.map(function(mod) { return mod.toUpperCase(); }).join(' '), key: 'code:' + SEND_CODES[key] };
}
