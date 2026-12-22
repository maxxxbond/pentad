import assert from 'node:assert/strict';
import test from 'node:test';
import { beginSwitcherSession, stepSwitcherSession, changeSwitcherMode, reconcileSwitcherSession, selectedWindow }
    from '../../quickshell/logic/windowswitcher.mjs';

const clients = ['a', 'b', 'c'].map((id, index) => ({
    address: '0x' + id, instanceId: id + ':1', workspaceId: index === 1 ? '2' : '1',
    monitorId: 'DP-1', title: id, appClass: index === 1 ? 'browser' : 'editor',
    mapped: true, hidden: false, pinned: false,
}));
function snapshot(windows = clients) {
    return { clients: windows, activeAddress: '0xa', desktop: {
        focusedOutputId: '0', outputs: [
            { id: '0', name: 'DP-1', activeWorkspaceId: '1' },
            { id: '1', name: 'HDMI-A-1', activeWorkspaceId: '2' },
        ], workspaces: [{ id: '1', special: false }, { id: '2', special: false }],
    } };
}
function begin(options = {}) {
    return beginSwitcherSession({ id: 1, snapshot: snapshot(), mru: ['a:1', 'b:1', 'c:1'], ...options });
}

test('switcher preserves frozen MRU order, reverse cycling and wraparound', () => {
    const session = begin({ mru: ['gone:1', 'a:1', 'c:1', 'a:1', 'b:1'] });
    assert.deepEqual(session.candidates.map(item => item.address), ['0xa', '0xc', '0xb']);
    assert.equal(selectedWindow(session).address, '0xc');
    assert.equal(selectedWindow(stepSwitcherSession(session, -1)).address, '0xa');
    assert.equal(selectedWindow(stepSwitcherSession(stepSwitcherSession(session, 1), 1)).address, '0xa');
    assert.equal(selectedWindow(begin({ direction: -1 })).address, '0xc');
});

test('switcher anchors application filtering and handles absent anchors and empty desktops', () => {
    assert.deepEqual(begin({ mode: 'application' }).candidates.map(item => item.address), ['0xa', '0xc']);
    assert.equal(selectedWindow(begin({ advance: false })).address, '0xa');
    const noAnchor = { ...snapshot(), activeAddress: null };
    assert.equal(selectedWindow(begin({ snapshot: noAnchor })).address, '0xa');
    assert.equal(selectedWindow(begin({ snapshot: noAnchor, direction: -1 })).address, '0xc');
    assert.equal(selectedWindow(begin({ snapshot: noAnchor, mode: 'application' })), null);
    const empty = begin({ snapshot: snapshot([]) });
    assert.equal(selectedWindow(stepSwitcherSession(empty, 1)), null);
});

test('workspace scope includes pinned windows only on the focused output and excludes hidden windows', () => {
    const windows = clients.concat([
        { ...clients[1], address: '0xd', instanceId: 'd:1', hidden: true, pinned: true },
        { ...clients[1], address: '0xe', instanceId: 'e:1', hidden: true, pinned: true, monitorId: 'HDMI-A-1' },
        { ...clients[0], address: '0xf', instanceId: 'f:1', hidden: true },
        { ...clients[0], address: '0xg', instanceId: 'g:1', mapped: false },
    ]);
    assert.deepEqual(begin({ snapshot: snapshot(windows), scope: 'workspace' }).candidates
        .map(item => item.address), ['0xa', '0xc', '0xd']);
});

test('closing selected window preserves order and never substitutes a recycled address', () => {
    const session = begin();
    const recycled = { ...clients[1], instanceId: 'b:2' };
    const newcomer = { ...clients[0], address: '0xd', instanceId: 'd:1' };
    const next = reconcileSwitcherSession(session, snapshot([clients[0], recycled, clients[2], newcomer]));
    assert.deepEqual(next.candidates.map(item => item.instanceId), ['a:1', 'c:1']);
    assert.equal(selectedWindow(next).address, '0xc');
    assert.equal(selectedWindow(reconcileSwitcherSession(next, snapshot([]))), null);
});

test('mode changes retain the original app and frozen all-window order', () => {
    const terminal = { ...clients[0], appClass: 'terminal' };
    const browser = { ...clients[1], appClass: 'browser' };
    const secondTerminal = { ...clients[2], appClass: 'terminal' };
    const opened = begin({ snapshot: snapshot([terminal, browser, secondTerminal]),
        mru: ['a:1', 'b:1', 'c:1'] });
    assert.equal(selectedWindow(opened).instanceId, 'b:1');
    const sameApp = changeSwitcherMode(opened, 'application');
    assert.deepEqual(sameApp.candidates.map(item => item.instanceId), ['a:1', 'c:1']);
    assert.equal(selectedWindow(sameApp).instanceId, 'a:1');
    const expanded = changeSwitcherMode(sameApp, 'all');
    assert.deepEqual(expanded.candidates.map(item => item.instanceId), ['a:1', 'b:1', 'c:1']);
    const newcomer = { ...browser, address: '0xd', instanceId: 'd:1' };
    const live = reconcileSwitcherSession(expanded, snapshot([terminal, browser, secondTerminal, newcomer]));
    assert.deepEqual(live.candidates.map(item => item.instanceId), ['a:1', 'b:1', 'c:1']);
    assert.equal(selectedWindow(stepSwitcherSession(live, 1)).instanceId, 'b:1');
});

test('hidden special workspaces are excluded using workspace visibility at begin and reconcile', () => {
    const hidden = { ...clients[1], address: '0xd', instanceId: 'd:1', workspaceId: 'special:drawer', hidden: false };
    const visible = { ...clients[2], address: '0xe', instanceId: 'e:1', workspaceId: 'special:game', hidden: false };
    const orphan = { ...clients[2], address: '0xf', instanceId: 'f:1', workspaceId: 'special:missing', hidden: false };
    const desktop = snapshot([clients[0], hidden, visible, orphan]);
    desktop.desktop.workspaces.push(
        { id: 'special:drawer', special: true, active: false },
        { id: 'special:game', special: true, active: true },
    );
    const opened = begin({ snapshot: desktop, mru: ['a:1', 'd:1', 'e:1', 'f:1'] });
    assert.deepEqual(opened.allCandidates.map(item => item.instanceId), ['a:1', 'e:1']);
    const changed = snapshot([clients[0], hidden, visible, orphan,
        { ...clients[1], address: '0xg', instanceId: 'g:1' }]);
    changed.desktop.workspaces.push(
        { id: 'special:drawer', special: true, active: true },
        { id: 'special:game', special: true, active: false },
    );
    const reconciled = reconcileSwitcherSession(opened, changed);
    assert.deepEqual(reconciled.allCandidates.map(item => item.instanceId), ['a:1']);
    assert.equal(selectedWindow(reconciled).instanceId, 'a:1');
});

test('the preview strip keeps each window in its own proportions at one height', async () => {
    const { switcherStrip } = await import('../../quickshell/logic/windowswitcher.mjs');
    const strip = switcherStrip([
        { width: 1920, height: 1080 }, { width: 400, height: 900 }, { width: 3440, height: 600 }, {},
    ]);
    assert.deepEqual(strip.items.map(item => item.inner), [213, 96, 240, 192]);
    // A narrow window keeps its shape inside the minimum card, an ultrawide one inside the maximum.
    assert.deepEqual([strip.items[1].previewWidth, strip.items[1].previewHeight], [53, 120]);
    assert.deepEqual([strip.items[2].previewWidth, strip.items[2].previewHeight], [240, 42]);
    assert.deepEqual(strip.items.map(item => item.x), [0, 237, 357, 621]);
    assert.equal(strip.contentWidth, 829);
    assert.equal(switcherStrip([]).contentWidth, 0);
});

test('the preview strip scales with the screen and shrinks only to fit its width', async () => {
    const { fitSwitcherStrip } = await import('../../quickshell/logic/windowswitcher.mjs');
    const wide = { width: 2560, height: 1440 };
    const options = { screenHeight: 1440, availableWidth: 2464, gap: 8, padding: 8 };
    // A few windows on a 1440p screen get pictures a quarter of its height, three times the old 120.
    const few = fitSwitcherStrip([wide, wide, { width: 900, height: 1300 }], options);
    assert.equal(few.height, 374);
    assert.equal(few.items[0].previewWidth, 665);
    // A small screen gets proportionally smaller pictures, a huge one stops at the cap.
    assert.equal(fitSwitcherStrip([wide], { ...options, screenHeight: 1080 }).height, 281);
    assert.equal(fitSwitcherStrip([wide], { ...options, screenHeight: 2160 }).height, 380);
    // Many windows shrink together until the row fits the screen width.
    const many = fitSwitcherStrip(Array(8).fill(wide), options);
    assert.ok(many.height < 374 && many.height > 158);
    assert.ok(many.contentWidth <= 2464);
    // Past the smallest height the row stays readable and scrolls instead.
    const crowd = fitSwitcherStrip(Array(30).fill(wide), options);
    assert.equal(crowd.height, 158);
    assert.equal(fitSwitcherStrip(Array(30).fill(wide), { ...options, screenHeight: 720 }).height, 120);
    assert.ok(crowd.contentWidth > 2464);
    // The panel never grows taller than the screen leaves room for.
    assert.equal(fitSwitcherStrip([wide], { ...options, screenHeight: 500, chrome: 200 }).height, 130);
    assert.equal(fitSwitcherStrip([], options).contentWidth, 0);
});

test('alt-tab shows the newest windows alone and folds the rest into one stack per app', async () => {
    const { switcherGroups, switcherStops, openSwitcherStack, foldSwitcherStack, reconcileSwitcherSession }
        = await import('../../quickshell/logic/windowswitcher.mjs');
    const make = (id, app) => ({ address: '0x' + id, instanceId: id, workspaceId: '1', monitorId: 'DP-1',
        title: id, appClass: app, mapped: true, hidden: false, pinned: false });
    const windows = [make('a', 'web'), make('b', 'code'), make('c', 'term'), make('d', 'game'),
        make('e', 'web'), make('f', 'files'), make('g', 'web'), make('h', 'files'), make('i', '')];
    const snap = { ...snapshot(windows), activeAddress: '0xa' };
    const mru = windows.map(item => item.instanceId);
    const groups = switcherGroups(windows);
    assert.deepEqual(groups.recent.map(item => item.instanceId), ['a', 'b', 'c', 'd']);
    assert.deepEqual(groups.stacks.map(stack => stack.windows.map(item => item.instanceId)), [['e', 'g'], ['f', 'h'], ['i']]);
    const session = beginSwitcherSession({ id: 1, snapshot: snap, mru });
    // Tab walks the recent windows, then stops once per stack at its newest window.
    assert.deepEqual(switcherStops(session), ['a', 'b', 'c', 'd', 'e', 'f', 'i']);
    assert.equal(selectedWindow(session).instanceId, 'b');
    assert.equal(selectedWindow(beginSwitcherSession({ id: 1, snapshot: snap, mru, direction: -1 })).instanceId, 'i');
    let at = session;
    for (let step = 0; step < 3; step++) at = stepSwitcherSession(at, 1);
    assert.equal(at.selectedInstanceId, 'e');
    // Opening a stack makes every one of its windows a stop; folding returns to its front.
    const open = openSwitcherStack(at);
    assert.equal(open.openApp, 'web');
    assert.deepEqual(switcherStops(open), ['a', 'b', 'c', 'd', 'e', 'g', 'f', 'i']);
    const inside = stepSwitcherSession(open, 1);
    assert.equal(inside.selectedInstanceId, 'g');
    const folded = foldSwitcherStack(inside);
    assert.equal(folded.openApp, '');
    assert.equal(folded.selectedInstanceId, 'e');
    // A single window, a recent window or an open stack does not open again.
    assert.equal(openSwitcherStack(stepSwitcherSession(folded, -1)).openApp, '');
    // When a stack loses its second window it closes, and a folded window is reached through its front.
    const closed = reconcileSwitcherSession(inside, { ...snap, clients: windows.filter(item => item.instanceId !== 'e') });
    assert.equal(closed.openApp, '');
    assert.equal(closed.selectedInstanceId, 'g');
    // Alt+` keeps one app and never folds.
    const app = beginSwitcherSession({ id: 1, snapshot: snap, mru, mode: 'application' });
    assert.deepEqual(switcherStops(app), ['a', 'e', 'g']);
});

test('the stack row lays an open stack out on one concentric field', async () => {
    const { switcherStackRow, switcherLayout } = await import('../../quickshell/logic/windowswitcher.mjs');
    const w = { width: 1600, height: 1000 };
    const stacks = [{ app: 'web', windows: [w, w] }, { app: 'files', windows: [w] }];
    const closed = switcherStackRow(stacks, { height: 100, gap: 4, padding: 8, inset: 4 });
    assert.deepEqual(closed.items.map(item => [item.x, item.width, item.count]), [[0, 176, 2], [180, 176, 1]]);
    assert.equal(closed.groups.length, 0);
    const open = switcherStackRow(stacks, { height: 100, gap: 4, padding: 8, inset: 4, openApp: 'web' });
    assert.deepEqual(open.items.map(item => item.x), [4, 184, 368]);
    assert.deepEqual(open.groups, [{ app: 'web', x: 0, width: 364 }]);
    assert.equal(open.contentWidth, 544);
    const layout = switcherLayout({ mode: 'all', openApp: '', candidates: Array(9).fill(0).map((_, i) =>
        ({ ...w, instanceId: String(i), appClass: i < 4 ? 'a' + i : 'web' })) }, { screenHeight: 1080, availableWidth: 1800 });
    assert.equal(layout.recentClients.length, 4);
    assert.equal(layout.stacks.items.length, 1);
    // Geometry is refreshed freely, but both rows expose one stable key per window instance.
    assert.deepEqual(layout.recent.items.map(slot => [slot.instanceId, slot.client]),
        layout.recentClients.map(client => [client.instanceId, client]));
    assert.equal(layout.stacks.items[0].instanceId, '4');
    assert.equal(layout.stacks.items[0].client.instanceId, '4');
    assert.equal(layout.stacks.height, Math.round(layout.recent.height * 0.55));
});

test('fallback window identity uses the same app keys as navigation and never groups anonymous clients', async () => {
    const { switcherAppCounts } = await import('../../quickshell/logic/windowswitcher.mjs');
    assert.deepEqual([...switcherAppCounts([{ appClass: ' Firefox ' }, { appClass: 'firefox' }, {},
        { appId: 'org.kde.kate', appClass: 'kate' }, { appId: 'org.kde.kate' }, {}])],
        [['firefox', 2], ['org.kde.kate', 2]]);
});

test('folded portrait stacks reserve a caption independently of the picture; selection cannot resize it', async () => {
    const { switcherLayout } = await import('../../quickshell/logic/windowswitcher.mjs');
    const recent = Array.from({ length: 4 }, (_, i) => ({ instanceId: String(i), appId: String(i), width: 1440, height: 900 }));
    const chat = { appId: 'NeoChat', width: 300, height: 900 };
    const candidates = [...recent, { ...chat, instanceId: 'c1' }, { ...chat, instanceId: 'c2' }];
    const base = { mode: 'all', candidates, openApp: '' };
    const opts = { screenHeight: 720, availableWidth: 1248, gap: 4, padding: 8, inset: 4 };
    const old = switcherLayout(base, opts).stacks.items[0];
    const current = id => switcherLayout({ ...base, selectedInstanceId: id }, { ...opts, foldedLabelWidth: 108 }).stacks.items[0];
    const row = current('c1');
    assert.ok(old.inner < 108);
    assert.deepEqual([row.instanceId, row.count, row.inner, row.previewWidth, row.previewHeight],
        ['c1', 2, 108, old.previewWidth, old.previewHeight]);
    assert.deepEqual(row, current('0'));
});

test('windowless document strip keeps window keys in order and scrolls rather than collapsing titles', async () => {
    const { switcherLayout } = await import('../../quickshell/logic/windowswitcher.mjs');
    const candidates = Array.from({ length: 4 }, (_, i) => ({ instanceId: String(i), appId: 'Firefox', width: 1440, height: 900 }));
    const session = { mode: 'all', candidates, openApp: '' };
    const narrow = switcherLayout(session, { screenHeight: 720, availableWidth: 395, documentWidth: 168, padding: 8, gap: 4 });
    assert.deepEqual(narrow.recent.items.map(({ instanceId, inner, width }) => [instanceId, inner, width]),
        candidates.map(({ instanceId }) => [instanceId, 168, 184]));
    assert.ok(narrow.recent.contentWidth > 395);
    assert.ok(switcherLayout(session, { screenHeight: 720 }).recent.height > narrow.recent.height);
});
