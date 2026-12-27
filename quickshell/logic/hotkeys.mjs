// The hotkey registry: every shell feature that can have a global key, its default, the keys the
// user chose (the `hotkeys` config document) and the Hyprland commands that make Hyprland's binds
// match. Qt-free; services/Hotkeys.qml runs the commands and shell/FeatureShortcuts.qml gives each
// action its GlobalShortcut (`pentad:<id>`).
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`, no
// Object.fromEntries.
import { isShortcut } from './settings-shortcut.mjs';

export const SCHEMA_VERSION = 1;
export const MAX_ENTRIES = 400;
const ID = /^[a-z0-9][a-z0-9.-]{0,63}$/;

// Groups in the order Settings lists them.
export const GROUPS = Object.freeze([
  Object.freeze({ id: 'shell', label: 'Shell' }),
  Object.freeze({ id: 'capture', label: 'Capture' }),
  Object.freeze({ id: 'text', label: 'Selected text',
    help: 'Works on the text you selected, or on the clipboard when nothing is selected. The result is copied.' }),
  Object.freeze({ id: 'system', label: 'System' }),
  Object.freeze({ id: 'tools', label: 'Tools', help: 'Opens the tool in the Tools panel.' }),
]);

function action(id, group, label, keys, extra) {
  return Object.freeze(Object.assign({ id: id, group: group, label: label, defaultKeys: keys || '' }, extra || {}));
}

// `fixed`: shown with its key but not editable here (the window switcher closes on Alt release, so
// its keys only make sense with Alt). `fallback`: an older setting whose value stands in for the
// default until the user picks a key on the Shortcuts page. `instant`: a text action on the selection.
export const ACTIONS = Object.freeze([
  action('search', 'shell', 'Search apps and files', 'Super+Space'),
  action('clipboard', 'shell', 'Clipboard history', 'Super+V'),
  action('emoji', 'shell', 'Emoji', 'Super+.'),
  action('overview', 'shell', 'Workspace overview', 'Super+Tab'),
  action('cheatsheet', 'shell', 'Shortcut cheatsheet', 'Super+/'),
  action('tools', 'shell', 'Tools panel', 'Super+T'),
  action('activity-list', 'shell', 'Tool activity', ''),
  action('stash', 'shell', 'Stash', 'Super+B'),
  // The Stash as a small card beside the pointer (shell/ShelfWindow.qml): it takes a drop and hands
  // everything collected back as one stack.
  action('shelf', 'shell', 'Shelf at the pointer', 'Super+Shift+B'),
  // The Ring (logic/ring.mjs): hold, move towards a piece, release. `pointer` actions are bound to a
  // mouse button, chosen on the Ring page instead of recorded on the Shortcuts page.
  action('ring', 'shell', 'Ring', 'Super+`'),
  action('ring-button', 'shell', 'Ring on a mouse button', '', { pointer: true }),
  action('control-center', 'shell', 'Control center', 'Super+A'),
  action('settings', 'shell', 'Settings', 'Super+,'),
  // Arrows move through the bar, Enter opens, Escape leaves; macOS has Ctrl+F2 for its menu bar.
  action('bar-focus', 'shell', 'Focus the bar', 'Super+F2'),
  // A live copy of the focused window on top of the others (services/PictureInPicture.qml).
  action('pip', 'shell', 'Picture in picture', 'Super+Shift+P', { needs: 'pip' }),
  action('layout-edit', 'shell', 'Edit layout', '', { needs: 'layoutEdit' }),
  action('window-next', 'shell', 'Next window', 'Alt+Tab', { fixed: true }),
  action('window-previous', 'shell', 'Previous window', 'Alt+Shift+Tab', { fixed: true }),
  action('application-next', 'shell', 'Next window of the app', 'Alt+`', { fixed: true }),
  action('application-previous', 'shell', 'Previous window of the app', 'Alt+Shift+`', { fixed: true }),

  action('screenshot-capture', 'capture', 'Capture', ''),
  action('screenshot-edit', 'capture', 'Region and editor', 'Super+Shift+S',
    { fallback: { document: 'screenshots', group: 'globalKeys', key: 'edit' } }),
  action('screenshot-copy', 'capture', 'Quick region', 'Super+Ctrl+S',
    { fallback: { document: 'screenshots', group: 'globalKeys', key: 'copy' } }),
  action('screenshot-window', 'capture', 'Active window', 'Alt+Print',
    { fallback: { document: 'screenshots', group: 'globalKeys', key: 'window' } }),
  action('screenshot-monitor', 'capture', 'Current display', 'Print',
    { fallback: { document: 'screenshots', group: 'globalKeys', key: 'monitor' } }),
  action('capture-record', 'capture', 'Record area', '', { command: 'record' }),
  action('capture-record-screen', 'capture', 'Record full screen', '', { command: 'record-screen' }),
  action('capture-text', 'capture', 'Copy text', '', { command: 'ocr' }),
  action('capture-translate', 'capture', 'Translate text', '', { command: 'translate' }),
  action('capture-search', 'capture', 'Search by image', '', { command: 'image-search' }),
  action('capture-qr', 'capture', 'Scan QR code', '', { command: 'qr-scan' }),
  action('capture-color', 'capture', 'Pick color', '', { command: 'color-picker' }),
  // Saves the instant replay buffer (services/InstantReplay.qml); Alt+F10 is where gamers expect it.
  action('capture-replay', 'capture', 'Save replay clip', 'Alt+F10'),
  // A recording of the whole game session, riding on the replay recorder when it runs (Alt+F9, as gamers know it).
  action('capture-game-record', 'capture', 'Record the game', 'Alt+F9'),
  action('capture-game-screenshot', 'capture', 'Game screenshot', 'Alt+F1'),
  // A mark on the replay timeline at this moment, and a spoken note (logic/timeline.mjs).
  action('capture-game-mark', 'capture', 'Mark this moment', 'Alt+F8'),
  action('capture-game-note', 'capture', 'Voice note', 'Alt+F7'),
  // The game hub (shell/GameOverlayHost.qml): what runs now, the library, replays and stats.
  action('game-overlay', 'capture', 'Game hub', 'Alt+Z'),
  // Pinned captures (services/CapturePins.qml) float above windows; this closes the newest one.
  action('capture-pin-close', 'capture', 'Close the last pin', 'Super+Shift+Escape'),

  action('text-translate', 'text', 'Translate', 'Super+Alt+T', { instant: 'translate' }),
  action('text-clean', 'text', 'Clean up', '', { instant: 'clean' }),
  action('text-upper', 'text', 'UPPERCASE', '', { instant: 'upper' }),
  action('text-lower', 'text', 'lowercase', '', { instant: 'lower' }),
  action('text-title', 'text', 'Title Case', '', { instant: 'title' }),
  action('text-decode', 'text', 'Decode', '', { instant: 'decode' }),
  action('text-json', 'text', 'Format JSON', '', { instant: 'json' }),
  action('text-color', 'text', 'Convert colour', '', { instant: 'color' }),
  action('text-timestamp', 'text', 'Convert timestamp', '', { instant: 'timestamp' }),

  action('lock', 'system', 'Lock screen', 'Super+L'),
  action('dnd', 'system', 'Do not disturb', ''),
  action('focus', 'system', 'Focus session', ''),
  action('night-light', 'system', 'Night light', ''),
]);

// One action per tool of the Tools panel: `tools` is the plugin catalog's tool entries
// ({ manifest: { id, name } }). Ids are stable: a built-in `pentad.json` becomes `tool-json`.
export function toolActionId(pluginId) {
  const text = String(pluginId || '').toLowerCase().replace(/^pentad\./, '').replace(/[^a-z0-9.-]+/g, '-').replace(/^-+|-+$/g, '');
  return text ? ('tool-' + text).slice(0, 64) : '';
}

export function toolActions(tools) {
  const out = [];
  const seen = {};
  for (const entry of Array.isArray(tools) ? tools : []) {
    const manifest = entry && entry.manifest;
    if (!manifest || typeof manifest.id !== 'string' || typeof manifest.name !== 'string') continue;
    const id = toolActionId(manifest.id);
    if (!id || seen[id]) continue;
    seen[id] = true;
    out.push(action(id, 'tools', manifest.name, '', { tool: manifest.id }));
  }
  return out.sort(function(a, b) { return a.label.localeCompare(b.label); });
}

// `available` names the optional features this shell has ({ layoutEdit: true }); an action that
// needs one it lacks is left out.
export function allActions(tools, available) {
  const have = available || {};
  return ACTIONS.filter(function(item) { return !item.needs || have[item.needs] === true; }).concat(toolActions(tools));
}

export function findAction(actions, id) {
  for (const item of actions) if (item.id === id) return item;
  return null;
}

// ---- keys ----

const ORDER = ['Super', 'Ctrl', 'Alt', 'Shift'];
// Characters typed with Shift on a US layout, back to the key that carries them, so Super+Shift+?
// is stored as Super+Shift+/ and matches Hyprland's keysym.
const SHIFTED = { '!': '1', '@': '2', '#': '3', '$': '4', '%': '5', '^': '6', '&': '7', '*': '8', '(': '9', ')': '0',
  '_': '-', '+': '=', '?': '/', '>': '.', '<': ',', ':': ';', '"': '\'', '~': '`', '{': '[', '}': ']', '|': '\\' };
// Our key names to Hyprland keysyms; letters, digits and F-keys pass through.
const TO_KEYSYM = { '.': 'period', ',': 'comma', '/': 'slash', '\\': 'backslash', ';': 'semicolon', '\'': 'apostrophe',
  '`': 'grave', '[': 'bracketleft', ']': 'bracketright', '-': 'minus', '=': 'equal',
  Space: 'Space', Escape: 'Escape', Tab: 'Tab', Backspace: 'BackSpace', Return: 'Return', Enter: 'Return',
  Insert: 'Insert', Delete: 'Delete', Print: 'Print', Home: 'Home', End: 'End',
  Left: 'Left', Right: 'Right', Up: 'Up', Down: 'Down', PageUp: 'Page_Up', PageDown: 'Page_Down' };
// Hyprland keysyms (lower case) back to our names.
const FROM_KEYSYM = { period: '.', comma: ',', slash: '/', backslash: '\\', semicolon: ';', apostrophe: '\'',
  grave: '`', bracketleft: '[', bracketright: ']', minus: '-', equal: '=', space: 'Space', escape: 'Escape',
  tab: 'Tab', backspace: 'Backspace', return: 'Return', enter: 'Return', kp_enter: 'Return', insert: 'Insert',
  delete: 'Delete', print: 'Print', home: 'Home', end: 'End', left: 'Left', right: 'Right', up: 'Up', down: 'Down',
  page_up: 'PageUp', prior: 'PageUp', page_down: 'PageDown', next: 'PageDown' };
// `code:NN` binds (X keycode = evdev + 8) on the main block, as the US key they sit on.
const KEY_CODES = { 20: '-', 21: '=', 23: 'Tab', 34: '[', 35: ']', 47: ';', 48: '\'', 49: '`', 51: '\\', 59: ',', 60: '.', 61: '/', 65: 'Space' };
'1234567890'.split('').forEach(function(digit, index) { KEY_CODES[10 + index] = digit; });
'QWERTYUIOP'.split('').forEach(function(letter, index) { KEY_CODES[24 + index] = letter; });
'ASDFGHJKL'.split('').forEach(function(letter, index) { KEY_CODES[38 + index] = letter; });
'ZXCVBNM'.split('').forEach(function(letter, index) { KEY_CODES[52 + index] = letter; });
// Keys a Pentad hotkey may never take: bare modifiers, which the shell watches on its own.
const MODIFIER_KEYS = ['super_l', 'super_r', 'alt_l', 'alt_r', 'control_l', 'control_r', 'shift_l', 'shift_r', 'caps_lock'];
const MOD_BITS = { Super: 64, Ctrl: 4, Alt: 8, Shift: 1 };
// Mouse buttons a `pointer` action can take, as key names: Mouse3 is the middle button, Mouse4 and
// Mouse5 the side buttons, up to Mouse8. Hyprland knows them by their evdev code (`mouse:274`...).
const MOUSE_KEY = /^Mouse([3-8])$/;
const MOUSE_BASE = 271;
export const MOUSE_BUTTONS = Object.freeze(['Mouse3', 'Mouse4', 'Mouse5', 'Mouse6', 'Mouse7', 'Mouse8']);
const MOD_ALIASES = { super: 'Super', meta: 'Super', ctrl: 'Ctrl', control: 'Ctrl', alt: 'Alt', shift: 'Shift' };

// A combination in its one stored spelling ("Super+Shift+/"), or '' when it is not one.
export function canonical(combo) {
  if (typeof combo !== 'string' || combo.length > 80) return '';
  const parts = combo.split('+').map(function(part) { return part.trim(); });
  // "Super++" is Super and the plus key.
  if (parts.length >= 2 && parts[parts.length - 1] === '' && parts[parts.length - 2] === '') parts.splice(parts.length - 2, 2, '+');
  if (!parts.length || parts.some(function(part) { return part === ''; })) return '';
  let key = parts.pop();
  if (Object.prototype.hasOwnProperty.call(SHIFTED, key)) key = SHIFTED[key];
  if (key.length === 1) key = key.toUpperCase();
  else if (/^mouse\d$/i.test(key)) key = 'Mouse' + key.slice(5);
  const given = parts.map(function(part) { return MOD_ALIASES[part.toLowerCase()] || ''; });
  const mods = ORDER.filter(function(name) { return given.indexOf(name) >= 0; });
  if (mods.length !== parts.length) return '';
  // A mouse button needs no modifier.
  if (MOUSE_KEY.test(key)) return mods.concat([key]).join('+');
  const text = mods.concat([key]).join('+');
  return isShortcut(text) ? text : '';
}

// The Hyprland side of a combination: { mods: ['SUPER', 'SHIFT'], key: 'slash' }, or null.
export function hyprKeys(combo) {
  const text = canonical(combo);
  if (!text) return null;
  const parts = text.split('+');
  const key = parts.pop();
  const button = MOUSE_KEY.exec(key);
  const sym = button ? 'mouse:' + (MOUSE_BASE + Number(button[1]))
    : Object.prototype.hasOwnProperty.call(TO_KEYSYM, key) ? TO_KEYSYM[key] : key;
  return { mods: parts.map(function(mod) { return mod.toUpperCase(); }), key: sym };
}

// A bind from `hyprctl binds -j` as our combination, or '' when it is not a plain key bind
// (a submap, a mouse drag, a main mouse button, a bare modifier, a mask with Caps or Mod keys).
export function bindCombo(entry) {
  if (!entry || typeof entry !== 'object') return '';
  if (typeof entry.submap === 'string' && entry.submap !== '') return '';
  if (entry.mouse === true) return '';
  const mask = Number.isInteger(entry.modmask) ? entry.modmask : 0;
  if (mask & ~(64 | 4 | 8 | 1)) return '';
  const raw = typeof entry.key === 'string' ? entry.key.trim() : '';
  let key = '';
  const code = /^code:(\d{1,4})$/i.exec(raw);
  if (code) key = KEY_CODES[Number(code[1])] || '';
  else if (!raw && Number.isInteger(entry.keycode) && entry.keycode > 0) key = KEY_CODES[entry.keycode] || '';
  else if (raw) {
    const lower = raw.toLowerCase();
    const button = /^mouse:(\d{3})$/.exec(lower);
    if (button && Number(button[1]) - MOUSE_BASE >= 3 && Number(button[1]) - MOUSE_BASE <= 8) key = 'Mouse' + (Number(button[1]) - MOUSE_BASE);
    else if (MODIFIER_KEYS.indexOf(lower) >= 0 || lower.indexOf('mouse') === 0) return '';
    else if (Object.prototype.hasOwnProperty.call(FROM_KEYSYM, lower)) key = FROM_KEYSYM[lower];
    else if (/^[a-z0-9]$/i.test(raw)) key = raw.toUpperCase();
    else if (/^f\d{1,2}$/i.test(raw)) key = raw.toUpperCase();
    else key = raw;
  }
  if (!key) return '';
  const mods = ORDER.filter(function(name) { return (mask & MOD_BITS[name]) !== 0; });
  return mods.concat([key]).join('+');
}

// ---- the document ----

export const defaults = Object.freeze({ schemaVersion: SCHEMA_VERSION, keys: Object.freeze({}) });

// { schemaVersion: 1, keys: { <id>: '<combo>' | '' } }. An entry is the user's choice ('' = off);
// an action without one uses its default. Unknown ids are kept: a tool may not be installed yet.
export function parseHotkeys(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Hotkeys must be an object');
  if (input.schemaVersion !== undefined && input.schemaVersion !== SCHEMA_VERSION) throw new Error('Unsupported hotkeys version');
  const keys = input.keys === undefined ? {} : input.keys;
  if (!keys || typeof keys !== 'object' || Array.isArray(keys)) throw new Error('Invalid hotkeys');
  const ids = Object.keys(keys);
  if (ids.length > MAX_ENTRIES) throw new Error('Too many hotkeys');
  const out = {};
  for (const id of ids) {
    if (!ID.test(id)) throw new Error('Invalid hotkey action: ' + id);
    const value = keys[id];
    if (value === '') { out[id] = ''; continue; }
    const combo = canonical(value);
    if (!combo) throw new Error('Invalid hotkey: ' + String(value).slice(0, 40));
    out[id] = combo;
  }
  const protectedKeys = input.protectedKeys === undefined ? [] : input.protectedKeys;
  if (!Array.isArray(protectedKeys) || protectedKeys.length > MAX_ENTRIES || protectedKeys.some(id =>
      typeof id !== 'string' || !ID.test(id)))
    throw new Error('Invalid protected hotkeys');
  const parsed = { schemaVersion: SCHEMA_VERSION, keys: out };
  if (protectedKeys.length) parsed.protectedKeys = protectedKeys.filter((id, index) => protectedKeys.indexOf(id) === index);
  const recovery=input.takeoverRecovery;
  if(recovery!==undefined) {
    if(!recovery || typeof recovery!=='object' || Array.isArray(recovery) || Object.keys(recovery).length>MAX_ENTRIES)
      throw new Error('Invalid shortcut recovery');
    const kept={};
    for(const id of Object.keys(recovery)) {
      if(!ID.test(id) || typeof recovery[id]!=='string' || recovery[id].length>32768) throw new Error('Invalid shortcut recovery');
      const saved=JSON.parse(recovery[id]);
      if(!saved || typeof saved!=='object' || Array.isArray(saved) || saved.id!==id) throw new Error('Invalid shortcut recovery');
      kept[id]=recovery[id];
    }
    if(Object.keys(kept).length) parsed.takeoverRecovery=kept;
  }
  return parsed;
}

function fallbackKey(item, documents) {
  const source = item.fallback;
  if (!source || !documents) return null;
  const doc = documents[source.document];
  const group = doc && doc[source.group];
  if (!group || typeof group !== 'object' || typeof group[source.key] !== 'string') return null;
  return group[source.key] === '' ? '' : canonical(group[source.key]);
}

// The key each action has now: { id: { combo, explicit } }. `explicit` is a key the user chose;
// a default (or an older setting standing in for one) is not, so it yields to keys already taken.
export function effectiveKeys(actions, doc, documents) {
  const chosen = doc && doc.keys ? doc.keys : {};
  const out = {};
  for (const item of actions) {
    if (!item.fixed && Object.prototype.hasOwnProperty.call(chosen, item.id)) {
      out[item.id] = { combo: chosen[item.id], explicit: true };
      if (Array.isArray(doc.protectedKeys) && doc.protectedKeys.indexOf(item.id) >= 0) out[item.id].protected = true;
      continue;
    }
    const fallback = fallbackKey(item, documents);
    out[item.id] = { combo: fallback !== null ? fallback : item.defaultKeys, explicit: false };
    if (!item.fixed && Array.isArray(doc && doc.protectedKeys) && doc.protectedKeys.indexOf(item.id) >= 0) out[item.id].protected = true;
  }
  return out;
}

// A new document with one action set: `combo` null drops the entry (back to the default).
export function withKey(doc, id, combo) {
  const keys = Object.assign({}, doc && doc.keys ? doc.keys : {});
  if (combo === null || combo === undefined) delete keys[id];
  else keys[id] = combo === '' ? '' : canonical(combo);
  const updated = { schemaVersion: SCHEMA_VERSION, keys: keys };
  const protectedKeys = Array.isArray(doc && doc.protectedKeys) ? doc.protectedKeys.filter(key => key !== id) : [];
  if (protectedKeys.length) updated.protectedKeys = protectedKeys;
  if (doc && doc.takeoverRecovery) updated.takeoverRecovery=Object.assign({},doc.takeoverRecovery);
  return updated;
}

// A conflict repair is consent to a free key, not consent to steal it later.
export function withSafeKey(doc, id, combo) {
  const updated = withKey(doc, id, combo);
  updated.protectedKeys = (updated.protectedKeys || []).concat([id]);
  return updated;
}

export function withRecovery(doc,id,recovery) {
  const out=Object.assign({},doc), entries=Object.assign({},doc.takeoverRecovery||{});
  if(recovery)entries[id]=JSON.stringify(recovery);else delete entries[id];
  if(Object.keys(entries).length)out.takeoverRecovery=entries;else delete out.takeoverRecovery;
  return out;
}

// ---- Hyprland's binds ----

const OWN_DISPATCHERS = ['global', 'HL.Dispatcher(global)'];

// The description Pentad writes on its binds; a Lua config reports a bind's argument as a function
// reference, so the description is what tells our binds apart there.
export function describe(item) {
  return 'Pentad: ' + String(item.label).replace(/[^\x20-\x7e]+/g, ' ').replace(/[,"\\]/g, ' ').trim();
}

// The action a bind fires, or '' when it is not one of ours.
export function ownerOf(entry, actions) {
  if (!entry || OWN_DISPATCHERS.indexOf(String(entry.dispatcher)) < 0) return '';
  const arg = typeof entry.arg === 'string' ? entry.arg : '';
  const description = typeof entry.description === 'string' ? entry.description : '';
  for (const item of actions) {
    if (arg === 'pentad:' + item.id) return item.id;
  }
  if (!description) return '';
  for (const item of actions) {
    if (description === describe(item)) return item.id;
  }
  return '';
}

// Binds by combination: { combo: [{ owner, label }] }. `owner` is an action id for ours, '' else.
export function occupancy(binds, actions) {
  const out = {};
  for (const entry of Array.isArray(binds) ? binds : []) {
    const combo = bindCombo(entry);
    if (!combo) continue;
    let owner = ownerOf(entry, actions);
    // Pentad's own key file without descriptions (older copies): a global bind with no
    // description on an action's default key is that action's.
    if (!owner && OWN_DISPATCHERS.indexOf(String(entry.dispatcher)) >= 0 && !entry.description) {
      for (const item of actions) if (item.defaultKeys === combo) { owner = item.id; break; }
    }
    const description = typeof entry.description === 'string' ? entry.description.trim() : '';
    const dispatcher = typeof entry.dispatcher === 'string' ? entry.dispatcher : '';
    const arg = typeof entry.arg === 'string' && !/^\d+$/.test(entry.arg) ? entry.arg : '';
    const label = (description || (dispatcher.replace(/^HL\.Dispatcher\((.*)\)$/, '$1') + (arg ? ' ' + arg : ''))).slice(0, 80);
    if (!out[combo]) out[combo] = [];
    out[combo].push({ owner: owner, label: label, key: typeof entry.key === 'string' ? entry.key.trim() : '' });
  }
  return out;
}

// What else uses `combo` if `id` takes it: { kind: 'pentad', id } for another Pentad action,
// { kind: 'hyprland', label } for a bind of the user's own config, or null when it is free.
export function conflictFor(id, combo, actions, effective, binds) {
  const text = canonical(combo);
  if (!text) return null;
  for (const item of actions) {
    if (item.id === id) continue;
    const current = effective[item.id];
    if (current && current.combo === text) return { kind: 'pentad', id: item.id, label: item.label };
  }
  const taken = occupancy(binds, actions)[text] || [];
  for (const bind of taken) {
    if (!bind.owner) return { kind: 'hyprland', label: bind.label };
  }
  return null;
}

// Even a stale live Pentad bind or a fixed action counts as occupied for safe repair.
export function safeConflictFor(id, combo, actions, effective, binds) {
  if (combo === '' && findAction(actions, id)) return null;
  const text = canonical(combo);
  if (!text || !findAction(actions, id)) return { kind: 'invalid' };
  const clash = conflictFor(id, text, actions, effective, binds);
  if (clash) return clash;
  const other = (occupancy(binds, actions)[text] || []).find(bind => bind.owner !== id);
  if (!other) return null;
  const action = other.owner ? findAction(actions, other.owner) : null;
  return action ? { kind: 'pentad', id: action.id, label: action.label } : { kind: 'hyprland', label: other.label };
}

function bindLine(item, keys, usingLua) {
  if (usingLua)
    return 'hl.bind(' + JSON.stringify(keys.mods.concat([keys.key]).join(' + ')) + ', hl.dsp.global("pentad:' + item.id
      + '"), { description = ' + JSON.stringify(describe(item)) + ' })';
  return 'keyword bindd ' + keys.mods.join(' ') + ',' + keys.key + ',' + describe(item) + ',global,pentad:' + item.id;
}

function permutations(items) {
  if (!items.length) return [[]];
  const out = [];
  items.forEach(function(item, index) {
    permutations(items.filter(function(_, other) { return other !== index; })).forEach(function(rest) {
      out.push([item].concat(rest));
    });
  });
  return out;
}

// Hyprland's Lua `unbind` matches the bind's text literally, so `CTRL + SUPER + S` survives
// `hl.unbind("SUPER + CTRL + S")`. Every order of the modifiers, spaced and compact, with every
// spelling of the key that Hyprland reported, is unbound. A legacy `unbind` matches by mask.
function unbindLines(keys, rawKeys, usingLua) {
  if (!usingLua) return ['keyword unbind ' + keys.mods.join(' ') + ',' + keys.key];
  const names = [keys.key];
  for (const raw of rawKeys || []) if (raw && /^[\x21-\x7e]{1,32}$/.test(raw) && names.indexOf(raw) < 0) names.push(raw);
  const lines = [];
  for (const name of names) {
    for (const order of permutations(keys.mods)) {
      for (const separator of [' + ', '+']) {
        const line = 'hl.unbind(' + JSON.stringify(order.concat([name]).join(separator)) + ')';
        if (lines.indexOf(line) < 0) lines.push(line);
      }
    }
  }
  return lines;
}

// What to change so Hyprland's binds match the chosen keys. Returns { lines, status } where
// `lines` are Lua statements (for `hyprctl eval`) or `keyword` commands (for `hyprctl --batch`),
// and `status[id]` is { state, combo, label? }:
//   'bound'    the key fires the action
//   'off'      no key
//   'taken'    the default key belongs to another bind, so the action has none (choose another)
//   'duplicate' another Pentad action already has this key
//   'fixed'    shown for reference; Pentad does not manage it
// A key the user chose takes over whatever else had it; a default only takes a free key.
export function plan(actions, effective, binds, usingLua, suspended) {
  const lines = [];
  const status = {};
  const used = occupancy(binds, actions);
  const ownedCombos = {};
  for (const combo of Object.keys(used)) {
    for (const bind of used[combo]) {
      if (!bind.owner) continue;
      if (!ownedCombos[bind.owner]) ownedCombos[bind.owner] = [];
      if (ownedCombos[bind.owner].indexOf(combo) < 0) ownedCombos[bind.owner].push(combo);
    }
  }
  // Explicit choices claim their keys first, then defaults in registry order.
  const paused = Array.isArray(suspended) ? suspended : [];
  const managed = actions.filter(function(item) { return !item.fixed && paused.indexOf(item.id)<0; });
  // An interrupted confirmed takeover has an uncertain runtime state. Reserve
  // the affected logical/owned keys until its recovery is explicitly resolved.
  const reserved = {};
  for(const id of paused) {
    const entry=effective[id];
    if(entry && entry.combo) reserved[entry.combo]=id;
    for(const combo of ownedCombos[id]||[])reserved[combo]=id;
    status[id]={state:'pending',combo:entry?entry.combo:''};
  }
  const order = managed.filter(function(item) { return effective[item.id] && effective[item.id].explicit; })
    .concat(managed.filter(function(item) { return !(effective[item.id] && effective[item.id].explicit); }));
  const claimed = {};
  const wanted = {};
  for (const item of order) {
    const entry = effective[item.id] || { combo: '', explicit: false };
    const combo = canonical(entry.combo);
    if (!combo) { status[item.id] = { state: 'off', combo: '' }; continue; }
    if (reserved[combo]) { status[item.id]={state:'duplicate',combo:combo,label:(findAction(actions,reserved[combo])||{}).label||'Pentad'};continue; }
    if (claimed[combo]) {
      status[item.id] = { state: 'duplicate', combo: combo, label: claimed[combo] };
      continue;
    }
    const foreign = (used[combo] || []).filter(function(bind) {
      return !bind.owner || findAction(managed, bind.owner) === null || (entry.protected && bind.owner !== item.id);
    });
    if (foreign.length && (!entry.explicit || entry.protected)) {
      status[item.id] = { state: 'taken', combo: combo, label: foreign[0].label };
      continue;
    }
    claimed[combo] = item.label;
    wanted[item.id] = combo;
    const confirmed = (used[combo] || []).some(bind => bind.owner === item.id);
    status[item.id] = foreign.length ? { state: 'bound', combo: combo, label: foreign[0].label }
      : { state: entry.protected && !confirmed ? 'pending' : 'bound', combo: combo };
  }
  for (const item of actions) {
    if (item.fixed) status[item.id] = { state: 'fixed', combo: canonical(item.defaultKeys) };
  }
  // Free the keys our actions no longer use, and the keys a choice takes over.
  const unbound = {};
  function unbind(combo) {
    if (unbound[combo]) return;
    const keys = hyprKeys(combo);
    if (!keys) return;
    unbound[combo] = true;
    const raw = (used[combo] || []).map(function(bind) { return bind.key; });
    for (const line of unbindLines(keys, raw, usingLua)) lines.push(line);
  }
  for (const item of managed) {
    for (const combo of ownedCombos[item.id] || []) {
      if (wanted[item.id] !== combo && !reserved[combo]) {
        // Hyprland can only unbind a whole combination. If a third-party bind
        // appeared beside a protected Pentad bind, never remove it to clean ours up.
        const canRemove = !(effective[item.id] && effective[item.id].protected)
          || !(used[combo] || []).some(bind => !bind.owner || findAction(managed, bind.owner) === null);
        if (canRemove) unbind(combo);
      }
    }
  }
  for (const item of managed) {
    const combo = wanted[item.id];
    if (!combo) continue;
    const here = used[combo] || [];
    const mine = here.some(function(bind) { return bind.owner === item.id; });
    const others = here.some(function(bind) { return bind.owner !== item.id; });
    if (mine && !others && !unbound[combo]) continue;
    if (others) unbind(combo);
    const keys = hyprKeys(combo);
    if (keys) lines.push(bindLine(item, keys, usingLua));
  }
  return { lines: lines, status: status };
}

// The commands that carry `lines` out, as argument arrays.
export function commands(lines, usingLua) {
  if (!lines.length) return [];
  if (usingLua) return [['hyprctl', 'eval', lines.join('\n')]];
  return [['hyprctl', '--batch', lines.join(' ; ')]];
}
