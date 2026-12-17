pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/window-mode.mjs" as Rules

// Settings → Windows: tiled or floating windows (logic/window-mode.mjs).
//
// Floating adds a runtime window rule so every new window floats, and is applied at start and again
// after every Hyprland config reload, which drops runtime rules. Choosing Floating also lifts the
// windows that are tiled at that moment; choosing Tiling reloads Hyprland's config to drop the rule
// and puts the windows Pentad lifted back into the layout. Hyprland's files are never written.
// Preview runs nothing; safe mode never applies.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property bool preview: false
    property bool safeMode: false
    readonly property bool enabled: !preview && !safeMode && root.compositor.capabilities.runtimeConfig
    readonly property bool ready: !!config && !!config.documentStates && !!config.documentStates.interface && config.documentStates.interface.kind === 'ready'
    readonly property string mode: Rules.normalizeMode(config && config.documents && config.documents.interface ? config.documents.interface.windowMode : '')
    // The mode last applied; '' until the first apply, so start-up applies without lifting windows.
    property string applied: ''
    // Windows this session lifted out of the layout, to put back when tiling returns.
    property var lifted: []
    property string lastError: ''

    onModeChanged: Qt.callLater(root.sync)
    onReadyChanged: if (ready)
        Qt.callLater(root.sync)
    Component.onCompleted: if (ready)
        Qt.callLater(root.sync)

    function sync() {
        if (!root.enabled || !root.ready)
            return;
        const previous = root.applied;
        const current = root.mode;
        if (previous === current)
            return;
        root.applied = current;
        if (current === 'float') {
            root.run([Rules.ruleCommand(!!root.compositor.usingLua)]);
            // Only a change made while Pentad runs lifts open windows; a start in floating mode
            // leaves the windows the user arranged since.
            if (previous === 'tile')
                root.readClients('lift');
        } else if (previous === 'float') {
            root.run([['hyprctl', 'reload']]);
            root.readClients('tile');
        }
    }
    function applyRule() {
        if (root.enabled && root.ready && root.mode === 'float')
            root.run([Rules.ruleCommand(!!root.compositor.usingLua)]);
    }

    // ---- reading windows ----

    function readClients(purpose) {
        if (root.reader.running)
            root.reader.queued = purpose;
        else {
            root.reader.purpose = purpose;
            root.reader.running = true;
        }
    }
    property Process reader: Process {
        property string purpose: ''
        property string queued: ''
        command: ['hyprctl', 'clients', '-j']
        stdout: StdioCollector {
            id: readerOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            const text = String(readerOut.text || '');
            const purpose = root.reader.purpose;
            if (code === 0 && text.length <= 4 * 1024 * 1024) {
                const usingLua = !!root.compositor.usingLua;
                if (purpose === 'lift') {
                    const addresses = Rules.tiledWindows(text).slice(0, 200);
                    root.lifted = root.lifted.concat(addresses.filter(address => root.lifted.indexOf(address) < 0));
                    root.run(addresses.map(address => Rules.floatCommand(address, true, usingLua)));
                } else if (purpose === 'tile') {
                    const addresses = Rules.windowsToTile(root.lifted, text);
                    root.lifted = [];
                    root.run(addresses.map(address => Rules.floatCommand(address, false, usingLua)));
                }
            } else if (code !== 0) {
                root.lastError = 'Could not read Hyprland\'s windows.';
            }
            if (root.reader.queued) {
                root.reader.purpose = root.reader.queued;
                root.reader.queued = '';
                Qt.callLater(() => root.reader.running = true);
            }
        }
    }

    // ---- running commands, one at a time ----

    property var queue: []
    function run(commands) {
        root.queue = root.queue.concat(commands.filter(argv => argv && argv.length > 0));
        root.next();
    }
    function next() {
        if (root.writer.running || root.queue.length === 0)
            return;
        root.writer.command = root.queue[0];
        root.queue = root.queue.slice(1);
        root.writer.running = true;
    }
    property Process writer: Process {
        stdout: StdioCollector {
            id: writerOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            const text = String(writerOut.text || '').trim();
            const ok = code === 0 && text.split(/\s+/).every(word => word === '' || word.toLowerCase() === 'ok');
            root.lastError = ok ? '' : (text.slice(0, 200) || 'Hyprland did not take the window rule.');
            Qt.callLater(root.next);
        }
    }

    // A config reload drops runtime rules; floating mode adds its rule again.
    property Connections hyprEvents: Connections {
        target: root.compositor
        enabled: root.enabled
        function onRawEvent(event) {
            if (event && event.name === 'configreloaded')
                Qt.callLater(root.applyRule);
        }
    }

    Component.onDestruction: {
        root.queue = [];
        if (root.reader.running)
            root.reader.signal(9);
        if (root.writer.running)
            root.writer.signal(9);
    }
}
