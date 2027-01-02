// What Pentad knows about the compositor it runs on. Hyprland is spoken to through Quickshell's own
// module; every other compositor is read through its command-line IPC client, and the answers are
// turned into the same shape the Hyprland module gives (monitors, workspaces and toplevels with a
// `lastIpcObject`), so the rest of the shell reads one model.

export const KINDS = Object.freeze(['hyprland', 'niri', 'sway', 'mango']);

// Which compositor this session runs on, from its environment. `PENTAD_COMPOSITOR` wins, so a
// session that sets several sockets (a nested test compositor) can still say which one it means.
export function detectKind(env) {
    const value = name => {
        const raw = env && typeof env === 'object' ? env[name] : '';
        return typeof raw === 'string' ? raw.trim() : '';
    };
    const forced = value('PENTAD_COMPOSITOR').toLowerCase();
    if (KINDS.indexOf(forced) >= 0) return forced;
    if (value('HYPRLAND_INSTANCE_SIGNATURE')) return 'hyprland';
    if (value('NIRI_SOCKET')) return 'niri';
    if (value('MANGO_INSTANCE_SIGNATURE')) return 'mango';
    if (value('SWAYSOCK')) return 'sway';
    const desktop = value('XDG_CURRENT_DESKTOP').toLowerCase().split(':');
    for (const kind of KINDS)
        if (desktop.indexOf(kind) >= 0) return kind;
    return 'unknown';
}

// The variables detectKind reads, for callers that have a lookup function instead of an object.
export const ENVIRONMENT = Object.freeze(['PENTAD_COMPOSITOR', 'HYPRLAND_INSTANCE_SIGNATURE', 'NIRI_SOCKET',
    'MANGO_INSTANCE_SIGNATURE', 'SWAYSOCK', 'XDG_CURRENT_DESKTOP']);

export function detectKindWith(read) {
    const env = {};
    for (const name of ENVIRONMENT) {
        const raw = typeof read === 'function' ? read(name) : '';
        env[name] = typeof raw === 'string' ? raw : '';
    }
    return detectKind(env);
}

const hyprlandOnly = Object.freeze({
    // Shortcuts registered with the compositor itself and key-release observers (bare Super).
    globalShortcuts: true,
    // A pointer grab that closes a menu on an outside press.
    focusGrab: true,
    // Window rules, binds, input options and monitor layout written while the session runs.
    runtimeConfig: true,
    // Live pictures of single windows.
    windowCapture: true,
    // Dropping a window beside another one (layout preselect) and pinning.
    placement: true,
    pin: true,
    sendShortcut: true,
    specialWorkspaces: true,
    screencastEvents: true,
    cursorSocket: true,
    nightLight: true,
});

const none = Object.freeze(Object.keys(hyprlandOnly).reduce((flags, key) => {
    flags[key] = false;
    return flags;
}, {}));

// What the compositor lets the shell do. A view asks for a flag, never for a compositor's name.
export function capabilities(kind) {
    const base = kind === 'hyprland' ? hyprlandOnly : none;
    return Object.freeze(Object.assign({}, base, {
        kind: KINDS.indexOf(kind) >= 0 ? kind : 'unknown',
        // The compositor answers at all: windows, workspaces and outputs are known.
        desktop: KINDS.indexOf(kind) >= 0,
        // Workspaces exist only while they hold windows (plus one spare), so the bar offers no
        // empty numbered ones ahead of time.
        dynamicWorkspaces: kind === 'niri',
        // Windows can be sent to any workspace number, even one that does not exist yet.
        virtualWorkspaces: kind === 'hyprland' || kind === 'sway' || kind === 'mango',
        tearing: kind === 'hyprland' || kind === 'mango',
        keyboardLayoutSwitch: KINDS.indexOf(kind) >= 0,
    }));
}

export function addressForId(id) {
    const value = Number(id);
    return Number.isSafeInteger(value) && value >= 0 ? '0x' + value.toString(16) : '';
}

export function idForAddress(address) {
    const text = String(address === undefined || address === null ? '' : address).trim().toLowerCase();
    if (!/^(0x)?[\da-f]{1,13}$/.test(text)) return -1;
    const value = Number.parseInt(text.replace(/^0x/, ''), 16);
    return Number.isSafeInteger(value) ? value : -1;
}

// wl_output transform as a number 0–7 from the names compositors print.
export function transformNumber(name) {
    const text = String(name === undefined || name === null ? '' : name).toLowerCase().replace(/[\s_]/g, '-');
    const table = { 'normal': 0, '90': 1, '180': 2, '270': 3, 'flipped': 4, 'flipped-90': 5,
        'flipped-180': 6, 'flipped-270': 7, 'flipped90': 5, 'flipped180': 6, 'flipped270': 7 };
    if (Object.prototype.hasOwnProperty.call(table, text)) return table[text];
    const value = Number(name);
    return Number.isInteger(value) && value >= 0 && value <= 7 ? value : 0;
}

// The number Pentad shows and addresses a workspace by. Compositors that number workspaces per
// output repeat the numbers on every screen; the first output keeps them as they are and each
// further output gets its own hundred, so one number still means one workspace.
export function workspaceNumber(outputIndex, index) {
    const slot = Number(index);
    if (!Number.isInteger(slot) || slot < 1) return 0;
    return outputIndex > 0 ? outputIndex * 100 + slot : slot;
}

function finite(value, fallback) {
    const number = Number(value);
    return Number.isFinite(number) ? number : fallback;
}

function text(value) {
    return typeof value === 'string' ? value : '';
}

// Keeps one object per monitor, workspace and window for as long as it lives. The shell tells
// windows apart by object identity (logic/overview.mjs identity tracker), so a window that only
// changed its title must stay the same object.
//
// sync(rows) takes plain rows:
//   outputs:    { name, x, y, width, height (logical), scale, transform, focused }
//   workspaces: { key, id, name, output, active, focused, ref }
//   windows:    { id, title, appId, pid, workspace (key), x, y, width, height, floating,
//                 fullscreen, focused, hidden, focusOrder }
// and returns { monitors, workspaces, toplevels, activeToplevel, focusedWorkspace, focusedMonitor }.
export function createDesktopModel() {
    let monitors = new Map();
    let workspaces = new Map();
    let toplevels = new Map();

    function sync(rows) {
        const outputRows = Array.isArray(rows && rows.outputs) ? rows.outputs : [];
        const workspaceRows = Array.isArray(rows && rows.workspaces) ? rows.workspaces : [];
        const windowRows = Array.isArray(rows && rows.windows) ? rows.windows : [];

        const nextMonitors = new Map();
        const monitorList = [];
        outputRows.forEach((row, index) => {
            const name = text(row && row.name);
            if (!name || nextMonitors.has(name)) return;
            const monitor = monitors.get(name) || { name };
            const scale = finite(row.scale, 1) > 0 ? finite(row.scale, 1) : 1;
            const transform = transformNumber(row.transform);
            const logicalWidth = Math.max(0, finite(row.width, 0));
            const logicalHeight = Math.max(0, finite(row.height, 0));
            const turned = transform % 2 !== 0;
            monitor.id = index;
            monitor.x = finite(row.x, 0);
            monitor.y = finite(row.y, 0);
            // Like Hyprland: the size of the mode in pixels, before scale and rotation.
            monitor.width = Math.round((turned ? logicalHeight : logicalWidth) * scale);
            monitor.height = Math.round((turned ? logicalWidth : logicalHeight) * scale);
            monitor.scale = scale;
            monitor.focused = row.focused === true;
            monitor.activeWorkspace = null;
            monitor.lastIpcObject = { id: index, name, x: monitor.x, y: monitor.y, width: monitor.width,
                height: monitor.height, scale, transform, reserved: [0, 0, 0, 0], focused: monitor.focused };
            nextMonitors.set(name, monitor);
            monitorList.push(monitor);
        });

        const nextWorkspaces = new Map();
        const workspaceList = [];
        for (const row of workspaceRows) {
            const key = text(row && row.key);
            const monitor = nextMonitors.get(text(row && row.output));
            if (!key || !monitor || nextWorkspaces.has(key)) continue;
            const workspace = workspaces.get(key) || { key, toplevels: { values: [] } };
            const id = Number.isInteger(row.id) ? row.id : -1;
            workspace.id = id;
            workspace.name = text(row.name) || (id > 0 ? String(id) : key);
            workspace.monitor = monitor;
            workspace.active = row.active === true;
            workspace.focused = row.focused === true;
            workspace.hasFullscreen = false;
            workspace.ref = row.ref === undefined ? null : row.ref;
            workspace.toplevels = { values: [] };
            workspace.lastIpcObject = { id, name: workspace.name, monitor: monitor.name, windows: 0 };
            if (workspace.active) monitor.activeWorkspace = workspace;
            nextWorkspaces.set(key, workspace);
            workspaceList.push(workspace);
        }

        const ordered = windowRows.filter(row => row && Number.isSafeInteger(row.id) && row.id >= 0)
            .slice().sort((a, b) => finite(b.focusOrder, 0) - finite(a.focusOrder, 0));
        const history = new Map();
        ordered.forEach((row, index) => { history.set(row.id, index); });

        const nextToplevels = new Map();
        const toplevelList = [];
        let activeToplevel = null;
        for (const row of windowRows) {
            if (!row || !Number.isSafeInteger(row.id) || row.id < 0) continue;
            const address = addressForId(row.id);
            const workspace = nextWorkspaces.get(text(row.workspace));
            if (!address || !workspace || nextToplevels.has(address)) continue;
            // IPC container ids can be recycled, including between two complete snapshots.
            // A PID change is evidence of a replacement; a rename, move or missing PID is not.
            const previous = toplevels.get(address);
            const pid = Number.isInteger(row.pid) && row.pid > 0 ? row.pid : -1;
            const replaced = previous && previous.ownerPid > 0 && pid > 0 && previous.ownerPid !== pid;
            const toplevel = previous && !replaced ? previous : { address, wayland: null };
            if (pid > 0) toplevel.ownerPid = pid;
            const appId = text(row.appId);
            const fullscreen = row.fullscreen === true;
            toplevel.title = text(row.title);
            toplevel.workspace = workspace;
            toplevel.monitor = workspace.monitor;
            toplevel.activated = row.focused === true;
            toplevel.lastIpcObject = { address, class: appId, initialClass: appId, title: toplevel.title,
                pid: Number.isInteger(row.pid) ? row.pid : -1,
                at: [Math.round(finite(row.x, 0)), Math.round(finite(row.y, 0))],
                size: [Math.round(Math.max(0, finite(row.width, 0))), Math.round(Math.max(0, finite(row.height, 0)))],
                floating: row.floating === true, fullscreen: fullscreen ? 2 : 0, fullscreenClient: fullscreen ? 2 : 0,
                pinned: false, hidden: row.hidden === true, mapped: true, grouped: [],
                focusHistoryID: history.has(row.id) ? history.get(row.id) : -1,
                workspace: { id: workspace.id, name: workspace.name }, monitor: workspace.monitor.id };
            workspace.toplevels.values.push(toplevel);
            workspace.lastIpcObject.windows++;
            if (fullscreen) workspace.hasFullscreen = true;
            if (toplevel.activated) activeToplevel = toplevel;
            nextToplevels.set(address, toplevel);
            toplevelList.push(toplevel);
        }

        monitors = nextMonitors;
        workspaces = nextWorkspaces;
        toplevels = nextToplevels;
        const focusedMonitor = monitorList.find(monitor => monitor.focused) || monitorList[0] || null;
        const focusedWorkspace = workspaceList.find(workspace => workspace.focused)
            || (focusedMonitor ? focusedMonitor.activeWorkspace : null);
        return { monitors: monitorList, workspaces: workspaceList, toplevels: toplevelList,
            activeToplevel, focusedWorkspace, focusedMonitor };
    }

    return { sync, forgetWindow: address => toplevels.delete(address) };
}

// A fingerprint of the rows, so a backend publishes only when something the shell shows changed.
export function rowsSignature(rows) {
    return JSON.stringify([rows && rows.outputs, rows && rows.workspaces, rows && rows.windows]);
}
