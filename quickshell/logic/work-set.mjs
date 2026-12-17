// Explicit Board work sets contain desktop IDs and workspace IDs, never process arguments.
import { appWindows } from './spotlight-apps.mjs';

export const MAX_WORK_SET = 16;
const idPattern = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,176}\.desktop$/;

function workspaceId(value) {
    const id = String(value ?? '');
    if (!/^[1-9][0-9]{0,9}$/.test(id) || Number(id) > 2147483647) return '';
    return id;
}

export function cleanWorkSet(value) {
    if (!Array.isArray(value)) return [];
    const seen = new Set(), clean = [];
    for (const item of value.slice(0, MAX_WORK_SET)) {
        const id = item?.desktopId;
        const workspace = workspaceId(item?.workspace);
        if (typeof id !== 'string' || !idPattern.test(id) || !workspace || seen.has(id)) continue;
        seen.add(id);
        clean.push({ desktopId: id, workspace });
    }
    return clean;
}

// Overview clients normalize the names differently than Spotlight's native rows.
function appWindowsFor(app, clients, apps, includeHidden = false) {
    const byAddress = new Map(clients.filter(c => c && c.mapped !== false && (includeHidden || !c.hidden))
        .map(c => [c.address, c]));
    const matching = appWindows(app, Array.from(byAddress.values()).map((c, i) => ({
        address: c.address, class: c.appClass || c.class || c.appId,
        initialClass: c.initialClass || c.appId, focusHistoryID: i,
    })), apps);
    return matching.map(c => byAddress.get(c.address)).filter(Boolean);
}

export function captureWorkSet(clients, apps) {
    if (!Array.isArray(clients) || !Array.isArray(apps)) return [];
    const eligible = clients.filter(c => c && !c.pinned && workspaceId(c.workspaceId));
    const captured = new Set();
    const result = [];
    const choicesByAddress = new Map();
    for (const app of apps) {
        if (!idPattern.test(app?.id || '')) continue;
        for (const client of appWindowsFor(app, eligible, apps)) {
            const choices = choicesByAddress.get(client.address) || [];
            choices.push(app);
            choicesByAddress.set(client.address, choices);
        }
    }
    for (const client of eligible) {
        const options = choicesByAddress.get(client.address) || [];
        if (options.length !== 1 || captured.has(options[0].id)) continue;
        const id = options[0].id;
        captured.add(id);
        result.push({ desktopId: id, workspace: client.workspaceId });
        if (result.length >= MAX_WORK_SET) break;
    }
    return cleanWorkSet(result);
}

export function planWorkSet(entries, clients, apps) {
    const launch = [], missing = [];
    let focus = null;
    const matched = new Set();
    for (const item of cleanWorkSet(entries)) {
        const app = apps.find(a => a.id === item.desktopId);
        if (!app) { missing.push(item.desktopId); continue; }
        const windows = appWindowsFor(app, clients, apps, true);
        if (windows.length) {
            const window = windows.find(c => !c.hidden && c.instanceId && !matched.has(c.instanceId));
            if (window) {
                matched.add(window.instanceId);
                if (!focus) focus = { address: window.address, instanceId: window.instanceId };
            }
            continue;
        }
        launch.push({ app, workspace: item.workspace });
    }
    return { launch, missing, focus };
}

// Existing windows are never moved. An ambiguous member or overlapping identity is skipped.
export function matchWorkSet(pending, clients, apps, baseline, now) {
    const moves = [], keep = [], claimed = new Set(baseline);
    const fresh = clients.filter(c => c?.instanceId && !baseline.includes(c.instanceId) && !c.pinned
        && workspaceId(c.workspaceId));
    const candidates = pending.filter(item => item.until > now)
        .map(item => ({ item, windows: appWindowsFor(item.app, fresh, apps) }));
    for (const entry of candidates) {
        const { item, windows } = entry;
        if (windows.length !== 1 || claimed.has(windows[0].instanceId) ||
            candidates.filter(c => c.windows.some(w => w.instanceId === windows[0].instanceId)).length !== 1) {
            keep.push(item);
            continue;
        }
        const window = windows[0];
        claimed.add(window.instanceId);
        if (String(window.workspaceId) !== item.workspace)
            moves.push({ ref: { address: window.address, instanceId: window.instanceId }, workspace: item.workspace });
    }
    return { moves, keep, claimed: Array.from(claimed) };
}
