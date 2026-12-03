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
