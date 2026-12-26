pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/hotkeys.mjs" as Model
import "../logic/tool-catalog.mjs" as Tools
import "../logic/compositor-binds.mjs" as Binds

// The hotkey registry at runtime (logic/hotkeys.mjs). It reads Hyprland's binds, works out what
// must change so each action has the key the user chose (or its default, when that key is free)
// and applies it with `hyprctl eval` (Lua config) or `hyprctl --batch` (hyprland.conf). Hyprland
// forgets runtime binds when it reloads its config, so a reload applies them again. Nothing is
// written to the user's Hyprland files.
//
//
// On Niri, Sway and MangoWC the compositor owns the keys, so each action becomes a bind there that
// runs `pentad hotkey <id>` (logic/compositor-binds.mjs). A running Sway takes the binds directly.
// Niri and MangoWC read them from a file in Pentad's config folder that the user's compositor
// config includes once; Pentad rewrites that file when a key changes.
//
// Preview and safe mode never run hyprctl; the page still shows the keys.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    required property var config
    property var plugins: null
    property var settings: null
    property bool preview: false
    property bool safeMode: false
    readonly property bool enabled: !preview && !safeMode
    // Hyprland takes binds while it runs; elsewhere the keys live in the compositor's own config
    // (logic/compositor-binds.mjs) and nothing is read or written here.
    readonly property bool runtime: enabled && root.compositor.capabilities.runtimeConfig
    // Optional features this shell has; an action that needs a missing one is left out.
    readonly property var available: ({
            layoutEdit: !!settings && typeof settings.toggleLayoutEdit === 'function',
            pip: root.compositor.capabilities.windowCapture === true
        })
    readonly property var actions: Model.allActions(Tools.toolEntries(plugins ? plugins.catalog : ({})), available)
    readonly property var groups: Model.GROUPS
    readonly property var document: config.documents.hotkeys || Model.defaults
    readonly property var effective: Model.effectiveKeys(actions, document, config.documents)
    // Hyprland's binds as `hyprctl binds -j` lists them; [] until read.
    property var binds: []
    property bool bindsRead: false
    readonly property var current: Model.plan(actions, effective, binds, !!root.compositor.usingLua)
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
            if (root.foreign && root.config.settled)
                root.foreignTimer.restart();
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
        if (!runtime || reader.running)
            return;
        reader.running = true;
    }
    function schedule() {
        if (!runtime || !bindsRead || applying)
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
        if (!runtime || applying || current.lines.length === 0)
            return;
        const argv = Model.commands(current.lines, !!root.compositor.usingLua);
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

    // ---- compositors that own the keys ----

    readonly property bool foreign: enabled && root.compositor.capabilities.desktop && !root.compositor.capabilities.globalShortcuts
    // The pentad command a bind runs, with the options this shell was started with.
    readonly property var launcher: {
        const cli = Quickshell.env('PENTAD_CLI');
        const options = Quickshell.env('PENTAD_CLI_ARGS');
        return cli ? [String(cli)].concat(options ? String(options).split('\n').filter(part => part !== '') : []) : ['pentad'];
    }
    readonly property var foreignEntries: foreign ? Binds.bindEntries(actions, effective) : []
    readonly property string foreignFile: foreign ? root.config.configRoot + '/' + Binds.configFileName(root.compositor.kind) : ''
    readonly property string foreignText: foreign ? Binds.configText(root.compositor.kind, foreignEntries, launcher) : ''
    // The binds a running Sway has from this session, to take back the ones that changed.
    property var swayApplied: []
    onForeignTextChanged: foreignTimer.restart()
    property Timer foreignTimer: Timer {
        interval: 200
        onTriggered: root.applyForeign()
    }
    function applyForeign() {
        if (!root.foreign || !root.config.settled || !root.foreignText)
            return;
        if (root.compositor.kind === 'sway') {
            const lines = Binds.swayUnbindLines(root.swayApplied).concat(Binds.swayLines(root.foreignEntries, root.launcher));
            root.swayApplied = root.foreignEntries;
            root.compositor.run(lines.map(line => ['swaymsg', '--', line]));
        }
        if (foreignWriter.text !== root.foreignText) {
            foreignWriter.text = root.foreignText;
            foreignFolder.running = true;
        }
    }
    property Process foreignFolder: Process {
        command: ['mkdir', '-p', root.config.configRoot]
        onExited: foreignWriter.write()
    }
    property FileView foreignWriter: FileView {
        property string text: ''
        path: root.foreignFile
        watchChanges: false
        printErrors: false
        blockLoading: false
        function write() {
            if (path && text)
                setText(text);
        }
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
        target: root.compositor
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
