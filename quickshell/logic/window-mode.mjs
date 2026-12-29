// How new windows are arranged: tiled by Hyprland's layout (its own behaviour) or floating, the way
// most other desktops place them. Floating is a runtime window rule that Pentad adds while it runs;
// the user's Hyprland files are never written. services/WindowMode.qml applies it.
import { windowSize } from './settings-layout.mjs';

export const MODES = Object.freeze(['tile', 'float']);
export const DEFAULT_MODE = 'tile';
// The rule's name on a Lua config, so applying it again replaces it instead of adding another.
export const RULE_NAME = 'pentad-floating-windows';

const addressPattern = /^0x[0-9a-f]{1,16}$/i;

export function normalizeMode(value) {
  return MODES.includes(value) ? value : DEFAULT_MODE;
}

// The hyprctl argument list that makes every new window float. Hyprland 0.53+ rule syntax on
// hyprland.conf; a named rule on a Lua config.
export function ruleCommand(usingLua) {
  if (usingLua)
    return ['hyprctl', 'eval', 'hl.window_rule({ name = "' + RULE_NAME + '", match = { class = ".*" }, float = true })'];
  return ['hyprctl', 'keyword', 'windowrule', 'match:class .*, float on'];
}

// The window on its own, floating (`on`) or tiled (`off`).
export function floatCommand(address, on, usingLua) {
  const value = String(address || '');
  if (!addressPattern.test(value)) return [];
  if (usingLua)
    return ['hyprctl', 'dispatch', 'hl.dsp.window.float({ window = "address:' + value + '", action = "' + (on ? 'on' : 'off') + '" })'];
  return ['hyprctl', 'dispatch', on ? 'setfloating' : 'settiled', 'address:' + value];
}

function parseClients(text) {
  let list;
  try {
    list = typeof text === 'string' ? JSON.parse(text) : text;
  } catch (error) {
    return [];
  }
  return Array.isArray(list) ? list.filter(item => item && typeof item === 'object') : [];
}

// Ordinary windows Hyprland tiles now (from `hyprctl clients -j`): mapped, on a normal workspace, not
// fullscreen or maximised, not hidden. Switching to floating lifts exactly these, so a game in
// fullscreen and windows on special workspaces stay as they are.
export function tiledWindows(text) {
  return parseClients(text).filter(client => client.mapped !== false && client.hidden !== true
    && client.floating === false && !client.fullscreen
    && client.workspace && Number(client.workspace.id) > 0
    && addressPattern.test(String(client.address || '')))
    .map(client => String(client.address));
}

// Of the windows Pentad lifted, the ones that still exist and still float; switching back to tiling
// puts these back. Windows the user moved into tiling, or closed, are left alone.
export function windowsToTile(lifted, text) {
  const floating = new Set(parseClients(text)
    .filter(client => client.floating === true && !client.fullscreen)
    .map(client => String(client.address)));
  return (Array.isArray(lifted) ? lifted : []).filter(address => floating.has(String(address)));
}

// Settings opens at one of a few standard sizes (logic/settings-layout.mjs), the largest that fits
// in 90 % of the screen, centred on it. Logical output coordinates, including negative origins on
// secondary screens.
export function settingsGeometry(screen) {
  if (!screen || ![screen.x, screen.y, screen.width, screen.height].every(Number.isFinite)
      || screen.width <= 0 || screen.height <= 0) return null;
  const size = windowSize(screen);
  const width = size.width;
  const height = size.height;
  return { width, height, x: Math.round(screen.x + (screen.width - width) / 2),
    y: Math.round(screen.y + (screen.height - height) / 2) };
}

// Always address the mapped Settings client, even if focus changed during startup.
export function settingsPlacement(address, screen, usingLua) {
  const box = settingsGeometry(screen);
  const command = floatCommand(address, true, usingLua);
  if (!box || !command.length) return [];
  const selector = 'address:' + address;
  if (usingLua) return [command[2],
    'hl.dsp.window.resize({ window = "' + selector + '", x = ' + box.width + ', y = ' + box.height + ', relative = false })',
    'hl.dsp.window.center({ window = "' + selector + '" })'];
  return [command.slice(2).join(' '), 'resizewindowpixel exact ' + box.width + ' ' + box.height + ',' + selector,
    'movewindowpixel exact ' + box.x + ' ' + box.y + ',' + selector];
}

// The rule that makes Pentad's own Settings window float from its first frame. Without it Hyprland
// tiles the window when it maps, so every other window on the workspace moves aside, and moves back
// when Settings closes; the placement above only lifts it afterwards. A Lua config names the rule,
// so applying it again replaces it.
export const SETTINGS_RULE_NAME = 'pentad-settings-window';
// Settings → Windows → Settings window: Pentad floats its Settings window (the default), or leaves it to
// Hyprland's layout like any other new window.
export const SETTINGS_WINDOW_MODES = Object.freeze(['float', 'tile']);
export const DEFAULT_SETTINGS_WINDOW = 'float';
export function normalizeSettingsWindow(value) {
  return SETTINGS_WINDOW_MODES.includes(value) ? value : DEFAULT_SETTINGS_WINDOW;
}

// An anchored pattern for an exact app id or title. Characters a regex, hyprlang or a Lua string
// would read specially match any one character instead, so the rule can never break or widen
// beyond a value of the same length.
function exactPattern(text) {
  const value = String(text || '');
  if (!value || value.length > 200) return '';
  return '^(' + value.replace(/[\u0000-\u001f\\^$.|?*+()[\]{}#,;"'=]/g, '.') + ')$';
}

export function settingsRuleCommand(appId, title, usingLua) {
  const app = exactPattern(appId);
  const name = exactPattern(title);
  if (!app || !name) return [];
  if (usingLua)
    return ['hyprctl', 'eval', 'hl.window_rule({ name = "' + SETTINGS_RULE_NAME + '", match = { class = "' + app
      + '", title = "' + name + '" }, float = true })'];
  return ['hyprctl', 'keyword', 'windowrule', 'match:class ' + app + ', match:title ' + name + ', float on'];
}
