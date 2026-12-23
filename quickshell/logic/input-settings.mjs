// Keyboard, mouse and touchpad settings for Settings → Input.
//
// Hyprland's own configuration stays the source: Pentad reads each option live (`hyprctl getoption
// input:<key> -j`) and keeps only what the user changes on the Input page as overrides in input.json.
// Overrides are applied live (`hyprctl eval 'hl.config{ input = ... }'` on a Lua config, `hyprctl
// keyword input:<key> <value>` on hyprlang) at start, after each change and after every config
// reload. Resetting an override reloads Hyprland, so its own value comes back.

export const maxLayouts = 4; // XKB groups

// Every option the page edits. `fallback` is Hyprland's default, shown until the live value is read.
export const options = Object.freeze([
  { key: 'kb_layout', section: 'keyboard', kind: 'text', fallback: 'us' },
  { key: 'kb_variant', section: 'keyboard', kind: 'text', fallback: '' },
  { key: 'kb_options', section: 'keyboard', kind: 'text', fallback: '' },
  { key: 'repeat_delay', section: 'typing', kind: 'integer', min: 150, max: 1000, step: 10, unit: 'ms', fallback: 600,
    label: 'Repeat delay', help: 'How long a key is held before it starts repeating.' },
  { key: 'repeat_rate', section: 'typing', kind: 'integer', min: 10, max: 80, step: 1, unit: '/s', fallback: 25,
    label: 'Repeat rate', help: 'Characters per second while a key repeats.' },
  { key: 'numlock_by_default', section: 'typing', kind: 'boolean', fallback: false, label: 'Num Lock on at start' },
  { key: 'sensitivity', section: 'mouse', kind: 'number', min: -1, max: 1, step: 0.05, fallback: 0,
    label: 'Pointer speed', help: 'From -1 (slowest) to 1 (fastest); 0 is the device default.' },
  { key: 'accel_profile', section: 'mouse', kind: 'select', fallback: '',
    choices: [['', 'Default'], ['adaptive', 'Adaptive'], ['flat', 'Flat']],
    label: 'Acceleration', help: 'Flat moves the pointer exactly as far as the mouse, which many players prefer.' },
  { key: 'natural_scroll', section: 'mouse', kind: 'boolean', fallback: false,
    label: 'Natural scrolling', help: 'Content moves the way the wheel turns, as on a touchscreen.' },
  { key: 'left_handed', section: 'mouse', kind: 'boolean', fallback: false, label: 'Swap left and right buttons' },
  { key: 'touchpad:tap-to-click', section: 'touchpad', kind: 'boolean', fallback: true, label: 'Tap to click' },
  { key: 'touchpad:natural_scroll', section: 'touchpad', kind: 'boolean', fallback: false,
    label: 'Natural scrolling', help: 'Content follows your fingers.' },
  { key: 'touchpad:disable_while_typing', section: 'touchpad', kind: 'boolean', fallback: true, label: 'Ignore while typing' },
  { key: 'touchpad:scroll_factor', section: 'touchpad', kind: 'number', min: 0.1, max: 3, step: 0.1, fallback: 1,
    label: 'Scroll speed' },
]);

// Ways to switch between layouts with the keyboard (an XKB grp: option). Super+Space is left out:
// Pentad uses it for search.
export const switchChoices = Object.freeze([
  ['', 'Only from the bar'],
  ['grp:alt_shift_toggle', 'Alt+Shift'],
  ['grp:ctrl_shift_toggle', 'Ctrl+Shift'],
  ['grp:caps_toggle', 'Caps Lock'],
]);

export function option(key) {
  return options.find(item => item.key === key) || null;
}

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const textPattern = /^[A-Za-z0-9_:,()+-]*$/;

export function validValue(key, value) {
  const spec = option(key);
  if (!spec) return false;
  if (spec.kind === 'boolean') return typeof value === 'boolean';
  if (spec.kind === 'text') return typeof value === 'string' && value.length <= 256 && textPattern.test(value);
  if (spec.kind === 'select') return spec.choices.some(([choice]) => choice === value);
  if (typeof value !== 'number' || !Number.isFinite(value) || value < spec.min || value > spec.max) return false;
  return spec.kind !== 'integer' || Number.isInteger(value);
}

export function validOverrides(value) {
  return isObject(value) && Object.entries(value).every(([key, item]) => validValue(key, item));
}

// The value hyprctl getoption -j reports, in the option's kind; undefined when it cannot be read.
export function parseOption(key, text) {
  const spec = option(key);
  let data;
  try {
    data = typeof text === 'string' ? JSON.parse(text) : text;
  } catch (error) {
    return undefined;
  }
  if (!spec || !isObject(data)) return undefined;
  const raw = 'str' in data ? data.str : 'float' in data ? data.float : 'int' in data ? data.int
    : 'value' in data ? data.value : 'data' in data ? data.data : undefined;
  if (raw === undefined || raw === null) return undefined;
  if (spec.kind === 'boolean') return raw === true || Number(raw) === 1 || raw === 'true';
  if (spec.kind === 'text' || spec.kind === 'select') {
    const value = String(raw).trim();
    if (value === '[[EMPTY]]') return '';
    return spec.kind === 'select' && !validValue(key, value) ? spec.fallback : value;
  }
  const number = Number(raw);
  if (!Number.isFinite(number)) return undefined;
  return spec.kind === 'integer' ? Math.round(number) : Math.round(number * 1000) / 1000;
}

export function valueOf(key, overrides, live) {
  if (isObject(overrides) && key in overrides) return overrides[key];
  if (isObject(live) && live[key] !== undefined) return live[key];
  const spec = option(key);
  return spec ? spec.fallback : undefined;
}

function hyprlangValue(value) {
  if (typeof value === 'boolean') return value ? 'true' : 'false';
  return String(value);
}

function luaValue(value) {
  if (typeof value === 'boolean' || typeof value === 'number') return String(value);
  return '"' + String(value).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
}

// hyprctl argument lists that apply `overrides` (one eval on Lua, one keyword per option otherwise).
export function commands(overrides, usingLua) {
  const entries = Object.entries(isObject(overrides) ? overrides : {}).filter(([key, value]) => validValue(key, value));
  if (entries.length === 0) return [];
  if (!usingLua)
    return entries.map(([key, value]) => ['hyprctl', 'keyword', 'input:' + key, hyprlangValue(value)]);
  const top = [], touchpad = [];
  for (const [key, value] of entries) {
    if (key.startsWith('touchpad:')) touchpad.push('["' + key.slice(9) + '"] = ' + luaValue(value));
    else top.push('["' + key + '"] = ' + luaValue(value));
  }
  if (touchpad.length) top.push('touchpad = { ' + touchpad.join(', ') + ' }');
  return [['hyprctl', 'eval', 'hl.config({ input = { ' + top.join(', ') + ' } })']];
}

export function withOverride(overrides, key, value) {
  const next = Object.assign({}, isObject(overrides) ? overrides : {});
  if (value === undefined) delete next[key];
  else next[key] = value;
  return next;
}

// ---- layouts ----

// kb_layout "us,ua" + kb_variant ",winkeys" → [{ code: 'us', variant: '' }, { code: 'ua', variant: 'winkeys' }].
export function layoutsFrom(layout, variant) {
  const codes = String(layout || '').split(',').map(item => item.trim());
  const variants = String(variant || '').split(',').map(item => item.trim());
  return codes.map((code, index) => ({ code, variant: variants[index] || '' })).filter(item => item.code !== '');
}

// The kb_layout and kb_variant overrides for a list of layouts.
export function layoutValues(layouts) {
  const list = layouts.slice(0, maxLayouts);
  const variants = list.map(item => item.variant || '');
  return { kb_layout: list.map(item => item.code).join(','), kb_variant: variants.some(Boolean) ? variants.join(',') : '' };
}

// Layouts and variants from the XKB names table ({ "ua": "Ukrainian", "ua(winkeys)": "Ukrainian (Windows)" }).
export function layoutCatalog(names) {
  const table = isObject(names) ? names : {};
  return Object.keys(table).filter(key => !key.includes('('))
    .map(code => ({ code, name: table[code] }))
    .sort((a, b) => a.name.localeCompare(b.name, 'en'));
}

// Layouts from `items` ({ code, name }) whose name or code matches `query`: names that start with it
// first, then names with a word that starts with it, then any other match; at most `limit`.
export function matchLayouts(items, query, limit) {
  const list = Array.isArray(items) ? items : [];
  const max = Number.isInteger(limit) && limit > 0 ? limit : list.length;
  const needle = String(query || '').trim().toLocaleLowerCase('en');
  if (needle === '') return list.slice(0, max);
  const rank = item => {
    const name = String(item.name || '').toLocaleLowerCase('en');
    const code = String(item.code || '').toLocaleLowerCase('en');
    if (name.startsWith(needle) || code === needle) return 0;
    if (name.split(/[\s(),-]+/).some(word => word.startsWith(needle))) return 1;
    if (name.includes(needle) || code.startsWith(needle)) return 2;
    return -1;
  };
  return list.map(item => ({ item, score: rank(item) })).filter(entry => entry.score >= 0)
    .sort((a, b) => a.score - b.score).slice(0, max).map(entry => entry.item);
}

export function variantsOf(code, names) {
  const table = isObject(names) ? names : {};
  const prefix = code + '(';
  return Object.keys(table).filter(key => key.startsWith(prefix) && key.endsWith(')'))
    .map(key => ({ variant: key.slice(prefix.length, -1), name: table[key] }))
    .sort((a, b) => a.name.localeCompare(b.name, 'en'));
}

// The grp: switch option in kb_options, and kb_options with another one in its place.
export function switchOf(kbOptions) {
  const found = String(kbOptions || '').split(',').map(item => item.trim()).find(item => item.startsWith('grp:'));
  return found || '';
}

export function withSwitch(kbOptions, choice) {
  const rest = String(kbOptions || '').split(',').map(item => item.trim()).filter(item => item && !item.startsWith('grp:'));
  return (choice ? rest.concat([choice]) : rest).join(',');
}

// Which kinds of device are connected, from hyprctl devices -j.
export function devicesFrom(text) {
  let data;
  try {
    data = typeof text === 'string' ? JSON.parse(text) : text;
  } catch (error) {
    return { keyboard: false, mouse: false, touchpad: false };
  }
  const mice = isObject(data) && Array.isArray(data.mice) ? data.mice : [];
  const keyboards = isObject(data) && Array.isArray(data.keyboards) ? data.keyboards : [];
  const touchpad = mice.some(item => /touchpad|trackpad|synaptics|elan|glidepoint/i.test(String(item && item.name || '')));
  return { keyboard: keyboards.length > 0, mouse: mice.some(item => !/touchpad|trackpad/i.test(String(item && item.name || ''))), touchpad };
}

// ---- touchpad gestures ----
//
// Gestures Pentad adds to Hyprland at runtime (hl.gesture on a Lua config, the `gesture` keyword on
// hyprlang), with a switch each on the Touchpad page. Like the options above they are applied at start
// and after every config reload, and turning one off reloads Hyprland so the user's own gestures come
// back. On a Lua configuration a gesture with `follow` is registered with start, update and finish
// callbacks that send its travel to the shell as `custom` events (logic/board-gesture.mjs), so the
// surface follows the fingers. Hyprlang reports no progress while the fingers move, so there the
// `binds` run once the swipe ends. The workspace swipe is Hyprland's own and follows the fingers.
export const gestures = Object.freeze([
  { id: 'board', fallback: true, label: 'Swipe up for the Board',
    help: 'Three fingers up show every window, following your fingers. Three fingers down close it again.',
    follow: { fingers: 3, direction: 'vertical', event: 'board' },
    binds: [
      { fingers: 3, direction: 'up', global: 'pentad:gesture-board-open' },
      { fingers: 3, direction: 'down', global: 'pentad:gesture-board-close' },
    ] },
  { id: 'workspaces', fallback: false, label: 'Swipe between workspaces',
    help: 'Three fingers left or right move to the next workspace, following your fingers. Leave this off if your Hyprland configuration already has a workspace swipe.',
    binds: [
      { fingers: 3, direction: 'horizontal', action: 'workspace' },
    ] },
]);

export function gesture(id) {
  return gestures.find(item => item.id === id) || null;
}

// The switches of a saved document that this version knows; anything else is dropped.
export function keptGestures(value) {
  const out = {};
  if (!isObject(value)) return out;
  for (const [key, item] of Object.entries(value))
    if (gesture(key) && typeof item === 'boolean') out[key] = item;
  return out;
}

// { board: true, workspaces: false }: each gesture's switch, the fallback where the document has none.
export function gestureStates(saved) {
  const source = isObject(saved) ? saved : {};
  const out = {};
  for (const item of gestures) out[item.id] = typeof source[item.id] === 'boolean' ? source[item.id] : item.fallback;
  return out;
}

function gestureLine(bind, usingLua) {
  if (usingLua) {
    const action = bind.global
      ? 'function() hl.dispatch(hl.dsp.global(' + JSON.stringify(bind.global) + ')) end'
      : JSON.stringify(bind.action);
    return 'hl.gesture({ fingers = ' + bind.fingers + ', direction = ' + JSON.stringify(bind.direction) + ', action = ' + action + ' })';
  }
  const action = bind.global ? 'dispatcher,global,' + bind.global : bind.action;
  return bind.fingers + ',' + bind.direction + ',' + action;
}

// The Lua line of a gesture that follows the fingers: each phase sends a `custom` event
// "pentad-gesture,<event>,<phase>[,...]" (logic/board-gesture.mjs reads it).
function followLine(follow) {
  const send = tail => 'hl.dispatch(hl.dsp.event("pentad-gesture,' + follow.event + ',' + tail + '))';
  return 'hl.gesture({ fingers = ' + follow.fingers + ', direction = ' + JSON.stringify(follow.direction) + ', action = { '
    + 'start = function() ' + send('start"') + ' end, '
    + 'update = function(e) ' + send('update," .. e.delta.y .. "," .. e.time_ms') + ' end, '
    + 'finish = function(e) ' + send('finish," .. tostring(e.cancelled == true)') + ' end } })';
}

// hyprctl argument lists that add the gestures switched on in `states` (see gestureStates).
export function gestureCommands(states, usingLua) {
  const shown = gestures.filter(item => isObject(states) && states[item.id] === true);
  if (shown.length === 0) return [];
  if (usingLua) {
    const lines = [];
    for (const item of shown)
      if (item.follow) lines.push(followLine(item.follow));
      else lines.push(...item.binds.map(bind => gestureLine(bind, true)));
    return [['hyprctl', 'eval', lines.join('\n')]];
  }
  const binds = [];
  for (const item of shown) binds.push(...item.binds);
  return binds.map(bind => ['hyprctl', 'keyword', 'gesture', gestureLine(bind, false)]);
}
