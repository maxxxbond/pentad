// Sway (and i3-compatible IPC): `swaymsg -t get_tree` as rows for logic/compositor.mjs, and the
// swaymsg commands for what the shell asks of it.
import { idForAddress } from './compositor.mjs';

export const TREE_COMMAND = Object.freeze(['swaymsg', '-r', '-t', 'get_tree']);
export const SUBSCRIBE_COMMAND = Object.freeze(['swaymsg', '-m', '-r', '-t', 'subscribe',
    '["window","workspace","output"]']);

function isObject(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function children(node) {
    return (Array.isArray(node.nodes) ? node.nodes : []).concat(Array.isArray(node.floating_nodes) ? node.floating_nodes : [])
        .filter(isObject);
}

function sortByFocus(list, order) {
    return list.slice().sort((a, b) => {
        const left = order.indexOf(a.id);
        const right = order.indexOf(b.id);
        return (left < 0 ? order.length : left) - (right < 0 ? order.length : right);
    });
}

// Children in the order Sway would give them the focus: the `focus` list first, the rest after.
function byFocus(node) {
    const list = children(node);
    const order = Array.isArray(node.focus) ? node.focus : [];
    if (list.length < 2) return list;
    // Small groups are cheaper to sort than to index. A complete focus
    // permutation has no equal-priority children, so its order is independent
    // of the JS engine's sort behavior. Keep the comparator for other trees.
    if (list.length < 128 || order.length < 128) return sortByFocus(list, order);
    const childrenById = new Map(), ranked = [];
    for (const child of list) {
        if (!Number.isSafeInteger(child.id) || childrenById.has(child.id)) return sortByFocus(list, order);
        childrenById.set(child.id, child);
    }
    for (const id of order) {
        if (!Number.isSafeInteger(id)) return sortByFocus(list, order);
        const child = childrenById.get(id);
        if (!child) continue;
        ranked.push(child);
        childrenById.delete(id);
    }
    // Unlisted siblings have equal priority. Preserve the running engine's
    // existing comparator rather than assuming a stable sort for malformed IPC.
    return childrenById.size ? sortByFocus(list, order) : ranked;
}

function isWindow(node) {
    return (node.type === 'con' || node.type === 'floating_con') && children(node).length === 0
        && (typeof node.pid === 'number' || node.app_id || isObject(node.window_properties));
}

export function rows(tree) {
    let root = tree;
    if (typeof tree === 'string') {
        try { root = JSON.parse(tree); } catch (error) { return null; }
    }
    if (!isObject(root)) return null;
    const outputs = [];
    const workspaces = [];
    const windows = [];
    let order = 0;
    const rank = new Map();
    // Walk in focus order first, so that every window knows how recently it had the focus.
    (function visit(node) {
        if (isWindow(node)) rank.set(node.id, order++);
        byFocus(node).forEach(visit);
    })(root);

    for (const output of children(root)) {
        if (output.type !== 'output' || String(output.name).indexOf('__') === 0 || output.active === false) continue;
        const rect = isObject(output.rect) ? output.rect : {};
        outputs.push({ name: String(output.name), x: Number(rect.x) || 0, y: Number(rect.y) || 0,
            width: Number(rect.width) || 0, height: Number(rect.height) || 0, scale: Number(output.scale) || 1,
            transform: output.transform, focused: output.focused === true });
        const shown = typeof output.current_workspace === 'string' ? output.current_workspace : '';
        for (const workspace of children(output)) {
            if (workspace.type !== 'workspace') continue;
            const name = String(workspace.name);
            const number = Number.isInteger(workspace.num) && workspace.num > 0 ? workspace.num : -1;
            const key = 'sway:' + name;
            let holdsFocus = workspace.focused === true;
            const members = [];
            (function collect(node, floating) {
                for (const child of children(node)) {
                    const floats = floating || child.type === 'floating_con'
                        || (Array.isArray(node.floating_nodes) && node.floating_nodes.indexOf(child) >= 0);
                    if (isWindow(child)) members.push({ node: child, floating: floats });
                    else collect(child, floats);
                }
            })(workspace, false);
            for (const member of members) {
                const node = member.node;
                const box = isObject(node.rect) ? node.rect : {};
                const properties = isObject(node.window_properties) ? node.window_properties : {};
                if (node.focused === true) holdsFocus = true;
                windows.push({ id: node.id, title: typeof node.name === 'string' ? node.name : '',
                    appId: typeof node.app_id === 'string' && node.app_id ? node.app_id : String(properties.class || ''),
                    pid: Number.isInteger(node.pid) ? node.pid : -1, workspace: key,
                    x: Number(box.x) || 0, y: Number(box.y) || 0, width: Number(box.width) || 0,
                    height: Number(box.height) || 0, floating: member.floating,
                    fullscreen: Number(node.fullscreen_mode) >= 1, focused: node.focused === true, hidden: false,
                    focusOrder: rank.has(node.id) ? -rank.get(node.id) : -order });
            }
            workspaces.push({ key, id: number, name, output: String(output.name), active: name === shown,
                focused: holdsFocus && output.focused !== false, ref: { name, number } });
        }
    }
    // Only one workspace has the focus; without a focused window it is the shown one of the focused output.
    const withFocus = workspaces.filter(item => item.focused);
    if (withFocus.length !== 1) {
        const focusedOutput = outputs.find(item => item.focused) || outputs[0];
        workspaces.forEach(item => {
            item.focused = !!focusedOutput && item.output === focusedOutput.name && item.active;
        });
    }
    const focusedWorkspace = workspaces.find(item => item.focused);
    if (focusedWorkspace) outputs.forEach(item => { item.focused = item.name === focusedWorkspace.output; });
    return { outputs, workspaces, windows };
}

function quote(name) {
    return '"' + String(name).replace(/[\\"]/g, '\\$&') + '"';
}

function workspaceTarget(workspace) {
    const ref = workspace && isObject(workspace.ref) ? workspace.ref : null;
    if (ref) return ref.number > 0 && String(ref.number) === ref.name ? 'number ' + ref.number : quote(ref.name);
    const number = Number(workspace);
    if (Number.isInteger(number) && number > 0) return 'number ' + number;
    const name = String(workspace === undefined || workspace === null ? '' : workspace);
    return name && !/[\0\r\n]/.test(name) ? quote(name) : '';
}

function run(command) {
    return ['swaymsg', '--', command];
}

function criteria(address) {
    const id = idForAddress(address);
    return id >= 0 ? '[con_id=' + id + '] ' : '';
}

export function focusWindowCommands(address) {
    const target = criteria(address);
    return target ? [run(target + 'focus')] : [];
}

export function focusWorkspaceCommands(workspace) {
    const target = workspaceTarget(workspace);
    return target ? [run('workspace ' + target)] : [];
}

export function moveWindowCommands(address, workspace) {
    const target = criteria(address);
    const destination = workspaceTarget(workspace);
    return target && destination ? [run(target + 'move container to workspace ' + destination)] : [];
}

export function windowActionCommands(request, address) {
    const target = criteria(address);
    if (!target || !isObject(request)) return [];
    switch (request.kind) {
    case 'float':
        return [run(target + 'floating ' + (request.on ? 'enable' : 'disable'))];
    case 'pin':
        return [run(target + 'sticky ' + (request.on ? 'enable' : 'disable'))];
    case 'close':
        return [run(target + 'kill')];
    case 'fullscreen':
        return [run(target + 'fullscreen toggle')];
    case 'move':
        return /^\d{1,4}$/.test(String(request.workspace)) ? moveWindowCommands(address, Number(request.workspace)) : [];
    default:
        return [];
    }
}

export function keyboardLayoutCommands(index) {
    return [run('input type:keyboard xkb_switch_layout ' + (Number.isInteger(index) && index >= 0 ? index : 'next'))];
}
