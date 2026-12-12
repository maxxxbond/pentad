import { isRecognizedGameClass } from './game-identification.mjs';
import { isPlayWorkspace, PLAY_SPACE_START } from './game-mode.mjs';

export function overviewWindowIds(clients) {
    return [...new Set(clients.map(client => client.instanceId).filter(id => typeof id === 'string' && id))];
}

export function workspaceGame(workspace, clients) {
    const game = (clients || []).find(client => !client.pinned
        && (isRecognizedGameClass(client.appClass) || isRecognizedGameClass(client.appId)));
    if (!game && !workspace?.game) return null;
    return { title: String(game?.title || workspace?.displayName || game?.appClass || 'Game'),
        instanceId: game?.instanceId || '' };
}

export function isGameWindow(client) {
    return !!client && (isRecognizedGameClass(client.appClass) || isRecognizedGameClass(client.appId));
}

// A workspace belongs to Play when a game owns it: nothing but games on it, or a game on it is
// fullscreen. A windowed game beside other windows leaves the workspace an ordinary one.
export function isPlaySpace(workspace, clients) {
    if (workspace?.game || (workspace && !workspace.special && isPlayWorkspace(workspace.id))) return true;
    const windows = (clients || []).filter(client => !client.pinned);
    const games = windows.filter(isGameWindow);
    return games.length > 0 && (games.length === windows.length || games.some(client => !!client.fullscreen));
}

// What the board shows: the workspaces that hold a window or are on screen (`activeIds`), numbered
// ones in order and named ones after them, with the Play spaces apart. `newId` is the lowest free
// number, where the new-workspace button leads; `newPlayId` the lowest free Play space (9000 up).
export function boardSpaces(workspaces, clients, activeIds = []) {
    const known = new Map((workspaces || []).map(workspace => [String(workspace.id), workspace]));
    const numeric = id => /^[1-9]\d{0,9}$/.test(id) && Number(id) <= 2147483647;
    const shown = new Set();
    const windows = new Map();
    for (const client of clients || []) {
        if (client.pinned) continue;
        const id = String(client.workspaceId ?? '');
        if (!numeric(id) && !known.has(id)) continue;
        shown.add(id);
        windows.set(id, (windows.get(id) || []).concat([client]));
    }
    for (const id of activeIds || []) if (numeric(String(id)) || known.has(String(id))) shown.add(String(id));
    for (const [id, workspace] of known) if (workspace.active === true || workspace.game) shown.add(id);
    const order = [...shown].filter(numeric).sort((a, b) => Number(a) - Number(b))
        .concat([...known.keys()].filter(id => shown.has(id) && !numeric(id)));
    const spaces = [], games = [];
    for (const id of order) (isPlaySpace(known.get(id), windows.get(id)) ? games : spaces).push(id);
    let newId = 1;
    while (shown.has(String(newId)) || known.has(String(newId))) newId++;
    let newPlayId = PLAY_SPACE_START;
    while (shown.has(String(newPlayId)) || known.has(String(newPlayId))) newPlayId++;
    return { spaces, games, newId: String(newId), newPlayId: String(newPlayId) };
}

export function overviewWorkspaceIds(pageIds, workspaces, clients) {
    const ids = pageIds.map(String);
    for (const workspace of workspaces) {
        const id = String(workspace.id);
        const windows = clients.filter(client => String(client.workspaceId) === id);
        if ((!/^[1-9]\d*$/.test(id) || workspaceGame(workspace, windows)) && !ids.includes(id)) ids.push(id);
    }
    return ids;
}

export function overviewCaptureIds(clients, sceneId, workspaceIds, selectedId, dragId, limit = 20) {
    const candidates = clients.filter(client => !client.pinned && client.instanceId);
    const result = [];
    const add = client => {
        if (client && result.length < limit && !result.includes(client.instanceId)) result.push(client.instanceId);
    };
    add(candidates.find(client => client.instanceId === dragId));
    add(candidates.find(client => client.instanceId === selectedId));
    for (const id of workspaceIds) add(candidates.find(client => String(client.workspaceId) === String(id)));
    for (const client of candidates) if (String(client.workspaceId) === String(sceneId)) add(client);
    for (const client of candidates) if (workspaceIds.includes(String(client.workspaceId))) add(client);
    return result;
}

export function retainCaptureIds(requested, retained, alive, limit = 20) {
    return [...new Set(requested.concat(retained))].filter(id => alive.includes(id)).slice(0, limit);
}
