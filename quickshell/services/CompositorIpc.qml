import QtQuick
import Quickshell.Io
import "../logic/compositor.mjs" as CompositorLogic
import "../logic/compositor-niri.mjs" as Niri
import "../logic/compositor-sway.mjs" as Sway
import "../logic/compositor-mango.mjs" as Mango

// Niri, Sway and MangoWC through their command-line IPC clients (`niri msg`, `swaymsg`, `mmsg`).
// One long-running reader follows the compositor's events; what it reports is folded into the same
// shape Quickshell's Hyprland module gives (logic/compositor.mjs), so the shell reads one model.
// Commands run one after another, each as an argument list. Nothing runs while `active` is false.
QtObject {
    id: root
    property string kind: 'unknown'
    property bool active: false
    property bool safeMode: false

    readonly property QtObject monitors: QtObject {
        property var values: []
    }
    readonly property QtObject workspaces: QtObject {
        property var values: []
    }
    readonly property QtObject toplevels: QtObject {
        property var values: []
    }
    property var activeToplevel: null
    property var focusedWorkspace: null
    property var focusedMonitor: null
    readonly property bool usingLua: false
    readonly property string requestSocketPath: ''
    property bool screencasting: false
    // { names, current } where the compositor reports its keyboard layouts (Niri).
    property var keyboardLayouts: ({ names: [], current: 0 })
    signal rawEvent(var event)

    property var model: CompositorLogic.createDesktopModel()
    property string signature: ''
    property bool publishQueued: false
    property var niriState: Niri.initialState()
    property int niriGeneration: 0
    property string niriPhase: 'offline' // offline, syncing, ready
    property int ipcGeneration: 0 // Sway/Mango subscription epoch
    property string swayPhase: 'offline'
    property int swayRevision: 0
    property string mangoPhase: 'offline'
    property bool mangoMonitorStarted: false
    property bool mangoClientStarted: false
    property var mangoMonitors: null
    property var mangoClients: null
    property var mangoFocus: ({})
    property int mangoSerial: 0
    property var queue: []

    readonly property bool niri: active && kind === 'niri'
    readonly property bool sway: active && kind === 'sway'
    readonly property bool mango: active && kind === 'mango'
    readonly property bool activationReady: active && !safeMode && (niri ? niriPhase === 'ready'
        : sway ? swayPhase === 'ready' : mango ? mangoPhase === 'ready' : false)

    // The visible model may remain mapped while a socket reconnects. Only a snapshot from
    // the current subscription can authorize desktop actions.
    function commandGeneration() {
        return root.niri ? root.niriGeneration : root.ipcGeneration;
    }
    function resetDesktopEpoch() {
        ++root.ipcGeneration;
        root.model = CompositorLogic.createDesktopModel();
        root.signature = '';
        root.discardDesktopJobs();
    }

    function discardDesktopJobs() {
        // Generic Sway keybinding setup has no window/container target.
        root.queue = root.queue.filter(job => !job.desktopAction);
    }

    function library() {
        return kind === 'niri' ? Niri : (kind === 'sway' ? Sway : (kind === 'mango' ? Mango : null));
    }

    function retireWindow(address) {
        if (root.model.forgetWindow(address)) root.signature = '';
    }

    function publish(rows) {
        if (!rows)
            return false;
        const next = CompositorLogic.rowsSignature(rows);
        if (next === root.signature)
            return true;
        root.signature = next;
        const desktop = root.model.sync(rows);
        root.monitors.values = desktop.monitors;
        root.workspaces.values = desktop.workspaces;
        root.toplevels.values = desktop.toplevels;
        root.focusedMonitor = desktop.focusedMonitor;
        root.focusedWorkspace = desktop.focusedWorkspace;
        root.activeToplevel = desktop.activeToplevel;
        root.rawEvent({ name: 'state', data: '' });
        return true;
    }

    function queuePublish() {
        if (root.publishQueued)
            return;
        root.publishQueued = true;
        Qt.callLater(root.flushPublish);
    }

    function flushPublish() {
        root.publishQueued = false;
        if (root.niri) {
            if (root.niriPhase !== 'offline' && root.niriState.ready && root.niriState.windowsReady
                && Array.isArray(root.niriState.outputs)) {
                root.publish(Niri.rows(root.niriState));
                if (root.niriPhase === 'syncing')
                    root.niriPhase = 'ready';
                Qt.callLater(root.runNext);
            }
        } else if (root.mango && root.mangoPhase !== 'offline' && root.mangoMonitorStarted
                && root.mangoClientStarted && root.mangoMonitors !== null && root.mangoClients !== null) {
            root.publish(Mango.rows(root.mangoMonitors, root.mangoClients, root.mangoFocus));
            root.mangoPhase = 'ready';
            Qt.callLater(root.runNext);
        }
    }

    // Niri

    function beginNiriStream() {
        if (!root.niri)
            return;
        ++root.niriGeneration;
        root.niriPhase = 'syncing';
        // Keep the published desktop (and independent cast/layout state). The new stream
        // sends workspaces and windows separately; outputs come from another process.
        // A reused address must also get a new native object for the Board's identity tracker.
        root.model = CompositorLogic.createDesktopModel();
        root.signature = '';
        root.niriState = Object.assign({}, root.niriState, {
            workspaces: [], windows: [], outputs: null, ready: false, windowsReady: false
        });
    }

    function endNiriStream() {
        if (root.niriPhase === 'offline')
            return;
        root.niriPhase = 'offline';
        outputsRequest.again = false;
        root.niriOutputsRetry.stop();
        root.queue = []; // Unsent actions may refer to IDs reused by the next compositor.
    }

    onNiriChanged: if (!niri) root.endNiriStream()

    function niriLine(line) {
        if (!root.niri || root.niriPhase === 'offline')
            return;
        const previous = root.niriState;
        const result = Niri.reduce(previous, line);
        if (!result.changed)
            return;
        // The reducer preserves the desktop arrays for layout, cast and overview events.
        // Their indicators still update immediately, without rebuilding the desktop rows.
        const desktopChanged = result.state.windows !== previous.windows
            || result.state.workspaces !== previous.workspaces
            || result.state.outputs !== previous.outputs
            || result.state.ready !== previous.ready
            || result.state.windowsReady !== previous.windowsReady
            || (result.retiredWindows && result.retiredWindows.length > 0);
        if (desktopChanged)
            root.niriPhase = 'syncing';
        if (result.retiredWindows) for (const id of result.retiredWindows)
            root.retireWindow(CompositorLogic.addressForId(id));
        root.niriState = result.state;
        root.keyboardLayouts = result.state.layouts;
        root.screencasting = result.state.casts > 0;
        if (result.outputsStale)
            root.readNiriOutputs();
        if (desktopChanged)
            root.queuePublish();
    }

    function readNiriOutputs() {
        if (!root.niri || root.niriPhase === 'offline')
            return;
        root.niriOutputsRetry.stop();
        outputsRequest.again = true;
        root.drainNiriOutputs();
    }

    function drainNiriOutputs() {
        if (!root.niri || root.niriPhase === 'offline' || !outputsRequest.again || outputsRequest.running)
            return;
        outputsRequest.again = false;
        outputsRequest.generation = root.niriGeneration;
        outputsRequest.running = true;
    }

    function acceptNiriOutputs(generation, text) {
        if (!root.niri || root.niriPhase === 'offline' || generation !== root.niriGeneration)
            return;
        const outputs = Niri.parseOutputs(text);
        if (outputs !== null) {
            root.niriPhase = 'syncing';
            root.niriState = Object.assign({}, root.niriState, { outputs: outputs });
            root.queuePublish();
        }
    }

    function niriOutputsIdle() {
        if (!root.niri || root.niriPhase === 'offline' || outputsRequest.running)
            return;
        if (outputsRequest.again)
            root.drainNiriOutputs();
        else if (root.niriState.outputs === null)
            root.niriOutputsRetry.restart(); // No first snapshot yet, not a periodic poll.
    }

    property Process niriStream: Process {
        command: Niri.STREAM_COMMAND
        running: root.niri && !root.restart.running
        stdout: SplitParser {
            onRead: function (line) {
                root.niriLine(line);
            }
        }
        stderr: StdioCollector {}
        onStarted: root.beginNiriStream()
        onRunningChanged: {
            if (!running) {
                root.endNiriStream();
                if (root.niri)
                    root.restart.start();
            }
        }
    }

    property Process niriOutputs: Process {
        id: outputsRequest
        property bool again: false
        property int generation: 0
        command: Niri.OUTPUTS_COMMAND
        stdout: StdioCollector { id: niriOutputsText }
        stderr: StdioCollector {}
        onExited: function (code, status) {
            if (code === 0 && status === 0)
                root.acceptNiriOutputs(outputsRequest.generation, niriOutputsText.text);
        }
        onRunningChanged: if (!running) Qt.callLater(root.niriOutputsIdle)
        // A hung read from the retired generation cannot hold the next one forever.
        property Timer deadline: Timer {
            interval: 8000
            running: outputsRequest.running
            onTriggered: if (outputsRequest.running && outputsRequest.processId > 0) outputsRequest.signal(9)
        }
    }

    property Timer niriOutputsRetry: Timer {
        interval: 3000
        onTriggered: root.readNiriOutputs()
    }

    // Sway

    function beginSwayStream() {
        if (!root.sway) return;
        root.resetDesktopEpoch();
        root.swayPhase = 'syncing';
        ++root.swayRevision;
        root.readSwayTree();
    }

    function endSwayStream() {
        root.swayPhase = 'offline';
        root.swaySettle.stop();
        root.swayRetry.stop();
        root.discardDesktopJobs();
        swayTree.again = false;
    }

    // Do not let a queued focus run on a retained tree while a change is being coalesced.
    function swayLine(line) {
        if (root.swayPhase === 'offline') return;
        let event;
        try { event = JSON.parse(line); } catch (error) { return; }
        if (!event || !event.change) return; // the subscription acknowledgement is not an event
        ++root.swayRevision;
        root.swayPhase = 'syncing';
        if (event.change === 'close' && event.container && Number.isSafeInteger(event.container.id))
            root.retireWindow(CompositorLogic.addressForId(event.container.id));
        root.swaySettle.restart();
    }

    function readSwayTree() {
        if (!root.sway || root.swayPhase === 'offline') return;
        if (swayTree.running) swayTree.again = true;
        else {
            root.swayRetry.stop();
            swayTree.again = false;
            swayTree.generation = root.ipcGeneration;
            swayTree.revision = root.swayRevision;
            swayTree.running = true;
        }
    }

    function acceptSwayTree(generation, revision, text) {
        if (!root.sway || root.swayPhase === 'offline' || generation !== root.ipcGeneration
                || revision !== root.swayRevision) return false;
        let tree;
        try { tree = JSON.parse(text); } catch (error) { return false; }
        if (!tree || tree.type !== 'root' || !Array.isArray(tree.nodes)) return false;
        if (!root.publish(Sway.rows(tree))) return false;
        root.swayPhase = 'ready';
        Qt.callLater(root.runNext);
        return true;
    }

    function swayTreeIdle() {
        if (!root.sway || root.swayPhase === 'offline' || swayTree.running) return;
        if (swayTree.again) root.readSwayTree();
        else if (root.swayPhase !== 'ready') root.swayRetry.restart();
    }

    onSwayChanged: if (!sway) root.endSwayStream()

    property Process swayStream: Process {
        command: Sway.SUBSCRIBE_COMMAND
        running: root.sway && !root.restart.running
        stdout: SplitParser { onRead: function(line) { root.swayLine(line); } }
        stderr: StdioCollector {}
        onStarted: root.beginSwayStream()
        onRunningChanged: {
            if (!running) {
                root.endSwayStream();
                if (root.sway) root.restart.start();
            }
        }
    }

    property Timer swaySettle: Timer {
        interval: 30
        onTriggered: root.readSwayTree()
    }
    property Timer swayRetry: Timer {
        interval: 3000
        onTriggered: root.readSwayTree()
    }
    property Process swayTree: Process {
        property bool again: false
        property int generation: 0
        property int revision: 0
        command: Sway.TREE_COMMAND
        stdout: StdioCollector { id: swayTreeText }
        stderr: StdioCollector {}
        onExited: function(code, status) {
            if (code === 0 && status === 0)
                root.acceptSwayTree(swayTree.generation, swayTree.revision, swayTreeText.text);
        }
        onRunningChanged: if (!running) Qt.callLater(root.swayTreeIdle)
        property Timer deadline: Timer {
            interval: 8000
            running: swayTree.running
            onTriggered: if (swayTree.running && swayTree.processId > 0) swayTree.signal(9)
        }
    }

    // MangoWC. Both watches come from one epoch; shutting down either invalidates both.
    // A single-shot read must not replace a newer snapshot from its watch.

    function beginMangoStream(which) {
        if (!root.mango || root.restart.running) return;
        if (root.mangoPhase === 'offline') {
            root.resetDesktopEpoch();
            root.mangoPhase = 'syncing';
        }
        if (which === 'monitors') root.mangoMonitorStarted = true;
        else root.mangoClientStarted = true;
        if (root.mangoMonitorStarted && root.mangoClientStarted) root.readMangoInitial();
    }

    function endMangoStream() {
        root.mangoPhase = 'offline';
        root.mangoMonitorStarted = false;
        root.mangoClientStarted = false;
        root.mangoMonitors = null;
        root.mangoClients = null;
        root.mangoFocus = ({});
        root.mangoSerial = 0;
        root.mangoRetry.stop();
        root.discardDesktopJobs();
    }

    function readMangoInitial() {
        if (!root.mango || root.mangoPhase === 'offline' || !root.mangoMonitorStarted || !root.mangoClientStarted) return;
        root.mangoRetry.stop();
        for (const read of [root.mangoMonitorsNow, root.mangoClientsNow]) {
            if ((read.which === 'monitors' ? root.mangoMonitors : root.mangoClients) === null && !read.running) {
                read.generation = root.ipcGeneration;
                read.running = true;
            }
        }
    }

    function acceptMangoInitial(which, generation, text) {
        if (!root.mango || root.mangoPhase === 'offline' || generation !== root.ipcGeneration) return false;
        if (which === 'monitors' && root.mangoMonitors === null) return root.mangoMonitorsLine(text);
        if (which === 'clients' && root.mangoClients === null) return root.mangoClientsLine(text);
        return false;
    }

    function mangoReadIdle() {
        if (!root.mango || root.mangoPhase === 'offline' || !root.mangoMonitorStarted || !root.mangoClientStarted) return;
        if (root.mangoMonitors === null || root.mangoClients === null) root.mangoRetry.restart();
    }

    function mangoMonitorsLine(line) {
        if (root.mangoPhase === 'offline' || !root.mangoMonitorStarted) return false;
        const monitors = Mango.parseMonitors(line);
        if (!monitors) return false;
        root.mangoMonitors = monitors;
        root.mangoPhase = 'syncing';
        root.queuePublish();
        return true;
    }

    function mangoClientsLine(line) {
        if (root.mangoPhase === 'offline' || !root.mangoClientStarted) return false;
        const clients = Mango.parseClients(line);
        if (!clients) return false;
        const current = new Set(clients.map(client => CompositorLogic.addressForId(client.id)));
        // A disappearing window cannot regain its old identity if its id is reused in a later
        // watch event, even when both events reach the same queued publication.
        if (root.mangoClients) for (const previous of root.mangoClients) {
            const address = CompositorLogic.addressForId(previous.id);
            if (!current.has(address)) {
                root.retireWindow(address);
                delete root.mangoFocus[previous.id];
            }
        }
        for (let i = 0; i < clients.length; i++) {
            if (clients[i].is_focused === true && root.mangoFocus[clients[i].id] !== root.mangoSerial)
                root.mangoFocus[clients[i].id] = ++root.mangoSerial;
        }
        root.mangoClients = clients;
        root.mangoPhase = 'syncing';
        root.queuePublish();
        return true;
    }

    onMangoChanged: if (!mango) root.endMangoStream()

    property Process mangoMonitorStream: Process {
        command: Mango.MONITORS_COMMAND
        running: root.mango && !root.restart.running
        stdout: SplitParser { onRead: function(line) { root.mangoMonitorsLine(line); } }
        stderr: StdioCollector {}
        onStarted: root.beginMangoStream('monitors')
        onRunningChanged: {
            if (!running) {
                root.endMangoStream();
                if (root.mango) root.restart.start();
            }
        }
    }

    property Process mangoClientStream: Process {
        command: Mango.CLIENTS_COMMAND
        running: root.mango && !root.restart.running
        stdout: SplitParser { onRead: function(line) { root.mangoClientsLine(line); } }
        stderr: StdioCollector {}
        onStarted: root.beginMangoStream('clients')
        onRunningChanged: {
            if (!running) {
                root.endMangoStream();
                if (root.mango) root.restart.start();
            }
        }
    }

    component MangoInitial: Process {
        id: readRequest
        required property string which
        property int generation: 0
        command: ['mmsg', 'get', 'all-' + which]
        stdout: StdioCollector { id: initialText }
        stderr: StdioCollector {}
        onExited: function(code, status) {
            if (code === 0 && status === 0) root.acceptMangoInitial(which, generation, initialText.text);
        }
        onRunningChanged: if (!running) Qt.callLater(root.mangoReadIdle)
        property Timer deadline: Timer {
            interval: 8000
            running: readRequest.running
            onTriggered: if (readRequest.running && readRequest.processId > 0) readRequest.signal(9)
        }
    }
    property MangoInitial mangoMonitorsNow: MangoInitial { which: 'monitors' }
    property MangoInitial mangoClientsNow: MangoInitial { which: 'clients' }
    property Timer mangoRetry: Timer { interval: 3000; onTriggered: root.readMangoInitial() }

    // A reader that ended (the IPC client is missing, or the compositor restarted) is started again
    // after a pause, so a broken setup costs one process every few seconds, not a busy loop.
    property Timer restart: Timer {
        interval: 3000
    }

    // Commands

    // Generic setup commands (Sway hotkey configuration) have no desktop target. All
    // focus/move/window commands below require an exact live object from a ready epoch.
    function run(commands, window, workspace, desktopAction, focus) {
        if (!root.active || root.safeMode || !Array.isArray(commands) || !commands.length
                || ((desktopAction || root.niri) && !root.activationReady)) return false;
        const generation = root.commandGeneration();
        const jobs = commands.map(command => ({ command, generation, window, workspace, desktopAction: !!desktopAction, focus: !!focus }));
        root.queue = root.queue.concat(jobs);
        if (!runner.running) root.runNext();
        return true;
    }

    function runNext() {
        if (!root.active || root.safeMode) {
            root.queue = [];
            return;
        }
        while (root.queue.length && !runner.running) {
            const next = root.queue[0];
            if (next.desktopAction && next.generation !== root.commandGeneration()) {
                root.queue = root.queue.slice(1);
                continue;
            }
            if (next.desktopAction && !root.activationReady) return; // wait for the refreshed tree
            root.queue = root.queue.slice(1);
            if ((next.window && root.findToplevel(next.window.address) !== next.window)
                    || (next.workspace && !root.workspaces.values.includes(next.workspace))) continue;
            if (next.focus && (next.window.lastIpcObject.hidden || next.window.lastIpcObject.mapped === false)) continue;
            runner.command = next.command;
            runner.running = true;
            return;
        }
    }

    onSafeModeChanged: if (safeMode) root.queue = []

    property Process runner: Process {
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onRunningChanged: {
            if (!running)
                Qt.callLater(root.runNext);
        }
    }

    function findToplevel(address) {
        const values = root.toplevels.values;
        for (let i = 0; i < values.length; i++) {
            if (values[i].address === address)
                return values[i];
        }
        return null;
    }

    // A workspace of the model by the id or name the shell uses for it, or the value itself.
    function workspaceTarget(workspace) {
        const values = root.workspaces.values;
        if (workspace && typeof workspace === 'object')
            return values.indexOf(workspace) !== -1 ? workspace : null;
        const key = String(workspace);
        for (let i = 0; i < values.length; i++) {
            if (String(values[i].id) === key || (values[i].id < 0 && values[i].name === key))
                return values[i];
        }
        return /^\d+$/.test(key) ? Number(key) : key;
    }

    function focusWindow(address) {
        const library = root.library();
        const window = root.findToplevel(address);
        return !!library && !!window && root.run(library.focusWindowCommands(address), window, null, true, true);
    }

    function focusWorkspace(workspace) {
        const library = root.library();
        const target = root.workspaceTarget(workspace);
        return !!library && target !== null && root.run(library.focusWorkspaceCommands(target), null,
            typeof target === 'object' ? target : null, true);
    }

    function moveWindow(address, workspace) {
        const library = root.library();
        const window = root.findToplevel(address), target = root.workspaceTarget(workspace);
        return !!library && !!window && target !== null && root.run(library.moveWindowCommands(address, target), window,
            typeof target === 'object' ? target : null, true);
    }

    function windowAction(request, address) {
        const library = root.library();
        const toplevel = root.findToplevel(address);
        return !!library && !!toplevel && root.run(library.windowActionCommands(request, address, toplevel.lastIpcObject),
            toplevel, null, true);
    }

    function switchKeyboardLayout(index) {
        const library = root.library();
        return !!library && root.run(library.keyboardLayoutCommands(index), null, null, true);
    }

    function dispatch(request) {}
    function refreshMonitors() {
        if (root.niri)
            root.readNiriOutputs();
    }
    function refreshWorkspaces() {}
    function refreshToplevels() {
        if (root.sway)
            root.readSwayTree();
    }
}
