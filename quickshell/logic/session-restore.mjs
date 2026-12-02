// Session restore: reopen the apps of the last session on their workspaces (tools/pentad_session.py).
// Qt-free.

export const MODES = Object.freeze(['off', 'ask', 'auto']);
// The window list is saved a while after it last changed, so the burst of closing windows during a
// logout never reaches the file; and at most this often.
export const SAVE_DELAY_MS = 60 * 1000;
// New windows are matched to the apps that were started for this long.
export const MATCH_WINDOW_MS = 45 * 1000;
// At start-up, the desktop counts as a fresh login when it has no windows after this long.
export const SETTLE_MS = 4000;

export function mode(value) {
  return MODES.indexOf(value) >= 0 ? value : 'ask';
}

// The helper's load reply as a plan: apps with a command and at least one workspace.
export function parsePlan(reply) {
  if (!reply || reply.ok !== true || !Array.isArray(reply.apps)) return { apps: [], savedAt: 0 };
  const apps = reply.apps.filter(app => app && Array.isArray(app.command) && app.command.length > 0
    && app.command.every(part => typeof part === 'string' && part !== '')
    && Array.isArray(app.workspaces) && app.workspaces.length > 0)
    .map(app => ({ command: app.command.slice(), appClass: typeof app.class === 'string' ? app.class : '',
      workspaces: app.workspaces.map(String) }));
  const savedAt = Date.parse(reply.savedAt);
  return { apps, savedAt: Number.isFinite(savedAt) ? savedAt : 0 };
}

export function windowCount(plan) {
  return plan.apps.reduce((sum, app) => sum + app.workspaces.length, 0);
}

// Offer the restore only on a fresh login (no windows yet) with something saved.
export function shouldOffer(modeValue, openWindows, plan) {
  return mode(modeValue) !== 'off' && openWindows === 0 && plan.apps.length > 0;
}

// One expected window per saved window, in order, waiting for a new window of its class.
export function expectations(plan, now) {
  const list = [];
  for (const app of plan.apps) {
    for (const workspace of app.workspaces) {
      list.push({ appClass: app.appClass.toLowerCase(), workspace, until: now + MATCH_WINDOW_MS });
    }
  }
  return list;
}

// A Hyprland workspace selector for a saved workspace: ids as they are, names as name:<name>.
export function workspaceSelector(workspace) {
  return /^\d+$/.test(workspace) ? workspace : `name:${workspace}`;
}

// Hyprland's selector for a window. Quickshell reports addresses as bare hex, Hyprland wants 0x in
// front; '' for anything that is not an address.
export function windowSelector(address) {
  const hex = String(address === undefined || address === null ? '' : address).trim().toLowerCase().replace(/^0x/, '');
  return /^[\da-f]{1,16}$/.test(hex) ? `address:0x${hex}` : '';
}

// Matches windows that appeared since the restore started to the expected ones, first come first served.
// windows: [{ address, appClass }] not seen before. Returns the moves and what is still expected.
export function match(expected, windows, now) {
  const left = expected.filter(item => item.until > now);
  const moves = [];
  for (const window of windows) {
    const appClass = String(window.appClass || '').toLowerCase();
    if (!appClass) continue;
    const index = left.findIndex(item => item.appClass === appClass);
    if (index < 0) continue;
    moves.push({ address: window.address, workspace: workspaceSelector(left[index].workspace) });
    left.splice(index, 1);
  }
  return { moves, expected: left };
}
