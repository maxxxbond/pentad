import assert from 'node:assert/strict';
import test from 'node:test';
import {
    canMoveClient,
    captureHandle,
    confirmOverviewCommand,
    createOverviewIdentityTracker,
    findWorkspace,
    groupOverview,
    moveHereDestination,
    nativeSequenceToArray,
    normalizeOverviewClients,
    workspaceSelector,
} from '../../quickshell/logic/overview.mjs';
import { fitPreview } from '../../quickshell/logic/overview-layout.mjs';

const desktop = {
    outputs: [
        { id: '0', name: 'DP-1', activeWorkspaceId: '1' },
        { id: '1', name: 'HDMI-A-1', activeWorkspaceId: 'Web' },
    ],
    workspaces: [
        { id: '1', name: '1', monitor: 'DP-1', special: false, active: true },
        { id: '2', name: '2', monitor: 'DP-1', special: false, active: false },
        { id: '-99', name: 'special:scratch', monitor: 'DP-1', special: true, active: false },
        { id: '22', name: 'Web', monitor: 'HDMI-A-1', special: false, active: true },
        { id: '77', name: 'lost', monitor: '', special: false, active: false },
    ],
    focusedOutputId: '0',
};

test('Move here follows the Board output, not the focused monitor or a selected workspace', () => {
    const client = { address: '0x1', instanceId: 'one', workspaceId: '22', monitorId: 'HDMI-A-1', grouped: [] };
    const away = { ...desktop, focusedOutputId: '1' };
    const move = (layout, selected = client) => moveHereDestination({ desktop: layout, clients: [selected] }, client, '0');
    assert.equal(move(away), '1');
    assert.equal(move({ ...away, outputs: [away.outputs[0]] }), '1', 'source monitor has gone away');
    assert.equal(move({ ...away, outputs: [{ ...away.outputs[0], activeWorkspaceId: '2' }] }), '2');
    const named = { id: 'dev', name: 'dev', monitor: 'DP-1' };
    assert.equal(move({ ...away, outputs: [{ ...away.outputs[0], activeWorkspaceId: 'dev' }],
        workspaces: [...away.workspaces, named] }), 'dev');
    assert.equal(move(away, { ...client, workspaceId: '77', monitorId: '' }), '1', 'orphaned workspace');
});

test('Move here refuses ambiguous, stale, local, special, pinned and grouped targets', () => {
    const ref = { address: '0x1', instanceId: 'one' };
    const client = { ...ref, workspaceId: '22', monitorId: 'HDMI-A-1', grouped: [] };
    const state = { desktop, clients: [client] };
    assert.equal(moveHereDestination(null, ref, '0'), '');
    assert.equal(moveHereDestination(state, null, '0'), '');
    assert.equal(moveHereDestination(state, ref, 'gone'), '');
    for (const patch of [{ instanceId: 'recycled' }, { address: '0x2' }, { pinned: true }, { grouped: ['0x3'] },
            { mapped: false }, { hidden: true }, { workspaceId: '1' }, { workspaceId: '2' },
            { monitorId: 'DP-1' }, { workspaceId: '-99' }, { workspaceId: 'gone' }]) {
        assert.equal(moveHereDestination({ desktop, clients: [{ ...client, ...patch }] }, ref, '0'), '');
    }
    const workspaces = [...desktop.workspaces, { id: 'special', name: 'special', monitor: 'DP-1' }];
    for (const activeWorkspaceId of ['', '-99', 'special', '22', '77', '9999']) {
        const outputs = [{ id: '0', name: 'DP-1', activeWorkspaceId }];
        assert.equal(moveHereDestination({ ...state, desktop: { ...desktop, outputs, workspaces } }, ref, '0'), '');
    }
});

test('normalizes valid client metadata, resolving monitor indexes and clamping dimensions', () => {
    const clients = normalizeOverviewClients([
        { address: '0xabc', workspace: { id: 1 }, monitor: 0, title: ' Browser ', class: 'browser', appId: ' browser.desktop ', at: [-1920, 24], size: [40000.8, 720], fullscreen: 2, group: ['0xdef', 7] },
        { address: '0xdef', workspace: { id: 2 }, mapped: false },
        { address: 'bad', workspace: { id: 1 } },
        { address: '0x123', workspace: {}, title: 'orphan' },
        { address: '0x456', workspace: { id: 'Web' }, class: 'editor', pinned: true },
        { address: '0xabc', workspace: { id: 9 }, title: 'duplicate' },
    ], desktop.outputs);
    assert.equal(clients.length, 2);
    assert.deepEqual(clients[0], {
        address: '0xabc', appId: 'browser.desktop', workspaceId: '1', monitorId: 'DP-1',
        title: 'Browser', appClass: 'browser', x: -1920, y: 24, width: 32768, height: 720, mapped: true, hidden: false,
        pinned: false, floating: false, fullscreen: true, grouped: ['0xdef'],
    });
    assert.deepEqual(clients[1], {
        address: '0x456', appId: '', workspaceId: 'Web', monitorId: '',
        title: 'editor', appClass: 'editor', x: 0, y: 0, width: 0, height: 0, mapped: true, hidden: false,
        pinned: true, floating: false, fullscreen: false, grouped: [],
    });
});

test('uses optional label fallbacks and preserves fullscreen/grouped normalization', () => {
    const [fallback, custom] = normalizeOverviewClients([
        { address: '0xa', workspace: { id: '1' } },
        { address: '0xb', workspace: { id: '1' }, fullscreenClient: true, grouped: null, group: ['0xc'] },
    ]);
    assert.equal(fallback.title, 'Untitled');
    assert.equal(custom.title, 'Untitled');
    assert.equal(custom.fullscreen, true);
    assert.deepEqual(custom.grouped, ['0xc']);
    assert.equal(normalizeOverviewClients([{ address: '0xa', workspace: { id: 1 } }], [], { untitled: 'Без назви' })[0].title, 'Без назви');
    assert.equal(groupOverview({ desktop: { workspaces: [{ id: '1', name: '1', monitor: '', special: false }] }, clients: [] }, { noMonitor: 'Без монітора' })[0].outputName, 'Без монітора');
    assert.equal(groupOverview({ desktop: { workspaces: [{ id: '1', name: '1', monitor: '', special: false }] }, clients: [] })[0].outputName, 'No monitor');
});

test('keeps clients with missing or invalid coordinates and never invents a lifetime identity', () => {
    const clients = normalizeOverviewClients([
        { address: '0xabc', workspace: { id: 1 }, at: [-1920, 24], size: [800, 600] },
        { address: '0xdef', workspace: { id: 1 }, at: [Number.NaN, 'bad'], size: [800, 600] },
    ]);
    assert.deepEqual(clients.map(({ x, y }) => [x, y]), [[-1920, 24], [0, 0]]);
    assert.equal(Object.hasOwn(clients[0], 'instanceId'), false);
});

test('copies QML QVariantList-style sequences before applying plain-data normalization', () => {
    const qmlSequence = { 0: -1920, 1: 24, length: 2,
        toString: () => '[object V4Sequence]' };
    const copied = nativeSequenceToArray(qmlSequence);
    assert.deepEqual(copied, [-1920, 24]);
    assert.notEqual(copied, qmlSequence);
    assert.deepEqual(nativeSequenceToArray([800, 600]), [800, 600]);
    assert.deepEqual(nativeSequenceToArray({ length: 5000 }), []);
    assert.deepEqual(normalizeOverviewClients([
        { address: '0xabc', workspace: { id: '1' }, at: copied, size: nativeSequenceToArray({ 0: 800, 1: 600, length: 2 }) },
    ])[0], {
        address: '0xabc', appId: '', workspaceId: '1', monitorId: '', title: 'Untitled', appClass: '',
        x: -1920, y: 24, width: 800, height: 600, mapped: true, hidden: false, pinned: false,
        floating: false, fullscreen: false, grouped: [],
    });
});

test('validates capture handles and workspace selectors, including special and named workspaces', () => {
    assert.equal(captureHandle('0xffffffff'), 4294967295);
    assert.equal(captureHandle('0x100000000'), null);
    assert.equal(captureHandle('0x0'), null);
    assert.equal(captureHandle('0xg1'), null);
    assert.equal(workspaceSelector(desktop.workspaces[0]), '1');
    assert.equal(workspaceSelector(desktop.workspaces[2]), 'special:scratch');
    assert.equal(workspaceSelector({ id: '0', name: 'Web', special: false }), 'name:Web');
    assert.equal(workspaceSelector({ id: '2147483648', name: 'Big', special: false }), 'name:Big');
    assert.equal(workspaceSelector({ id: '-1', name: 'special:bad,selector', special: true }), null);
    assert.equal(workspaceSelector({ id: '0', name: 'bad\nname', special: false }), null);
});

test('groups clients by sorted workspace, excluding pinned clients and allowing only ungrouped moves', () => {
    const clients = normalizeOverviewClients([
        { address: '0x1', workspace: { id: '1' }, title: 'One' },
        { address: '0x2', workspace: { id: '22' }, title: 'Two' },
        { address: '0x3', workspace: { id: '1' }, pinned: true },
        { address: '0x4', workspace: { id: '1' }, group: ['0x5'] },
    ]);
    const groups = groupOverview({ revision: 1, desktop, clients, activeAddress: '0x1' });
    assert.deepEqual(groups.map(group => group.workspace.id), ['77', '1', '2', '-99', '22']);
    assert.deepEqual(groups.find(group => group.workspace.id === '1').clients.map(client => client.address), ['0x1', '0x4']);
    assert.equal(groups.find(group => group.workspace.id === '22').outputName, 'HDMI-A-1');
    assert.equal(canMoveClient(clients[0]), true);
    assert.equal(canMoveClient(clients[2]), false);
    assert.equal(canMoveClient(clients[3]), false);
    assert.equal(findWorkspace(desktop.workspaces, '22'), desktop.workspaces[3]);
    assert.equal(findWorkspace(desktop.workspaces, 'missing'), undefined);
});

test('fits preview dimensions without changing aspect ratio', () => {
    assert.deepEqual(fitPreview(1600, 900, 320, 200), { width: 320, height: 180 });
    assert.deepEqual(fitPreview(0, 900, 320, 200), { width: 320, height: 200 });
    assert.deepEqual(fitPreview(1600, 900, 0, 200), { width: 1, height: 200 });
});

test('tracks stable window lifetimes, activation MRU, address reuse, and closed-window pruning', () => {
    const tracker = createOverviewIdentityTracker(2);
    const firstWindow = {};
    const secondWindow = {};
    const initial = tracker.sync([firstWindow, secondWindow], ['0xabc', '0xdef']);
    const firstId = initial.instanceIds[0];
    const secondId = initial.instanceIds[1];
    assert.notEqual(firstId, secondId);
    assert.deepEqual(tracker.activate('0xabc'), [firstId]);

    const reordered = tracker.sync([secondWindow, firstWindow], ['0xdef', '0xabc']);
    assert.deepEqual(reordered.instanceIds, [secondId, firstId]);
    assert.deepEqual(reordered.mru, [firstId]);
    assert.deepEqual(tracker.activate('0xdef'), [secondId, firstId]);

    const replacement = {};
    const recycled = tracker.sync([secondWindow, replacement], ['0xdef', '0xabc']);
    assert.notEqual(recycled.instanceIds[1], firstId);
    assert.deepEqual(recycled.mru, [secondId]);
    assert.deepEqual(tracker.activate('0xabc'), [recycled.instanceIds[1], secondId]);
    assert.deepEqual(tracker.sync([replacement], ['0xabc']).mru, [recycled.instanceIds[1]]);
});

test('confirms navigation requests only from matching fresh identity and destination snapshots', () => {
    const client = { address: '0xabc', instanceId: 'life:1', workspaceId: '1' };
    const snapshot = { clients: [client], activeAddress: null };
    const ref = { address: client.address, instanceId: client.instanceId };
    const focus = { kind: 'focus', ref, deadline: 1000 };
    assert.deepEqual(confirmOverviewCommand({ ...focus, ref: { ...ref, instanceId: 'life:old' } }, snapshot, null, 100),
        { ok: false, reason: 'device-removed' });
    assert.equal(confirmOverviewCommand(focus, snapshot, null, 100), null);
    assert.deepEqual(confirmOverviewCommand(focus, { ...snapshot, activeAddress: client.address }, null, 110),
        { ok: true });
    assert.deepEqual(confirmOverviewCommand(focus, snapshot, null, 1000),
        { ok: false, reason: 'timeout' });
    assert.deepEqual(confirmOverviewCommand({ kind: 'move', ref, destinationId: '2', deadline: 1000 },
        { ...snapshot, clients: [{ ...client, workspaceId: '2' }] }, null, 100), { ok: true });
    assert.deepEqual(confirmOverviewCommand({ kind: 'workspace', destinationId: '22' }, snapshot, '22', 100),
        { ok: true });
});

test('wide identity snapshots keep the first previous match, not a new duplicate or NaN', () => {
    const tracker = createOverviewIdentityTracker(3);
    const objects = Array.from({ length: 256 }, () => ({}));
    const repeated = {};
    objects.push(repeated, repeated, NaN, NaN, 0, -0, undefined, null);
    const addresses = objects.map((_, i) => '0x' + i.toString(16));
    const first = tracker.sync(objects, addresses).instanceIds;
    assert.notEqual(first[256], first[257]);
    assert.notEqual(first[258], first[259]);
    assert.notEqual(first[260], first[261]);
    assert.deepEqual(tracker.activate(addresses[257]), [first[257]]);
    const newObject = {};
    const next = [...objects, newObject, newObject];
    const nextAddresses = [...addresses, '0xfff', '0xeee'];
    const second = tracker.sync(next, nextAddresses);
    assert.deepEqual(second.instanceIds.slice(0, 256), first.slice(0, 256));
    assert.deepEqual(second.instanceIds.slice(256, 258), [first[256], first[256]]);
    assert.notEqual(second.instanceIds[258], first[258]);
    assert.notEqual(second.instanceIds[259], second.instanceIds[258]);
    assert.deepEqual(second.instanceIds.slice(260, 262), [first[260], first[260]]);
    assert.deepEqual(second.instanceIds.slice(262, 264), first.slice(262, 264));
    assert.notEqual(second.instanceIds[264], second.instanceIds[265]);
    assert.deepEqual(second.mru, []);
    assert.deepEqual(tracker.activate(addresses[256]), [first[256]]);
    const third = tracker.sync([...next].reverse(), [...nextAddresses].reverse());
    assert.equal(third.instanceIds[0], second.instanceIds[264]);
    assert.equal(third.instanceIds[1], second.instanceIds[264]);
    assert.deepEqual(third.mru, [first[256]]);
    tracker.clear();
    const afterClear = tracker.sync([repeated], [addresses[256]]);
    assert.notEqual(afterClear.instanceIds[0], first[256]);
    assert.deepEqual(afterClear.mru, []);
});

test('indexed and small identity snapshots agree with a strict first-match reference through churn', () => {
    const tracker = createOverviewIdentityTracker(17);
    let entries = [], serial = 0, history = [];
    function syncReference(objects, addresses) {
        const previous = entries;
        entries = Array.from({ length: objects.length }, (_, i) => {
            const object = objects[i];
            for (const entry of previous) if (entry.object === object) return entry;
            return { object, id: 'quickshell:' + (++serial) + ':' + addresses[i], address: addresses[i] };
        });
        const instanceIds = entries.map(e => e.id);
        history = history.filter(id => instanceIds.includes(id));
        return { instanceIds, mru: history.slice() };
    }
    function activateReference(address) {
        for (const entry of entries) if (entry.address === address) {
            history = [entry.id, ...history.filter(id => id !== entry.id)].slice(0, 17);
            break;
        }
        return history.slice();
    }
    let seed = 1559;
    const random = n => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % n; };
    const pool = Array.from({ length: 380 }, (_, i) => ({ i }));
    pool.push(NaN, NaN, 0, -0, null, undefined, 'fixture', Symbol('fixture'));
    for (let round = 0; round < 90; round++) {
        const size = [0, 35, 255, 256, 320, 500][Math.floor(round / 3) % 6];
        if (round % 13 === 0) { tracker.clear(); entries = []; history = []; }
        if (round % 7 === 0) pool[random(380)] = {};
        const objects = Array.from({ length: size }, () => pool[random(pool.length)]);
        const addresses = objects.map((_, i) => '0x' + ((i + random(64)) % 400).toString(16));
        assert.deepEqual(tracker.sync(objects, addresses), syncReference(objects, addresses), 'round ' + round);
        for (let i = 0; i < 4; i++) {
            const address = addresses[random(Math.max(1, addresses.length))] || 'absent';
            assert.deepEqual(tracker.activate(address), activateReference(address), 'activate ' + round);
        }
    }
});
