import QtQuick
import QtQml
import Quickshell.Io
import qs.theme
import "../logic/window-borders.mjs" as Rules

// Settings → Windows: window borders as Hyprland's config sets them, or in Pentad's look
// (logic/window-borders.mjs).
//
// Pentad's borders are applied at start, when the theme changes and after every
// Hyprland config reload, which drops runtime options. Going back to the user's own borders reloads
// Hyprland's config. Hyprland's files are never written. Preview runs nothing; safe mode never applies.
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
        && !!config.documentStates.theme && config.documentStates.theme.kind === 'ready'
    readonly property string style: Rules.normalizeStyle(config && config.documents && config.documents.interface ? config.documents.interface.windowBorders : '')
    readonly property string outline: String(Theme.tokens.outline)
    // Whether Pentad's borders are on now, so choosing the user's own has something to undo.
    property bool applied: false
    property string lastError: ''

    onStyleChanged: Qt.callLater(root.sync)
    onReadyChanged: Qt.callLater(root.sync)
    onOutlineChanged: Qt.callLater(root.sync)
    Component.onCompleted: Qt.callLater(root.sync)

    function sync() {
        if (!root.enabled || !root.ready)
            return;
        if (root.style === 'pentad') {
            root.applied = true;
            // Only the newest colour matters: what still waits is replaced.
            root.queue = Rules.borderCommands(root.outline, !!root.compositor.usingLua);
            root.next();
        } else if (root.applied) {
            root.applied = false;
            root.queue = [['hyprctl', 'reload']];
            root.next();
        }
    }

    // ---- running commands, one at a time ----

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
            root.lastError = code === 0 && (text === '' || text.toLowerCase() === 'ok') ? ''
                : (text.slice(0, 200) || 'Hyprland did not take the window borders.');
            Qt.callLater(root.next);
        }
    }

    property Connections hyprEvents: Connections {
        target: root.compositor
        enabled: root.enabled
        function onRawEvent(event) {
            if (event && event.name === 'configreloaded')
                Qt.callLater(root.sync);
        }
    }

    Component.onDestruction: {
        root.queue = [];
        if (root.writer.running)
            root.writer.signal(9);
    }
}
