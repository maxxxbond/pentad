pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../logic/hotkeys.mjs" as Model
import "../logic/tool-catalog.mjs" as Tools

// The hotkey registry at runtime (logic/hotkeys.mjs). It reads Hyprland's binds, works out what
// must change so each action has the key the user chose (or its default, when that key is free)
// and applies it with `hyprctl eval` (Lua config) or `hyprctl --batch` (hyprland.conf). Hyprland
// forgets runtime binds when it reloads its config, so a reload applies them again. Nothing is
// written to the user's Hyprland files.
//
// Preview and safe mode never run hyprctl; the page still shows the keys.
QtObject {
    id: root
    required property var config
    property var plugins: null
    property var settings: null
    property bool preview: false
    property bool safeMode: false
    readonly property bool enabled: !preview && !safeMode
    // Optional features this shell has; an action that needs a missing one is left out.
    readonly property var available: ({
            layoutEdit: !!settings && typeof settings.toggleLayoutEdit === 'function'
        })
    readonly property var actions: Model.allActions(Tools.toolEntries(plugins ? plugins.catalog : ({})), available)
    readonly property var groups: Model.GROUPS
    readonly property var document: config.documents.hotkeys || Model.defaults
    readonly property var effective: Model.effectiveKeys(actions, document, config.documents)
    // Hyprland's binds as `hyprctl binds -j` lists them; [] until read.
    property var binds: []
    property bool bindsRead: false
    readonly property var current: Model.plan(actions, effective, binds, !!Hyprland.usingLua)
    // { id: { state, combo, label? } }, see Model.plan.
    readonly property var status: current.status
    property string lastError: ''
    property bool applying: false
    // Applies in a row without a change from outside; stops a command that keeps failing from looping.
    property int attempts: 0
    property string pendingSave: ''
    // An action fired: shell/FeatureShortcuts.qml runs it.
    signal triggered(string id)

    onCurrentChanged: schedule()
    Component.onCompleted: if (enabled && config.settled)
        read()
    onEnabledChanged: if (enabled)
        read()

    property Connections settledWatch: Connections {
        target: root.config
        function onSettledChanged() {
            if (root.enabled && root.config.settled)
                root.read();
        }
        function onCommandFinished(id, result) {
            if (id !== root.pendingSave)
                return;
            root.pendingSave = '';
            root.lastError = result && result.ok ? '' : (result && (result.message || result.reason)) || 'failed';
        }
    }

    function keyFor(id) {
        const entry = effective[id];
        return entry ? entry.combo : '';
    }
    function isExplicit(id) {
        return !!effective[id] && effective[id].explicit;
    }
    function conflictFor(id, combo) {
        return Model.conflictFor(id, combo, actions, effective, binds);
    }
    function save(doc) {
        if (!enabled && !preview)
            return;
        attempts = 0;
        pendingSave = config.save('hotkeys', doc);
    }
    // `combo` '' turns the action off. Another Pentad action on the same key gives it up, so two
    // actions never share one; returns that action's label ('' when there was none).
    function set(id, combo) {
        let doc = Model.withKey(document, id, combo);
        const clash = combo ? conflictFor(id, combo) : null;
        if (clash && clash.kind === 'pentad')
            doc = Model.withKey(doc, clash.id, '');
        save(doc);
        return clash && clash.kind === 'pentad' ? clash.label : '';
    }
    function reset(id) {
        save(Model.withKey(document, id, null));
    }
    function resetAll() {
        save(Model.defaults);
    }
    function trigger(id) {
        triggered(id);
    }

    function read() {
        if (!enabled || reader.running)
            return;
        reader.running = true;
    }
    function schedule() {
        if (!enabled || !bindsRead || applying)
            return;
        if (current.lines.length === 0) {
            attempts = 0;
            return;
        }
        if (attempts >= 2)
            return;
        applyTimer.restart();
    }
    function apply() {
        if (!enabled || applying || current.lines.length === 0)
            return;
        const argv = Model.commands(current.lines, !!Hyprland.usingLua);
        if (!argv.length)
            return;
        attempts++;
        applying = true;
        writer.command = argv[0];
        writer.running = true;
    }

    property Timer applyTimer: Timer {
        interval: 150
        onTriggered: root.apply()
    }

    property Process reader: Process {
        command: ['hyprctl', 'binds', '-j']
        stdout: StdioCollector {
            id: readOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            if (code !== 0) {
                root.lastError = 'Could not read Hyprland\'s key bindings.';
                return;
            }
            const text = String(readOut.text || '');
            if (text.length > 1024 * 1024)
                return;
            try {
                const list = JSON.parse(text);
                root.binds = Array.isArray(list) ? list.slice(0, 2000) : [];
                root.bindsRead = true;
                root.schedule();
            } catch (error) {
                root.lastError = 'Could not read Hyprland\'s key bindings.';
            }
        }
    }

    property Process writer: Process {
        stdout: StdioCollector {
            id: writeOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            root.applying = false;
            const text = String(writeOut.text || '').trim();
            // hyprctl answers "ok" (once per batch command); eval reports a Lua error as text.
            const ok = code === 0 && text.split(/\s+/).every(word => word === '' || word.toLowerCase() === 'ok');
            root.lastError = ok ? '' : (text.slice(0, 200) || 'Hyprland did not take the keys.');
            root.read();
        }
    }

    // A config reload drops runtime binds and may change the user's own.
    property Connections hyprEvents: Connections {
        target: Hyprland
        enabled: root.enabled
        function onRawEvent(event) {
            if (event && event.name === 'configreloaded') {
                root.attempts = 0;
                root.read();
            }
        }
    }

    Component.onDestruction: {
        root.applyTimer.stop();
        if (root.reader.running)
            root.reader.signal(9);
        if (root.writer.running)
            root.writer.signal(9);
    }
}
