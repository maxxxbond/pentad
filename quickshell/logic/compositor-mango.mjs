// MangoWC: `mmsg watch all-monitors` and `mmsg watch all-clients` as rows for logic/compositor.mjs,
// and the `mmsg dispatch …` commands for what the shell asks of it. A tag is shown as a workspace.
import { idForAddress, workspaceNumber } from './compositor.mjs';

export const MONITORS_COMMAND = Object.freeze(['mmsg', 'watch', 'all-monitors']);
export const CLIENTS_COMMAND = Object.freeze(['mmsg', 'watch', 'all-clients']);

function isObject(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function parse(value, key) {
    let data = value;
    if (typeof value === 'string') {
        try { data = JSON.parse(value); } catch (error) { return null; }
    }
    if (Array.isArray(data)) return data.filter(isObject);
    return isObject(data) && Array.isArray(data[key]) ? data[key].filter(isObject) : null;
}

export function parseMonitors(value) { return parse(value, 'monitors'); }
export function parseClients(value) { return parse(value, 'clients'); }

function tagKey(monitor, index) {
    return 'mango:' + monitor + ':' + index;
}

// `focusSerial` maps a client id to the moment the shell last saw it focused; Mango does not say
// which window had the focus before.
export function rows(monitors, clients, focusSerial) {
    const monitorList = Array.isArray(monitors) ? monitors : [];
    const clientList = Array.isArray(clients) ? clients : [];
    const seen = isObject(focusSerial) ? focusSerial : {};
    const outputs = [];
    const workspaces = [];
    monitorList.forEach((monitor, outputIndex) => {
        const name = String(monitor.name || '');
        if (!name) return;
        outputs.push({ name, x: Number(monitor.x) || 0, y: Number(monitor.y) || 0, width: Number(monitor.width) || 0,
            height: Number(monitor.height) || 0, scale: Number(monitor.scale) || 1, transform: monitor.transform,
            focused: monitor.active === true });
        const tags = Array.isArray(monitor.tags) ? monitor.tags.filter(isObject) : [];
        const shown = tags.find(tag => tag.is_active === true);
        for (const tag of tags) {
            const index = Number(tag.index);
            if (!Number.isInteger(index) || index < 1) continue;
            workspaces.push({ key: tagKey(name, index), id: workspaceNumber(outputIndex, index), name: String(index),
                output: name, active: tag === shown, focused: tag === shown && monitor.active === true,
                ref: { output: name, index } });
        }
    });
    const known = new Set(workspaces.map(item => item.key));
    const windows = [];
    for (const client of clientList) {
        const id = Number(client.id);
        const monitor = String(client.monitor || '');
        const tags = Array.isArray(client.tags) ? client.tags.map(Number).filter(tag => Number.isInteger(tag) && tag > 0) : [];
        if (!Number.isSafeInteger(id) || id < 0 || !tags.length) continue;
        // A window shown on several tags belongs to the one on screen, or to its first.
        const visible = tags.find(tag => workspaces.some(item => item.key === tagKey(monitor, tag) && item.active));
        const key = tagKey(monitor, visible || tags[0]);
        if (!known.has(key)) continue;
        windows.push({ id, title: typeof client.title === 'string' ? client.title : '',
            appId: typeof client.appid === 'string' ? client.appid : '',
            pid: Number.isInteger(client.pid) ? client.pid : -1, workspace: key,
            x: Number(client.x) || 0, y: Number(client.y) || 0, width: Number(client.width) || 0,
            height: Number(client.height) || 0, floating: client.is_floating === true,
            fullscreen: client.is_fullscreen === true, focused: client.is_focused === true,
            hidden: client.is_minimized === true || client.is_scratchpad === true,
            focusOrder: Number(seen[id]) || 0 });
    }
    return { outputs, workspaces, windows };
}

function dispatch(call, clientId) {
    const argv = ['mmsg', 'dispatch', call];
    if (clientId !== undefined) argv.push('client,' + clientId);
    return argv;
}

export function focusWindowCommands(address) {
    const id = idForAddress(address);
    return id >= 0 ? [dispatch('focusid', id)] : [];
}

export function focusWorkspaceCommands(workspace) {
    const ref = workspace && isObject(workspace.ref) ? workspace.ref : null;
    if (ref) return [dispatch('focusmon,' + ref.output), dispatch('view,' + ref.index)];
    const index = Number(workspace);
    return Number.isInteger(index) && index > 0 ? [dispatch('view,' + (index % 100 || index))] : [];
}

export function moveWindowCommands(address, workspace) {
    const id = idForAddress(address);
    if (id < 0) return [];
    const ref = workspace && isObject(workspace.ref) ? workspace.ref : null;
    const index = ref ? ref.index : Number(workspace) % 100 || Number(workspace);
    return Number.isInteger(index) && index > 0 ? [dispatch('tagsilent,' + index, id)] : [];
}

// Mango only toggles; `details` is the window's record (lastIpcObject), so a request for the state
// the window already has does nothing.
export function windowActionCommands(request, address, details) {
    const id = idForAddress(address);
    if (id < 0 || !isObject(request)) return [];
    const now = isObject(details) ? details : {};
    switch (request.kind) {
    case 'float':
        return (now.floating === true) === (request.on === true) ? [] : [dispatch('togglefloating', id)];
    case 'close':
        return [dispatch('killclient', id)];
    case 'fullscreen':
        return [dispatch('togglefullscreen', id)];
    case 'move':
        return /^\d{1,4}$/.test(String(request.workspace)) ? moveWindowCommands(address, Number(request.workspace)) : [];
    default:
        return [];
    }
}

export function keyboardLayoutCommands() {
    return [dispatch('switch_keyboard_layout')];
}
