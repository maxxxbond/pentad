// How new windows are arranged: tiled by Hyprland's layout (its own behaviour) or floating, the way
// most other desktops place them. Floating is a runtime window rule that Pentad adds while it runs;
// the user's Hyprland files are never written. services/WindowMode.qml applies it.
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
