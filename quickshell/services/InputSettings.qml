pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/input-settings.mjs" as Rules

// Keyboard, mouse and touchpad options for Settings → Input.
//
// `live` holds what Hyprland reports now (`hyprctl getoption input:<key> -j`, read when the page
// opens); `overrides` are the options the user changed, kept in input.json. Overrides are applied at
// start, whenever input.json changes and after every Hyprland config reload. Removing one reloads
// Hyprland so its own value comes back, and the remaining overrides are applied again after that.
// Hyprland's configuration files are never written. Preview mode reads and runs nothing; safe mode
// reads but never applies.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property bool preview: false
    property bool safeMode: false

    property var live: ({})
    property var devices: ({
            keyboard: true,
            mouse: true,
            touchpad: preview
        })
    property bool reading: false
    property string lastError: ''
    readonly property var document: config && config.documents && config.documents.input ? config.documents.input : ({})
    readonly property var overrides: document.overrides || ({})
    // Each touchpad gesture's switch (logic/input-settings.mjs `gestures`), fallbacks filled in.
    readonly property var gestures: Rules.gestureStates(document.gestures)
    readonly property bool ready: !!config && !!config.documentStates && !!config.documentStates.input && config.documentStates.input.kind === 'ready'
    // What was last sent to Hyprland, to tell a removed override from an unchanged one.
    property var applied: ({})
    property var appliedGestures: ({})

    function value(key) {
        return Rules.valueOf(key, root.overrides, root.live);
    }
    function overridden(key) {
        return Object.prototype.hasOwnProperty.call(root.overrides, key);
    }

    // Several keys change together for layouts (kb_layout and kb_variant).
    function set(values) {
        let next = root.overrides;
        for (const key in values)
            next = Rules.withOverride(next, key, values[key]);
        return root.save(next);
    }
    function reset(keys) {
        let next = root.overrides;
        for (const key of keys)
            next = Rules.withOverride(next, key, undefined);
        return root.save(next);
    }
    function save(overrides, gestures) {
        if (!root.config || root.preview) {
            root.live = Object.assign({}, root.live, overrides);
            return '';
        }
        return root.config.save('input', {
            schemaVersion: 1,
            overrides: overrides,
            gestures: gestures === undefined ? (root.document.gestures || {}) : gestures
        });
    }
    function setGesture(id, on) {
        if (!Rules.gesture(id))
            return '';
        const next = Object.assign({}, root.document.gestures || {});
        next[id] = on === true;
        return root.save(root.overrides, next);
    }

    // ---- applying ----

    function sync() {
        if (!root.ready || root.preview || root.safeMode || !root.compositor.capabilities.runtimeConfig)
            return;
        const previous = root.applied;
        const current = root.overrides;
        root.applied = current;
        const removed = Object.keys(previous).some(key => !(key in current));
        const gesturesBefore = root.appliedGestures;
        const gesturesNow = root.gestures;
        root.appliedGestures = gesturesNow;
        const gestureOff = Object.keys(gesturesBefore).some(key => gesturesBefore[key] && !gesturesNow[key]);
        if (removed || gestureOff) {
            // Hyprland's own values come back with a reload; configreloaded applies the rest again.
            root.queue = root.queue.concat([['hyprctl', 'reload']]);
        } else {
            const changed = {};
            for (const key in current)
                if (previous[key] !== current[key])
                    changed[key] = current[key];
            root.queue = root.queue.concat(Rules.commands(changed, !!root.compositor.usingLua));
            const added = {};
            for (const key in gesturesNow)
                if (gesturesNow[key] && !gesturesBefore[key])
                    added[key] = true;
            root.queue = root.queue.concat(Rules.gestureCommands(added, !!root.compositor.usingLua));
        }
        root.next();
    }
    function applyAll() {
        if (!root.ready || root.preview || root.safeMode || !root.compositor.capabilities.runtimeConfig)
            return;
        root.applied = root.overrides;
        root.appliedGestures = root.gestures;
        root.queue = root.queue.concat(Rules.commands(root.overrides, !!root.compositor.usingLua))
            .concat(Rules.gestureCommands(root.gestures, !!root.compositor.usingLua));
        root.next();
    }

    onOverridesChanged: Qt.callLater(root.sync)
    onGesturesChanged: Qt.callLater(root.sync)
    onReadyChanged: if (ready)
        Qt.callLater(root.applyAll)

    property var queue: []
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
            if (code !== 0 || (text !== '' && text.toLowerCase() !== 'ok'))
                root.lastError = text || 'failed';
            else
                root.lastError = '';
            if (root.queue.length === 0)
                root.settle.restart();
            Qt.callLater(root.next);
        }
    }
    property Timer settle: Timer {
        interval: 300
        onTriggered: root.refresh()
    }

    // ---- reading ----

    property var pending: []
    function refresh() {
        if (root.preview) {
            root.live = Object.assign({}, root.live, {
                kb_layout: 'us,ua',
                kb_variant: '',
                kb_options: 'grp:alt_shift_toggle',
                repeat_delay: 300,
                repeat_rate: 40
            });
            root.devices = {
                keyboard: true,
                mouse: true,
                touchpad: true
            };
            return;
        }
        if (root.reading || !root.compositor.capabilities.runtimeConfig)
            return;
        root.reading = true;
        root.found = {};
        root.pending = Rules.options.map(item => item.key);
        root.readNext();
    }
    property var found: ({})
    function readNext() {
        if (root.pending.length === 0) {
            root.live = root.found;
            root.devicesReader.running = true;
            return;
        }
        const key = root.pending[0];
        root.reader.key = key;
        root.reader.command = ['hyprctl', 'getoption', 'input:' + key, '-j'];
        root.reader.running = true;
    }
    property Process reader: Process {
        property string key: ''
        stdout: StdioCollector {
            id: readerOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            if (code === 0) {
                const value = Rules.parseOption(root.reader.key, readerOut.text);
                if (value !== undefined)
                    root.found[root.reader.key] = value;
            }
            root.pending = root.pending.slice(1);
            Qt.callLater(root.readNext);
        }
    }
    property Process devicesReader: Process {
        command: ['hyprctl', 'devices', '-j']
        stdout: StdioCollector {
            id: devicesOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            if (code === 0)
                root.devices = Rules.devicesFrom(devicesOut.text);
            root.reading = false;
        }
    }

    property Connections events: Connections {
        target: root.compositor
        enabled: !root.preview
        function onRawEvent(event) {
            if (event && event.name === 'configreloaded')
                Qt.callLater(root.applyAll);
        }
    }
}
