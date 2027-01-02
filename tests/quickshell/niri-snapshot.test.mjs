// Run the actual IPC adapter callbacks with a controllable process, timer and event loop.
// No compositor, shell, clipboard, IPC socket or desktop is needed.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import * as CompositorLogic from '../../quickshell/logic/compositor.mjs';
import * as Niri from '../../quickshell/logic/compositor-niri.mjs';
import { createOverviewIdentityTracker } from '../../quickshell/logic/overview.mjs';

const source = readFileSync(new URL('../../quickshell/services/CompositorIpc.qml', import.meta.url), 'utf8');
const methods = source.match(/^    function \w+\(.*?\{(?:[^\n]*\}$|[\s\S]*?^    \}$)/gm).join('\n');
const outputs = { 'DP-1': { logical: { x: 0, y: 0, width: 800, height: 600, scale: 1 } } };
const workspaces = name => ({ WorkspacesChanged: { workspaces: [{
    id: 8, idx: 1, name, output: 'DP-1', is_focused: true, is_active: true
}] } });
const windows = (id, title) => ({ WindowsChanged: { windows: [{ id, title, workspace_id: 8, is_focused: true }] } });

function fixture() {
    const tasks = new Set(), snapshots = [];
    let rowsBuilt = 0;
    const niri = { ...Niri, rows(state) { rowsBuilt++; return Niri.rows(state); } };
    const timer = { running: false, stop() { this.running = false; }, restart() { this.running = true; } };
    const f = vm.createContext({ Niri: niri, CompositorLogic, kind: 'niri', active: true, niri: true, safeMode: false,
        model: CompositorLogic.createDesktopModel(), signature: '', niriState: Niri.initialState(),
        niriPhase: 'offline', niriGeneration: 0, publishQueued: false, queue: [],
        monitors: { values: [] }, workspaces: { values: [] }, toplevels: { values: [] },
        niriOutputs: { running: false, again: false, generation: 0 }, niriOutputsRetry: timer,
        runner: { running: false }, Qt: { callLater(fn) { tasks.add(fn); } },
        rawEvent() { snapshots.push({ workspaces: f.workspaces.values.map(w => w.name),
            windows: f.toplevels.values.map(w => w.title), outputs: f.monitors.values.map(m => m.name) }); }
    });
    f.root = f;
    Object.defineProperty(f, 'activationReady', { get: () => f.active && !f.safeMode && f.niriPhase === 'ready' });
    f.outputsRequest = f.niriOutputs;
    vm.runInContext(methods, f, { timeout: 1000 });
    function tick() {
        for (const fn of [...tasks]) { tasks.delete(fn); fn(); }
    }
    function finishRead(data, ok = true) {
        const p = f.niriOutputs;
        assert.equal(p.running, true, 'the sole outputs process must already be running');
        p.running = false;
        if (ok) f.acceptNiriOutputs(p.generation, JSON.stringify(data));
        f.Qt.callLater(f.niriOutputsIdle); // Process emits exited, then runningChanged.
    }
    function begin(name = 'old', id = 21, title = 'first window') {
        f.beginNiriStream();
        f.niriLine(workspaces(name)); f.niriLine(windows(id, title)); finishRead(outputs); tick();
        assert.equal(f.niriPhase, 'ready');
    }
    return { f, tick, timer, snapshots, finishRead, begin, rowsBuilt: () => rowsBuilt };
}

test('the first Niri publication waits for all three snapshots, in any completion order', () => {
    for (const order of ['owv', 'ovw', 'wov', 'wvo', 'vow', 'vwo']) {
        const { f, tick, snapshots, finishRead } = fixture();
        f.beginNiriStream();
        f.refreshMonitors(); // A refresh may precede the stream's initial workspace list.
        for (const [index, item] of [...order].entries()) {
            if (item === 'o') finishRead(outputs);
            if (item === 'w') f.niriLine(workspaces('new'));
            if (item === 'v') f.niriLine(windows(9, 'new window'));
            tick(); // The initial burst can span event-loop turns.
            assert.equal(snapshots.length, index === 2 ? 1 : 0, order);
        }
        assert.deepEqual(snapshots[0], { outputs: ['DP-1'], workspaces: ['new'], windows: ['new window'] });
    }
});

test('queued old outputs cannot complete a restarted stream or run leftover actions', () => {
    const { f, tick, snapshots, finishRead, begin } = fixture();
    begin();
    const old = f.workspaces.values[0], oldWindow = f.toplevels.values[0];
    assert.equal(f.moveWindow('0x15', old), true);
    assert.equal(f.queue.length, 1, 'the second move command is queued');
    f.readNiriOutputs(); // Hold generation one here.
    const generation = f.niriOutputs.generation;
    f.endNiriStream(); f.runner.running = false; f.runNext();
    assert.equal(f.queue.length, 0);
    assert.equal(f.focusWindow('0x15'), false);
    assert.equal(f.runner.running, false);

    f.beginNiriStream(); f.niriLine(workspaces('new')); tick();
    assert.equal(f.toplevels.values[0], oldWindow, 'the last coherent desktop remains on display');
    assert.equal(f.niriOutputs.generation, generation);
    assert.equal(f.niriOutputs.again, true);
    f.niriLine(windows(42, 'replacement')); tick();
    assert.equal(snapshots.length, 1);
    assert.equal(f.windowAction({ kind: 'close' }, '0x15'), false);
    finishRead({ 'OLD-1': { logical: { width: 1, height: 1 } } }); tick();
    assert.equal(snapshots.length, 1, 'retired outputs cannot satisfy the new snapshot');
    assert.equal(f.niriOutputs.running, true);
    assert.equal(f.niriOutputs.generation, f.niriGeneration);
    finishRead(outputs); tick();
    assert.deepEqual(snapshots[1], { workspaces: ['new'], outputs: ['DP-1'], windows: ['replacement'] });
    assert.equal(f.focusWindow('0x15'), false);
    assert.equal(f.focusWorkspace(old), false);
    assert.equal(f.focusWindow('0x2a'), true);
});

test('unchanged rows after reconnect still get new window and workspace identities', () => {
    const { f, snapshots, begin } = fixture();
    const tracker = createOverviewIdentityTracker(5);
    begin();
    const first = f.toplevels.values[0], oldWorkspace = f.workspaces.values[0];
    const id = w => tracker.sync([w], [w.address]).instanceIds[0];
    const previous = id(first);
    f.endNiriStream(); begin();
    assert.equal(snapshots.length, 2, 'identical row data still belongs to a different compositor generation');
    assert.notEqual(f.toplevels.values[0], first);
    assert.notEqual(id(f.toplevels.values[0]), previous);
    assert.notEqual(f.workspaces.values[0], oldWorkspace);
    assert.equal(f.focusWorkspace(oldWorkspace), false);
});

test('empty is a complete snapshot; absent, malformed and failed reads are not', () => {
    for (const none of [{}, { 'DP-1': { logical: null } }]) {
        const { f, tick, snapshots, finishRead, begin, timer } = fixture();
        begin(); f.endNiriStream(); f.beginNiriStream();
        f.niriLine({ WorkspacesChanged: {} });
        f.niriLine({ WindowsChanged: { windows: [{}] } });
        f.niriLine({ WindowClosed: { id: 21 } });
        f.readNiriOutputs(); finishRead({ Err: 'unavailable' }); tick();
        assert.equal(snapshots.length, 1); assert.equal(timer.running, true);
        f.readNiriOutputs(); finishRead({}, false); tick(); // even parsable stdout isn't success on failure
        assert.equal(timer.running, true);
        f.readNiriOutputs(); finishRead(none); tick();
        assert.equal(timer.running, false);
        assert.equal(snapshots.length, 1, 'valid outputs cannot replace missing stream snapshots');
        f.niriLine({ WorkspacesChanged: { workspaces: [] } }); tick();
        assert.equal(snapshots.length, 1);
        f.niriLine({ WindowsChanged: { windows: [] } }); tick();
        assert.equal(snapshots.length, 2);
        assert.deepEqual(snapshots[1], { outputs: [], workspaces: [], windows: [] });
        assert.equal(f.activeToplevel, null); assert.equal(f.focusedMonitor, null);
        assert.equal(timer.running, false, 'no polling after an explicitly empty result');
    }
});

test('callbacks received while disconnected do not change the snapshot or cast indicator', () => {
    const { f, tick, snapshots, finishRead, begin } = fixture();
    begin();
    f.niriLine({ CastsChanged: { casts: [{ stream_id: 1, is_active: true,
        kind: 'PipeWire', target: { Output: { name: 'DP-1' } } }] } });
    assert.equal(f.screencasting, true);
    f.readNiriOutputs();
    f.endNiriStream();
    f.niriLine({ CastsChanged: { casts: [] } });
    finishRead({}); tick();
    assert.equal(snapshots.length, 1);
    assert.equal(f.screencasting, true);
    assert.equal(f.niriOutputsRetry.running, false);
    f.beginNiriStream(); f.niriLine(workspaces('next'));
    assert.equal(f.screencasting, true, 'do not switch off sharing just because a new workspaces event arrived');
    f.niriLine({ CastsChanged: { casts: [] } });
    assert.equal(f.screencasting, false, 'a real empty cast snapshot still clears the indicator');
});

test('Niri close and reopen in the same event-loop turn cannot revive a queued focus', () => {
    const { f, tick, begin } = fixture();
    begin();
    const previous = f.findToplevel('0x15');
    f.runner.running = true;
    assert.equal(f.focusWindow('0x15'), true);
    for (const event of [{ WindowClosed: { id: 21 } }, windows(21, 'first window')]) f.niriLine(event);
    f.runner.running = false; f.runNext();
    assert.equal(f.runner.command, undefined, 'cannot use old model before deferred publication');
    tick(); tick();
    assert.notEqual(f.findToplevel('0x15'), previous, 'identical rows, different window lifetime');
    assert.equal(f.runner.command, undefined);
    assert.equal(f.focusWindow('0x15'), true);
    assert.deepEqual(f.runner.command, ['niri', 'msg', 'action', 'focus-window', '--id', '21']);
});


test('Niri side channels update immediately without scheduling desktop rows', () => {
    const { f, tick, snapshots, begin, rowsBuilt } = fixture();
    begin();
    const previousWindow = f.toplevels.values[0], previousWorkspace = f.workspaces.values[0];
    const builds = rowsBuilt();
    f.niriLine({ KeyboardLayoutsChanged: { keyboard_layouts: { names: ['English', 'Ukrainian'], current_idx: 0 } } });
    assert.equal(f.keyboardLayouts.names[1], 'Ukrainian');
    f.niriLine({ KeyboardLayoutSwitched: { idx: 1 } });
    assert.equal(f.keyboardLayouts.current, 1);
    f.niriLine({ OverviewOpenedOrClosed: { is_open: true } });
    assert.equal(f.niriState.overview, true);
    f.niriLine({ CastStartedOrChanged: { cast: { stream_id: 1, is_active: true,
        kind: 'PipeWire', target: { Output: { name: 'DP-1' } } } } });
    assert.equal(f.screencasting, true);
    f.niriLine({ CastStopped: { stream_id: 1 } });
    assert.equal(f.screencasting, false);
    assert.equal(f.activationReady, true);
    assert.equal(f.publishQueued, false);
    tick(); tick();
    assert.equal(rowsBuilt(), builds);
    assert.equal(snapshots.length, 1);
    assert.equal(f.toplevels.values[0], previousWindow);
    assert.equal(f.workspaces.values[0], previousWorkspace);
    assert.equal(f.focusWindow('0x15'), true);
});

test('Niri config refresh still reads outputs; only the output receipt rebuilds rows', () => {
    const { f, tick, snapshots, begin, finishRead, rowsBuilt } = fixture();
    begin();
    const builds = rowsBuilt();
    f.niriLine({ ConfigLoaded: {} });
    assert.equal(f.niriOutputs.running, true);
    assert.equal(f.publishQueued, false);
    tick();
    assert.equal(rowsBuilt(), builds);
    finishRead({ 'DP-1': { logical: { x: 10, y: 0, width: 800, height: 600, scale: 1 } } });
    assert.equal(f.activationReady, false);
    tick();
    assert.equal(rowsBuilt(), builds + 1);
    assert.equal(snapshots.length, 2);
    assert.equal(f.monitors.values[0].x, 10);
    assert.equal(f.activationReady, true);
});

test('a Niri side channel cannot cancel a queued structural publication or unlock syncing', () => {
    const { f, tick, snapshots, begin, rowsBuilt } = fixture();
    begin();
    const builds = rowsBuilt();
    f.niriLine(windows(42, 'replacement'));
    assert.equal(f.activationReady, false);
    f.niriLine({ KeyboardLayoutSwitched: { idx: 1 } });
    f.niriLine({ CastsChanged: { casts: [{ stream_id: 1, is_active: true,
        kind: 'PipeWire', target: { Output: { name: 'DP-1' } } }] } });
    assert.equal(f.screencasting, true);
    assert.equal(f.activationReady, false);
    assert.equal(f.publishQueued, true);
    assert.equal(f.focusWindow('0x15'), false);
    tick(); tick();
    assert.equal(rowsBuilt(), builds + 1);
    assert.deepEqual(snapshots.at(-1).windows, ['replacement']);
    assert.equal(f.activationReady, true);
    assert.equal(f.focusWindow('0x2a'), true);
});

test('Niri side channels do not manufacture a complete initial snapshot', () => {
    const { f, tick, snapshots, finishRead, rowsBuilt } = fixture();
    f.beginNiriStream();
    f.niriLine({ KeyboardLayoutSwitched: { idx: 1 } });
    f.niriLine({ CastsChanged: { casts: [{ stream_id: 1, is_active: true,
        kind: 'PipeWire', target: { Output: { name: 'DP-1' } } }] } });
    assert.equal(f.keyboardLayouts.current, 1);
    assert.equal(f.screencasting, true);
    tick();
    assert.equal(rowsBuilt(), 0);
    assert.equal(f.activationReady, false);
    f.niriLine(workspaces('initial')); finishRead(outputs); tick();
    assert.equal(snapshots.length, 0);
    f.niriLine(windows(21, 'initial window')); tick();
    assert.equal(rowsBuilt(), 1);
    assert.equal(snapshots.length, 1);
    assert.equal(f.activationReady, true);
    assert.equal(f.screencasting, true);
});
