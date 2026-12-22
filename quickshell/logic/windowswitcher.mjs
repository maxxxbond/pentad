export function instanceId(client) {
    return typeof client.instanceId === 'string' ? client.instanceId : client.address;
}

export function applicationId(client) {
    return client.appId?.trim() || (client.appClass || '').trim().toLocaleLowerCase();
}

// Count only known identities. Unrelated windows with no app metadata must not become one app.
export function switcherAppCounts(candidates) {
    const counts = new Map();
    for (const client of candidates || []) {
        const key = applicationId(client);
        if (key) counts.set(key, (counts.get(key) || 0) + 1);
    }
    return counts;
}

function inScope(client, snapshot, scope) {
    if (scope === 'all') return true;
    const output = snapshot.desktop.outputs.find(item => item.id === snapshot.desktop.focusedOutputId);
    if (client.pinned) return client.monitorId === output?.name;
    const activeId = output?.activeWorkspaceId;
    const workspace = snapshot.desktop.workspaces.find(item => item.id === activeId && !item.special);
    return client.workspaceId === (workspace?.id ?? activeId);
}

function eligibleClient(client, snapshot) {
    if (!client.mapped || (client.hidden && !client.pinned)) return false;
    if (client.pinned) return true;
    const workspace = snapshot.desktop.workspaces.find(item => String(item.id) === String(client.workspaceId));
    const special = workspace ? workspace.special
        : String(client.workspaceId).startsWith('special:') || Number(client.workspaceId) < 0;
    if (!special) return true;
    if (!workspace) return false;
    return workspace.active === true || snapshot.desktop.outputs.some(output =>
        String(output.activeWorkspaceId) === String(workspace.id));
}

export function switcherCandidates({ snapshot, mru, scope, mode, anchor }) {
    const byInstance = new Map(snapshot.clients.map(client => [instanceId(client), client]));
    const seen = new Set();
    const anchorApp = anchor ? applicationId(anchor) : '';
    const candidates = [];
    for (const id of [...mru, ...snapshot.clients.map(instanceId)]) {
        if (seen.has(id)) continue;
        seen.add(id);
        const client = byInstance.get(id);
        if (!client || !eligibleClient(client, snapshot)) continue;
        if (!inScope(client, snapshot, scope)) continue;
        if (mode === 'application' && (!anchorApp || applicationId(client) !== anchorApp)) continue;
        candidates.push(client);
    }
    return candidates;
}

export function beginSwitcherSession(options) {
    const anchor = options.snapshot.clients.find(client => client.address ===
        (options.anchorAddress ?? options.snapshot.activeAddress)) ?? null;
    const mode = options.mode ?? 'all';
    const scope = options.scope ?? 'all';
    const allCandidates = switcherCandidates({ snapshot: options.snapshot, mru: options.mru, scope, mode: 'all', anchor });
    const anchorApp = anchor ? applicationId(anchor) : '';
    const candidates = mode === 'application'
        ? allCandidates.filter(client => anchorApp && applicationId(client) === anchorApp)
        : allCandidates;
    const direction = options.direction ?? 1;
    const stops = switcherStops({ mode, candidates, openApp: '' });
    let selectedIndex = anchor ? stops.indexOf(instanceId(anchor)) : -1;
    if (selectedIndex < 0 && stops.length) selectedIndex = direction === 1 ? 0 : stops.length - 1;
    else if (options.advance !== false && stops.length)
        selectedIndex = (selectedIndex + direction + stops.length) % stops.length;
    return {
        id: options.id, mode, scope,
        anchor: anchor ? { address: anchor.address, instanceId: instanceId(anchor) } : null,
        anchorApp, allCandidates, candidates, openApp: '',
        selectedInstanceId: selectedIndex < 0 ? null : stops[selectedIndex], direction,
    };
}

export function changeSwitcherMode(session, mode) {
    if (mode !== 'all' && mode !== 'application') return session;
    if (session.mode === mode) return session;
    const allCandidates = session.allCandidates || session.candidates;
    const anchorApp = session.anchorApp || '';
    const candidates = mode === 'application'
        ? allCandidates.filter(client => anchorApp && applicationId(client) === anchorApp)
        : allCandidates;
    let selected = session.selectedInstanceId;
    if (!candidates.some(client => instanceId(client) === selected)) {
        selected = candidates.some(client => instanceId(client) === session.anchor?.instanceId)
            ? session.anchor.instanceId : (candidates[0] ? instanceId(candidates[0]) : null);
    }
    return settleOnStop(Object.assign({}, session, { mode, candidates, openApp: '', selectedInstanceId: selected }));
}

export function stepSwitcherSession(session, direction) {
    const stops = switcherStops(session);
    if (!stops.length) return Object.assign({}, session, { selectedInstanceId: null, direction });
    const index = stops.indexOf(stopFor(session, session.selectedInstanceId));
    const start = index < 0 ? (direction === 1 ? -1 : 0) : index;
    const selectedIndex = (start + direction + stops.length) % stops.length;
    return Object.assign({}, session, { selectedInstanceId: stops[selectedIndex], direction });
}

// Alt+Tab shows the newest windows one by one and folds the rest into one stack per app, so a
// dozen browser windows take one place. The order stays most recent first throughout.
export const RECENT_WINDOWS = 4;

export function switcherGroups(candidates, options = {}) {
    const count = Number.isInteger(options.recentCount) && options.recentCount >= 0 ? options.recentCount : RECENT_WINDOWS;
    const list = Array.from(candidates || []);
    const recent = list.slice(0, count);
    const stacks = [];
    const byApp = new Map();
    for (const client of list.slice(count)) {
        // A window without an app id is never folded with another one.
        const app = applicationId(client) || 'window:' + instanceId(client);
        let stack = byApp.get(app);
        if (!stack) {
            stack = { app, windows: [] };
            byApp.set(app, stack);
            stacks.push(stack);
        }
        stack.windows.push(client);
    }
    return { recent, stacks };
}

// The places Tab stops at: each recent window, then each stack at its newest window; an open
// stack lets Tab stop at every one of its windows. Alt+` lists one app, so it never folds.
export function switcherStops(session) {
    if (!session) return [];
    if (session.mode === 'application') return (session.candidates || []).map(instanceId);
    const { recent, stacks } = switcherGroups(session.candidates);
    const stops = recent.map(instanceId);
    for (const stack of stacks) {
        if (stack.app === session.openApp) stops.push(...stack.windows.map(instanceId));
        else stops.push(instanceId(stack.windows[0]));
    }
    return stops;
}

// The stack holding a window, while the switcher shows stacks.
export function switcherStackOf(session, id) {
    if (!session || session.mode === 'application' || !id) return null;
    return switcherGroups(session.candidates).stacks.find(stack => stack.windows.some(client => instanceId(client) === id)) || null;
}

// A window folded inside a closed stack is reached through the stack's front.
function stopFor(session, id) {
    const stack = switcherStackOf(session, id);
    return stack && stack.app !== session.openApp ? instanceId(stack.windows[0]) : id;
}

function settleOnStop(session) {
    const openApp = session.openApp && switcherGroups(session.candidates).stacks
        .some(stack => stack.app === session.openApp && stack.windows.length > 1) ? session.openApp : '';
    const settled = openApp === session.openApp ? session : Object.assign({}, session, { openApp });
    const selected = stopFor(settled, settled.selectedInstanceId);
    return selected === settled.selectedInstanceId ? settled : Object.assign({}, settled, { selectedInstanceId: selected });
}

// ↓ opens the selected stack in place, its newest window still selected; ↑ folds it again.
export function openSwitcherStack(session) {
    const stack = switcherStackOf(session, session?.selectedInstanceId);
    if (!stack || stack.windows.length < 2 || stack.app === session.openApp) return session;
    return Object.assign({}, session, { openApp: stack.app });
}

export function foldSwitcherStack(session) {
    if (!session || !session.openApp) return session;
    const stack = switcherGroups(session.candidates).stacks.find(item => item.app === session.openApp);
    const inside = stack && stack.windows.some(client => instanceId(client) === session.selectedInstanceId);
    return Object.assign({}, session, { openApp: '',
        selectedInstanceId: inside ? instanceId(stack.windows[0]) : session.selectedInstanceId });
}

export function reconcileSwitcherSession(session, snapshot) {
    const live = new Map(snapshot.clients.map(client => [instanceId(client), client]));
    const allCandidates = [];
    for (const client of session.allCandidates || session.candidates) {
        const next = live.get(instanceId(client));
        if (next && eligibleClient(next, snapshot)) allCandidates.push(next);
    }
    const candidates = session.mode === 'application'
        ? allCandidates.filter(client => session.anchorApp && applicationId(client) === session.anchorApp)
        : allCandidates;
    let selected = session.selectedInstanceId;
    if (!candidates.some(client => instanceId(client) === selected)) {
        const oldIndex = Math.max(0, session.candidates.findIndex(client => instanceId(client) === selected));
        const next = candidates.length ? candidates[oldIndex % candidates.length] : undefined;
        selected = next ? instanceId(next) : null;
    }
    return settleOnStop(Object.assign({}, session, { allCandidates, candidates, selectedInstanceId: selected }));
}

export function selectedWindow(session) {
    return session.candidates.find(client => instanceId(client) === session.selectedInstanceId) ?? null;
}

// The preview strip. Every window keeps its own proportions at one shared height, so a wide
// editor and a narrow chat read as themselves; the width is clamped so that neither a sliver nor
// an ultrawide window breaks the row.
export function switcherStrip(candidates, options = {}) {
    const height = positive(options.height, 120);
    const minWidth = positive(options.minWidth, 96);
    const maxWidth = Math.max(minWidth, positive(options.maxWidth, 240));
    const gap = Number.isFinite(options.gap) && options.gap >= 0 ? options.gap : 8;
    const padding = Number.isFinite(options.padding) && options.padding >= 0 ? options.padding : 8;
    const items = [];
    let x = 0;
    for (const client of candidates || []) {
        const slot = slotFor(client, height, minWidth, maxWidth, padding);
        items.push(Object.assign({ x }, slot));
        x += slot.width + gap;
    }
    return { items, height, padding, gap, contentWidth: Math.max(0, x - gap) };
}

function slotFor(client, height, minWidth, maxWidth, padding) {
    const aspect = client && client.width > 0 && client.height > 0 ? client.width / client.height : 16 / 10;
    const inner = Math.min(maxWidth, Math.max(minWidth, Math.round(aspect * height)));
    const scale = Math.min(inner / aspect, height) / height;
    const previewHeight = Math.max(1, Math.round(height * scale));
    const previewWidth = Math.max(1, Math.min(inner, Math.round(previewHeight * aspect)));
    // The view keys cards by window lifetime, never by position, caption or recycled address.
    return { instanceId: client ? instanceId(client) : '', client, width: inner + 2 * padding, inner, previewWidth, previewHeight };
}

// The stack row: one card per stack at its newest window; an open stack lays its windows side by
// side on one field `inset` larger than its cards, so the field's corners stay concentric.
export function switcherStackRow(stacks, options = {}) {
    const height = positive(options.height, 72);
    const gap = Number.isFinite(options.gap) && options.gap >= 0 ? options.gap : 8;
    const padding = Number.isFinite(options.padding) && options.padding >= 0 ? options.padding : 8;
    const inset = Number.isFinite(options.inset) && options.inset >= 0 ? options.inset : 4;
    const minWidth = Math.round(height * 0.6), maxWidth = Math.round(height * 2);
    const items = [], groups = [];
    let x = 0;
    for (const stack of stacks || []) {
        const open = stack.app === options.openApp && stack.windows.length > 1;
        if (!open) {
            const client = stack.windows[0];
            // A folded card has to name the app alongside its count even if the picture is portrait.
            // slotFor keeps the original aspect within this wider caption field.
            const minInner = stack.windows.length > 1 ? Math.max(minWidth, positive(options.foldedLabelWidth, minWidth)) : minWidth;
            items.push(Object.assign({ x, app: stack.app, count: stack.windows.length, open: false },
                slotFor(client, height, minInner, Math.max(minInner, maxWidth), padding)));
            x = items[items.length - 1].x + items[items.length - 1].width + gap;
            continue;
        }
        const start = x;
        x += inset;
        stack.windows.forEach((client, index) => {
            const slot = slotFor(client, height, minWidth, maxWidth, padding);
            items.push(Object.assign({ x, app: stack.app, count: 1, open: true }, slot));
            x += slot.width + (index < stack.windows.length - 1 ? inset : 0);
        });
        x += inset;
        groups.push({ app: stack.app, x: start, width: x - start });
        x += gap;
    }
    return { items, groups, height, padding, gap, inset, contentWidth: Math.max(0, x - gap) };
}

// Both rows sized to the screen: the recent row as the strip below, the stack row a little over
// half its height, shrinking on its own when many apps would not fit the width.
export function switcherLayout(session, options = {}) {
    const application = !session || session.mode === 'application';
    const groups = application ? { recent: session?.candidates || [], stacks: [] } : switcherGroups(session.candidates);
    // An explicit no-capture, single-app document strip uses label-sized cells rather than
    // window-shaped empty rectangles. The caller never switches strip geometry on frame arrival.
    const documentWidth = positive(options.documentWidth, 0);
    const recent = documentWidth ? switcherStrip(groups.recent, {
        height: 1, minWidth: documentWidth, maxWidth: documentWidth, padding: options.padding, gap: options.gap,
    }) : fitSwitcherStrip(groups.recent, options);
    const availableWidth = positive(options.availableWidth, Infinity);
    const rowOptions = { gap: options.gap, padding: options.padding, inset: options.inset, foldedLabelWidth: options.foldedLabelWidth, openApp: session?.openApp || '' };
    const tallest = Math.max(48, Math.round(recent.height * 0.55));
    const lowest = Math.min(tallest, 64);
    const at = height => switcherStackRow(groups.stacks, Object.assign({ height }, rowOptions));
    let stacks = at(tallest);
    if (stacks.contentWidth > availableWidth) {
        let low = lowest, high = tallest - 1;
        stacks = at(low);
        while (low < high) {
            const mid = Math.ceil((low + high) / 2);
            const candidate = at(mid);
            if (candidate.contentWidth <= availableWidth) { low = mid; stacks = candidate; } else high = mid - 1;
        }
    }
    if (!groups.stacks.length) stacks = Object.assign({}, stacks, { height: 0 });
    return { recentClients: groups.recent, recent, stacks };
}

// The strip sized to the screen. Pictures start at about a quarter of the screen height, so the
// content of a window can be made out, and shrink together only when the row would not fit the
// screen width. Card widths follow the height:
// a window keeps its shape between 3:5 (a tall chat) and 2:1 (an ultrawide editor).
export function fitSwitcherStrip(candidates, options = {}) {
    const screenHeight = positive(options.screenHeight, 1080);
    // Below about a ninth of the screen a picture stops showing content, so the row scrolls there.
    const minHeight = positive(options.minHeight, Math.max(120, Math.round(screenHeight * 0.11)));
    const chrome = Number.isFinite(options.chrome) && options.chrome >= 0 ? options.chrome : 0;
    const share = positive(options.share, 0.26);
    const cap = positive(options.maxHeight, 380);
    const tallest = Math.max(minHeight, Math.min(cap, Math.round(screenHeight * share), Math.floor(screenHeight - chrome)));
    const availableWidth = positive(options.availableWidth, Infinity);
    const at = height => switcherStrip(candidates, {
        height, minWidth: Math.round(height * 0.6), maxWidth: Math.round(height * 2),
        gap: options.gap, padding: options.padding,
    });
    let strip = at(tallest);
    if (strip.contentWidth <= availableWidth) return strip;
    let low = minHeight, high = tallest - 1;
    strip = at(low);
    while (low < high) {
        const mid = Math.ceil((low + high) / 2);
        const candidate = at(mid);
        if (candidate.contentWidth <= availableWidth) { low = mid; strip = candidate; } else high = mid - 1;
    }
    return strip;
}

function positive(value, fallback) { return Number.isFinite(value) && value > 0 ? value : fallback; }
