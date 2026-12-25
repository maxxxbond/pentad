// The app menu behind the focused window's name on the bar: what the app itself offers (a new
// window and the actions of its .desktop file), what Hyprland can do with the window, and closing.
// Pure: features/bar/AppMenu.qml gathers the facts, turns each entry's `action` into a call and
// translates `text` with its `args`.

const addressPattern = /^0x[0-9a-f]{1,16}$/i;

function cleanName(value) {
  return String(value || '').replace(/\s+/g, ' ').trim().slice(0, 64);
}

// The name the menu uses for the app: the .desktop Name, else the window class as it is.
export function appName(facts) {
  return cleanName(facts && facts.entryName) || cleanName(facts && facts.appClass) || 'App';
}

// Workspaces a window can move to: the normal ones that exist, in order, without its own, then
// "New workspace". Special and game workspaces (ids above 8999 or below 1) are left out.
export function workspaceTargets(workspaceIds, currentId) {
  const ids = [...new Set((Array.isArray(workspaceIds) ? workspaceIds : [])
    .map(Number).filter(id => Number.isInteger(id) && id > 0 && id < 9000 && id !== Number(currentId)))]
    .sort((a, b) => a - b);
  return ids.map(id => ({ id: 'workspace-' + id, text: 'Workspace {number}', args: { number: id },
    action: { kind: 'move', workspace: String(id) } }))
    .concat([{ id: 'workspace-new', text: 'New workspace', action: { kind: 'move', workspace: 'empty' } }]);
}

// facts: { entryName, appClass, hasEntry, desktopActions: [{ name, icon }], window: { address,
//   floating, pinned, workspaceId, shareHidden }, appWindows: [address], workspaceIds: [id], hasSheet,
//   canPip, pip (the window can have a live picture on top of the others, and has one),
//   shareHiding (the compositor can keep a window out of screen sharing), hints: { close, float } }
// Returns rows for TrayMenuLevel: { id, text, args, translate, icon, hint, danger, isSection, isSeparator, enabled, action, children }.
export function menuEntries(facts) {
  const f = facts || {};
  const window = f.window && addressPattern.test(String(f.window.address || '')) ? f.window : null;
  if (!window) return [];
  const name = appName(f);
  const hints = f.hints || {};
  const entries = [{ id: 'section-app', isSection: true, text: name, enabled: false }];
  if (f.hasEntry) entries.push({ id: 'new-window', text: 'New window', icon: 'add', action: { kind: 'launch' } });
  const actions = Array.isArray(f.desktopActions) ? f.desktopActions : [];
  actions.slice(0, 8).forEach((item, index) => {
    const text = cleanName(item && item.name);
    if (text) entries.push({ id: 'desktop-action-' + index, text: text, translate: false,
      icon: 'desktop-action', action: { kind: 'desktop-action', index: index } });
  });
  if (entries.length === 1) entries.pop();
  else entries.push({ id: 'separator-app', isSeparator: true, enabled: false });

  const floating = window.floating === true;
  entries.push({ id: 'section-window', isSection: true, text: 'Window', enabled: false });
  entries.push({ id: 'float', text: floating ? 'Tile' : 'Float', icon: floating ? 'tile' : 'float',
    hint: hints.float || '', action: { kind: 'float', on: !floating } });
  // Hyprland pins only floating windows.
  const pinned = window.pinned === true;
  entries.push({ id: 'pin', text: pinned ? 'Show on this workspace only' : 'Show on every workspace', icon: 'pin',
    enabled: floating || pinned,
    action: { kind: 'pin', on: window.pinned !== true } });
  if (f.canPip === true) entries.push({ id: 'pip', text: f.pip === true ? 'Close picture in picture' : 'Picture in picture',
    icon: 'pip', hint: hints.pip || '', action: { kind: 'pip', on: f.pip !== true } });
  // Screen sharing draws the window black (Hyprland's no_screen_share); the privacy menu lists it.
  if (f.shareHiding === true) {
    const hidden = window.shareHidden === true;
    entries.push({ id: 'share-hidden', text: hidden ? 'Show in screen sharing' : 'Hide from screen sharing',
      icon: hidden ? 'share-show' : 'share-hide', action: { kind: 'share-hidden', on: !hidden } });
  }
  entries.push({ id: 'move', text: 'Move to workspace', icon: 'move', hasChildren: true,
    children: workspaceTargets(f.workspaceIds, window.workspaceId) });
  if (f.hasSheet) entries.push({ id: 'shortcuts', text: '{app} shortcuts', args: { app: name }, icon: 'keyboard',
    action: { kind: 'shortcuts' } });

  entries.push({ id: 'separator-close', isSeparator: true, enabled: false });
  entries.push({ id: 'close', text: 'Close window', icon: 'close', hint: hints.close || '', action: { kind: 'close' } });
  const others = (Array.isArray(f.appWindows) ? f.appWindows : []).filter(address => addressPattern.test(String(address)));
  const count = new Set(others.concat([window.address])).size;
  if (count > 1) entries.push({ id: 'quit', text: 'Quit {app} ({count} windows)', args: { app: name, count: count },
    icon: 'power', danger: true, action: { kind: 'quit' } });
  return entries;
}

// The Hyprland dispatch for one window action, as [lua, legacy]; null when the action or the
// address is not valid. Close and quit use the graceful close, never a kill.
export function windowDispatch(action, address) {
  const target = String(address || '');
  if (!action || !addressPattern.test(target)) return null;
  const selector = JSON.stringify('address:' + target);
  const legacy = 'address:' + target;
  switch (action.kind) {
  case 'float':
    return ['hl.dsp.window.float({ window = ' + selector + ', action = "' + (action.on ? 'on' : 'off') + '" })',
      (action.on ? 'setfloating ' : 'settiled ') + legacy];
  case 'pin':
    return ['hl.dsp.window.pin({ window = ' + selector + ', action = "' + (action.on ? 'on' : 'off') + '" })',
      'pin ' + legacy];
  case 'move': {
    const workspace = String(action.workspace || '');
    if (!/^(\d{1,4}|empty)$/.test(workspace)) return null;
    return ['hl.dsp.window.move({ window = ' + selector + ', workspace = ' + JSON.stringify(workspace) + ', follow = false })',
      'movetoworkspacesilent ' + workspace + ',' + legacy];
  }
  case 'close':
    return ['hl.dsp.window.close({ window = ' + selector + ' })', 'closewindow ' + legacy];
  case 'share-hidden': {
    const value = action.on ? '1' : '0';
    return ['hl.dsp.window.set_prop({ prop = "no_screen_share", value = "' + value + '", window = ' + selector + ' })',
      'setprop ' + legacy + ' no_screen_share ' + value];
  }
  default:
    return null;
  }
}

// The shortcut that does `dispatcher` in Hyprland's bind list (keybinds.mjs parseBinds groups), as
// "Super Q", or ''. Lua binds hide their dispatcher, so only a described or legacy bind is found.
export function shortcutHint(groups, dispatchers) {
  const wanted = (Array.isArray(dispatchers) ? dispatchers : [dispatchers]).map(String);
  for (const group of Array.isArray(groups) ? groups : []) {
    if (!group || group.kind === 'submap') continue;
    for (const bind of Array.isArray(group.binds) ? group.binds : []) {
      if (bind && !bind.submap && wanted.indexOf(String(bind.dispatcher)) >= 0 && Array.isArray(bind.keys) && bind.keys.length)
        return bind.keys.join(' ');
    }
  }
  return '';
}

// The windows kept out of screen sharing that still exist, in the order they were hidden. `hidden` is
// the list of addresses the shell hid, `present` the addresses of the open windows.
export function liveShareHidden(hidden, present) {
  const open = new Set((Array.isArray(present) ? present : []).map(address => String(address).toLowerCase()));
  return [...new Set((Array.isArray(hidden) ? hidden : []).map(String))]
    .filter(address => addressPattern.test(address) && open.has(address.toLowerCase()));
}

// The list after hiding (`on`) or showing one window again.
export function updateShareHidden(hidden, address, on) {
  const list = (Array.isArray(hidden) ? hidden : []).map(String).filter(item => item.toLowerCase() !== String(address).toLowerCase());
  return on && addressPattern.test(String(address)) ? list.concat([String(address)]) : list;
}
