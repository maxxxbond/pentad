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
    property var mangoMonitors: null
    property var mangoClients: null
    property var mangoFocus: ({})
    property int mangoSerial: 0
    property var queue: []

    readonly property bool niri: active && kind === 'niri'
    readonly property bool sway: active && kind === 'sway'
    readonly property bool mango: active && kind === 'mango'

    function library() {
        return kind === 'niri' ? Niri : (kind === 'sway' ? Sway : (kind === 'mango' ? Mango : null));
    }

    function publish(rows) {
        if (!rows)
            return;
        const next = CompositorLogic.rowsSignature(rows);
        if (next === root.signature)
            return;
        root.signature = next;
        const desktop = root.model.sync(rows);
        root.monitors.values = desktop.monitors;
        root.workspaces.values = desktop.workspaces;
        root.toplevels.values = desktop.toplevels;
        root.focusedMonitor = desktop.focusedMonitor;
        root.focusedWorkspace = desktop.focusedWorkspace;
        root.activeToplevel = desktop.activeToplevel;
        root.rawEvent({ name: 'state', data: '' });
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
            if (root.niriState.ready && root.niriState.outputs.length)
                root.publish(Niri.rows(root.niriState));
        } else if (root.mango && root.mangoMonitors) {
            root.publish(Mango.rows(root.mangoMonitors, root.mangoClients || [], root.mangoFocus));
        }
    }

    // Niri

    function niriLine(line) {
        const result = Niri.reduce(root.niriState, line);
        if (!result.changed)
            return;
        root.niriState = result.state;
        root.keyboardLayouts = result.state.layouts;
        root.screencasting = result.state.casts > 0;
        if (result.outputsStale)
            root.readNiriOutputs();
        root.queuePublish();
    }

    function readNiriOutputs() {
        if (!root.niri)
            return;
        if (niriOutputs.running)
            niriOutputs.again = true;
        else
            niriOutputs.running = true;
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
        onRunningChanged: {
            if (!running && root.niri)
                root.restart.start();
        }
    }

    property Process niriOutputs: Process {
        property bool again: false
        command: Niri.OUTPUTS_COMMAND
        stdout: StdioCollector {
            onStreamFinished: {
                const outputs = Niri.parseOutputs(text);
                if (!outputs)
                    return;
                root.niriState = Object.assign({}, root.niriState, { outputs: outputs });
                root.queuePublish();
            }
        }
        stderr: StdioCollector {}
        onRunningChanged: {
            if (!running && again) {
                again = false;
                Qt.callLater(root.readNiriOutputs);
            }
        }
    }

    // Sway

    function readSwayTree() {
        if (!root.sway)
            return;
        if (swayTree.running)
            swayTree.again = true;
        else
            swayTree.running = true;
    }

    property Process swayStream: Process {
        command: Sway.SUBSCRIBE_COMMAND
        running: root.sway && !root.restart.running
        stdout: SplitParser {
            onRead: function () {
                root.swaySettle.restart();
            }
        }
        stderr: StdioCollector {}
        onStarted: root.readSwayTree()
        onRunningChanged: {
            if (!running && root.sway)
                root.restart.start();
        }
    }

    // A burst of events (a window opening sends several) is answered with one read of the tree.
    property Timer swaySettle: Timer {
        interval: 30
        onTriggered: root.readSwayTree()
    }

    property Process swayTree: Process {
        property bool again: false
        command: Sway.TREE_COMMAND
        stdout: StdioCollector {
            onStreamFinished: root.publish(Sway.rows(text))
        }
        stderr: StdioCollector {}
        onRunningChanged: {
            if (!running && again) {
                again = false;
                Qt.callLater(root.readSwayTree);
            }
        }
    }

    // MangoWC

    function mangoMonitorsLine(line) {
        const monitors = Mango.parseMonitors(line);
        if (!monitors)
            return;
        root.mangoMonitors = monitors;
        root.queuePublish();
    }

    function mangoClientsLine(line) {
        const clients = Mango.parseClients(line);
        if (!clients)
            return;
        for (let i = 0; i < clients.length; i++) {
            if (clients[i].is_focused === true && root.mangoFocus[clients[i].id] !== root.mangoSerial)
                root.mangoFocus[clients[i].id] = ++root.mangoSerial;
        }
        root.mangoClients = clients;
        root.queuePublish();
    }

    property Process mangoMonitorStream: Process {
        command: Mango.MONITORS_COMMAND
        running: root.mango && !root.restart.running
        stdout: SplitParser {
            onRead: function (line) {
                root.mangoMonitorsLine(line);
            }
        }
        stderr: StdioCollector {}
        onStarted: root.mangoMonitorsNow.running = true
        onRunningChanged: {
            if (!running && root.mango)
                root.restart.start();
        }
    }

    property Process mangoClientStream: Process {
        command: Mango.CLIENTS_COMMAND
        running: root.mango && !root.restart.running
        stdout: SplitParser {
            onRead: function (line) {
                root.mangoClientsLine(line);
            }
        }
        stderr: StdioCollector {}
        onStarted: root.mangoClientsNow.running = true
    }

    // The streams speak only when something changes; these two read the state once at the start.
    property Process mangoMonitorsNow: Process {
        command: ['mmsg', 'get', 'all-monitors']
        stdout: StdioCollector {
            onStreamFinished: root.mangoMonitorsLine(text)
        }
        stderr: StdioCollector {}
    }

    property Process mangoClientsNow: Process {
        command: ['mmsg', 'get', 'all-clients']
        stdout: StdioCollector {
            onStreamFinished: root.mangoClientsLine(text)
        }
        stderr: StdioCollector {}
    }

    // A reader that ended (the IPC client is missing, or the compositor restarted) is started again
    // after a pause, so a broken setup costs one process every few seconds, not a busy loop.
    property Timer restart: Timer {
        interval: 3000
    }

    // Commands

    function run(commands) {
        if (!root.active || root.safeMode || !Array.isArray(commands) || !commands.length)
            return false;
        root.queue = root.queue.concat(commands);
        if (!runner.running)
            root.runNext();
        return true;
    }

    function runNext() {
        if (!root.queue.length || runner.running)
            return;
        const next = root.queue[0];
        root.queue = root.queue.slice(1);
        runner.command = next;
        runner.running = true;
    }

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
        if (workspace && typeof workspace === 'object')
            return workspace;
        const key = String(workspace);
        const values = root.workspaces.values;
        for (let i = 0; i < values.length; i++) {
            if (String(values[i].id) === key || (values[i].id < 0 && values[i].name === key))
                return values[i];
        }
        return /^\d+$/.test(key) ? Number(key) : key;
    }

    function focusWindow(address) {
        const library = root.library();
        return !!library && root.run(library.focusWindowCommands(address));
    }

    function focusWorkspace(workspace) {
        const library = root.library();
        return !!library && root.run(library.focusWorkspaceCommands(root.workspaceTarget(workspace)));
    }

    function moveWindow(address, workspace) {
        const library = root.library();
        return !!library && root.run(library.moveWindowCommands(address, root.workspaceTarget(workspace)));
    }

    function windowAction(request, address) {
        const library = root.library();
        const toplevel = root.findToplevel(address);
        return !!library && root.run(library.windowActionCommands(request, address, toplevel ? toplevel.lastIpcObject : null));
    }

    function switchKeyboardLayout(index) {
        const library = root.library();
        return !!library && root.run(library.keyboardLayoutCommands(index));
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
