// Niri: its event stream (`niri msg --json event-stream`) folded into one state, that state as rows
// for logic/compositor.mjs, and the `niri msg action …` commands for what the shell asks of it.
import { idForAddress, workspaceNumber } from './compositor.mjs';

export const STREAM_COMMAND = Object.freeze(['niri', 'msg', '--json', 'event-stream']);
export const OUTPUTS_COMMAND = Object.freeze(['niri', 'msg', '--json', 'outputs']);

export function initialState() {
    return { workspaces: [], windows: [], outputs: [], layouts: { names: [], current: 0 }, casts: 0, castStreams: [],
        overview: false, ready: false };
}

function isObject(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value);
}

// A session may own several streams. Do not clear sharing when one of them stops.
function castEntry(cast) {
    if (!isObject(cast) || !Number.isSafeInteger(cast.stream_id) || cast.stream_id < 0
        || typeof cast.is_active !== 'boolean' || typeof cast.kind !== 'string'
        || !cast.kind.trim() || !isObject(cast.target)) return null;
    const targets = Object.keys(cast.target);
    if (targets.length !== 1 || !isObject(cast.target[targets[0]])) return null;
    const target = targets[0];
    const value = cast.target[target];
    if (target === 'Output' && (typeof value.name !== 'string' || !value.name.trim())) return null;
    if (target === 'Window' && (!Number.isSafeInteger(value.id) || value.id < 0)) return null;
    // Keep active future kinds conservative; only a known non-content cast turns protection off.
    return { id: cast.stream_id, sharing: cast.is_active && target !== 'Nothing'
        && cast.kind !== 'ExtImageCopyCaptureCursor' };
}

function activeCasts(streams) {
    return streams.filter(item => item.sharing).length;
}

function replaceWindow(windows, window) {
    let found = false;
    const next = windows.map(item => {
        if (item.id !== window.id) return window.is_focused ? Object.assign({}, item, { is_focused: false }) : item;
        found = true;
        return window;
    });
    if (!found) next.push(window);
    return next;
}

function snapshotRows(items) {
    return Array.isArray(items) && items.every(item => isObject(item) && Number.isSafeInteger(item.id) && item.id >= 0);
}

// One line of the event stream. Returns the next state and whether the outputs must be read again:
// Niri sends no event of its own for a display that came, went or changed.
export function reduce(state, line) {
    let event = line;
    if (typeof line === 'string') {
        try { event = JSON.parse(line); } catch (error) { return { state, outputsStale: false, changed: false }; }
    }
    if (!isObject(event)) return { state, outputsStale: false, changed: false };
    const name = Object.keys(event)[0];
    const data = isObject(event[name]) ? event[name] : {};
    const next = Object.assign({}, state);
    let outputsStale = false;
    let retiredWindows = null;
    switch (name) {
    case 'WorkspacesChanged':
        if (!snapshotRows(data.workspaces))
            return { state, outputsStale: false, changed: false };
        next.workspaces = data.workspaces;
        next.ready = true; // Full workspace list, including an explicit empty one.
        outputsStale = true;
        break;
    case 'WorkspaceActivated': {
        const target = state.workspaces.find(item => item.id === data.id);
        if (!target) return { state, outputsStale: false, changed: false };
        next.workspaces = state.workspaces.map(item => {
            const sameOutput = item.output === target.output;
            return Object.assign({}, item, {
                is_active: item.id === data.id ? true : (sameOutput ? false : item.is_active),
                is_focused: data.focused ? item.id === data.id : item.is_focused,
            });
        });
        break;
    }
    case 'WorkspaceActiveWindowChanged':
        next.workspaces = state.workspaces.map(item => item.id === data.workspace_id
            ? Object.assign({}, item, { active_window_id: data.active_window_id }) : item);
        break;
    case 'WorkspaceUrgencyChanged':
        next.workspaces = state.workspaces.map(item => item.id === data.id
            ? Object.assign({}, item, { is_urgent: data.urgent === true }) : item);
        break;
    case 'WindowsChanged':
        if (!snapshotRows(data.windows))
            return { state, outputsStale: false, changed: false };
        if (state.windows.length) {
            const ids = new Set(data.windows.map(window => window.id));
            retiredWindows = state.windows.filter(window => !ids.has(window.id)).map(window => window.id);
        }
        next.windows = data.windows;
        next.windowsReady = true;
        break;
    case 'WindowOpenedOrChanged':
        if (!isObject(data.window)) return { state, outputsStale: false, changed: false };
        next.windows = replaceWindow(state.windows, data.window);
        break;
    case 'WindowClosed':
        if (Number.isSafeInteger(data.id) && data.id >= 0) retiredWindows = [data.id];
        next.windows = state.windows.filter(item => item.id !== data.id);
        break;
    case 'WindowFocusChanged':
        next.windows = state.windows.map(item => item.is_focused !== (item.id === data.id)
            ? Object.assign({}, item, { is_focused: item.id === data.id }) : item);
        break;
    case 'WindowFocusTimestampChanged':
        next.windows = state.windows.map(item => item.id === data.id
            ? Object.assign({}, item, { focus_timestamp: data.focus_timestamp }) : item);
        break;
    case 'WindowUrgencyChanged':
        next.windows = state.windows.map(item => item.id === data.id
            ? Object.assign({}, item, { is_urgent: data.urgent === true }) : item);
        break;
    case 'WindowLayoutsChanged': {
        const changes = new Map();
        for (const change of Array.isArray(data.changes) ? data.changes : [])
            if (Array.isArray(change) && change.length === 2) changes.set(change[0], change[1]);
        next.windows = state.windows.map(item => changes.has(item.id)
            ? Object.assign({}, item, { layout: changes.get(item.id) }) : item);
        break;
    }
    case 'KeyboardLayoutsChanged': {
        const layouts = isObject(data.keyboard_layouts) ? data.keyboard_layouts : {};
        next.layouts = { names: Array.isArray(layouts.names) ? layouts.names.map(String) : [],
            current: Number.isInteger(layouts.current_idx) ? layouts.current_idx : 0 };
        break;
    }
    case 'KeyboardLayoutSwitched':
        next.layouts = { names: state.layouts.names, current: Number.isInteger(data.idx) ? data.idx : 0 };
        break;
    case 'OverviewOpenedOrClosed':
        next.overview = data.is_open === true;
        break;
    case 'CastsChanged': {
        if (!Array.isArray(data.casts)) return { state, outputsStale: false, changed: false };
        const streams = new Map();
        for (const cast of data.casts) {
            const entry = castEntry(cast);
            // An unreadable snapshot must not turn off protection for a known active stream.
            if (!entry) return { state, outputsStale: false, changed: false };
            streams.set(entry.id, entry);
        }
        next.castStreams = Array.from(streams.values());
        next.casts = activeCasts(next.castStreams);
        break;
    }
    case 'CastStartedOrChanged': {
        const entry = castEntry(data.cast);
        if (!entry) return { state, outputsStale: false, changed: false };
        next.castStreams = state.castStreams.filter(item => item.id !== entry.id).concat([entry]);
        next.casts = activeCasts(next.castStreams);
        break;
    }
    case 'CastStopped':
        if (!Number.isSafeInteger(data.stream_id) || data.stream_id < 0
            || !state.castStreams.some(item => item.id === data.stream_id))
            return { state, outputsStale: false, changed: false };
        next.castStreams = state.castStreams.filter(item => item.id !== data.stream_id);
        next.casts = activeCasts(next.castStreams);
        break;
    case 'ConfigLoaded':
        outputsStale = true;
        break;
    default:
        return { state, outputsStale: false, changed: false };
    }
    return { state: next, outputsStale, changed: true, retiredWindows };
}

// `niri msg --json outputs`: an object keyed by connector. A display that is switched off has no
// `logical` part and is left out.
export function parseOutputs(text) {
    let raw = text;
    if (typeof text === 'string') {
        try { raw = JSON.parse(text); } catch (error) { return null; }
    }
    if (!isObject(raw)) return null;
    const outputs = [];
    for (const name of Object.keys(raw).sort()) {
        const output = raw[name];
        if (!isObject(output)) return null;
        if (output.logical === null) continue; // Connected but disabled.
        const logical = output.logical;
        if (!isObject(logical) || !Number.isFinite(logical.width) || !Number.isFinite(logical.height))
            return null;
        outputs.push({ name, x: Number(logical.x) || 0, y: Number(logical.y) || 0, width: logical.width,
            height: logical.height, scale: Number(logical.scale) || 1, transform: logical.transform,
            vrr: output.vrr_enabled === true });
    }
    return outputs;
}

function seconds(timestamp) {
    return isObject(timestamp) ? (Number(timestamp.secs) || 0) + (Number(timestamp.nanos) || 0) / 1e9 : 0;
}

const stripGap = 16;

// Niri scrolls windows on an endless strip and does not say where each one is on screen. The Board
// needs a picture of a workspace, so the columns are laid side by side in their order, and a strip
// wider than the screen is drawn smaller so that every window still shows.
function stripGeometry(windows, output) {
    const columns = new Map();
    for (const window of windows) {
        const layout = isObject(window.layout) ? window.layout : {};
        const position = Array.isArray(layout.pos_in_scrolling_layout) ? layout.pos_in_scrolling_layout : null;
        if (window.is_floating || !position) continue;
        const column = Number(position[0]) || 1;
        if (!columns.has(column)) columns.set(column, []);
        columns.get(column).push({ window, row: Number(position[1]) || 1,
            size: Array.isArray(layout.tile_size) ? layout.tile_size : [0, 0] });
    }
    const order = Array.from(columns.keys()).sort((a, b) => a - b);
    const placed = new Map();
    let x = stripGap;
    let tallest = 0;
    for (const column of order) {
        const tiles = columns.get(column).sort((a, b) => a.row - b.row);
        const width = tiles.reduce((most, tile) => Math.max(most, Number(tile.size[0]) || 0), 0);
        let y = stripGap;
        for (const tile of tiles) {
            const height = Number(tile.size[1]) || 0;
            placed.set(tile.window.id, { x, y, width: Number(tile.size[0]) || width, height });
            y += height + stripGap;
        }
        tallest = Math.max(tallest, y);
        x += width + stripGap;
    }
    const factor = Math.min(1, output.width > 0 && x > 0 ? output.width / x : 1,
        output.height > 0 && tallest > 0 ? output.height / tallest : 1);
    const result = new Map();
    placed.forEach((box, id) => {
        result.set(id, { x: output.x + box.x * factor, y: output.y + box.y * factor,
            width: box.width * factor, height: box.height * factor });
    });
    return result;
}

export function rows(state) {
    const outputs = Array.isArray(state.outputs) ? state.outputs : [];
    const outputIndex = new Map();
    outputs.forEach((output, index) => { outputIndex.set(output.name, index); });
    const focusedWorkspace = state.workspaces.find(item => item.is_focused);
    const workspaces = state.workspaces.filter(item => outputIndex.has(item.output)).map(item => {
        const id = workspaceNumber(outputIndex.get(item.output), item.idx);
        return { key: 'niri:' + item.id, id, name: typeof item.name === 'string' && item.name ? item.name : String(item.idx),
            output: item.output, active: item.is_active === true, focused: item.is_focused === true,
            ref: { id: item.id, idx: item.idx, name: item.name || '', output: item.output } };
    });
    const byWorkspace = new Map();
    for (const window of state.windows) {
        if (!byWorkspace.has(window.workspace_id)) byWorkspace.set(window.workspace_id, []);
        byWorkspace.get(window.workspace_id).push(window);
    }
    const windows = [];
    for (const workspace of state.workspaces) {
        const output = outputs.find(item => item.name === workspace.output);
        const members = byWorkspace.get(workspace.id) || [];
        if (!output || !members.length) continue;
        const strip = stripGeometry(members, output);
        for (const window of members) {
            const layout = isObject(window.layout) ? window.layout : {};
            const size = Array.isArray(layout.window_size) ? layout.window_size : [0, 0];
            const width = Number(size[0]) || 0;
            const height = Number(size[1]) || 0;
            const fullscreen = width >= output.width && height >= output.height && output.width > 0;
            let box = strip.get(window.id);
            if (!box || fullscreen) {
                const view = Array.isArray(layout.tile_pos_in_workspace_view) ? layout.tile_pos_in_workspace_view : null;
                box = { x: output.x + (view && !fullscreen ? Number(view[0]) || 0 : Math.max(0, (output.width - width) / 2)),
                    y: output.y + (view && !fullscreen ? Number(view[1]) || 0 : Math.max(0, (output.height - height) / 2)),
                    width, height };
            }
            windows.push({ id: window.id, title: typeof window.title === 'string' ? window.title : '',
                appId: typeof window.app_id === 'string' ? window.app_id : '',
                pid: Number.isInteger(window.pid) ? window.pid : -1, workspace: 'niri:' + workspace.id,
                x: box.x, y: box.y, width: box.width, height: box.height, floating: window.is_floating === true,
                fullscreen, focused: window.is_focused === true, hidden: false,
                focusOrder: seconds(window.focus_timestamp) });
        }
    }
    return { outputs: outputs.map(output => Object.assign({}, output, {
        focused: !!focusedWorkspace && focusedWorkspace.output === output.name })), workspaces, windows };
}

function action() {
    return ['niri', 'msg', 'action'].concat(Array.prototype.slice.call(arguments).map(String));
}

// Every command below is a list of argument lists, run one after another.

export function focusWindowCommands(address) {
    const id = idForAddress(address);
    return id >= 0 ? [action('focus-window', '--id', id)] : [];
}

// `workspace` is a workspace of the model (its `ref` came from rows()); a bare number is taken as
// a position on the focused output.
export function focusWorkspaceCommands(workspace) {
    const ref = workspace && isObject(workspace.ref) ? workspace.ref : null;
    if (ref) return [action('focus-monitor', ref.output), action('focus-workspace', ref.name || ref.idx)];
    const index = Number(workspace);
    return Number.isInteger(index) && index > 0 ? [action('focus-workspace', index % 100 || index)] : [];
}

export function moveWindowCommands(address, workspace) {
    const id = idForAddress(address);
    if (id < 0) return [];
    const ref = workspace && isObject(workspace.ref) ? workspace.ref : null;
    if (ref) return [action('move-window-to-monitor', '--id', id, ref.output),
        action('move-window-to-workspace', '--window-id', id, '--focus', 'false', ref.name || ref.idx)];
    const index = Number(workspace);
    return Number.isInteger(index) && index > 0
        ? [action('move-window-to-workspace', '--window-id', id, '--focus', 'false', index % 100 || index)] : [];
}

// The bar's app menu (logic/app-menu.mjs): { kind: 'float' | 'close' | 'move' | 'fullscreen' }.
export function windowActionCommands(request, address) {
    const id = idForAddress(address);
    if (id < 0 || !isObject(request)) return [];
    switch (request.kind) {
    case 'float':
        return [action(request.on ? 'move-window-to-floating' : 'move-window-to-tiling', '--id', id)];
    case 'close':
        return [action('close-window', '--id', id)];
    case 'fullscreen':
        return [action('fullscreen-window', '--id', id)];
    case 'move':
        return /^\d{1,4}$/.test(String(request.workspace)) ? moveWindowCommands(address, Number(request.workspace)) : [];
    default:
        return [];
    }
}

export function keyboardLayoutCommands(index) {
    return [action('switch-layout', Number.isInteger(index) && index >= 0 ? index : 'next')];
}
