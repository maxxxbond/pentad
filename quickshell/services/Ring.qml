pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import "../logic/ring.mjs" as Model

// The Ring at runtime (logic/ring.mjs): whether it is open, what its pieces are (the `ring` config
// document) and what a chosen piece does. shell/RingHost.qml shows it under the pointer; the
// hotkey registry opens it with a key or a mouse button (shell/FeatureShortcuts.qml).
//
// A piece runs after the ring has left the screen, so a capture does not catch it and the window
// the person was in has the keyboard again. Preview and safe mode open the ring and run nothing.
QtObject {
    id: root
    required property var config
    property bool hyprlandBackend: false
    readonly property DragMotion dragPlugin: DragMotion {
        config: root.config
        preview: root.preview
        safeMode: root.safeMode
        supported: root.hyprlandBackend
        pluginName: 'drag-ring'
        setting: 'dragRing'
    }
    property var hotkeys: null
    property var hyprland: null
    property bool preview: false
    property bool safeMode: false
    readonly property bool writable: !preview && !safeMode && !config.preview

    readonly property var document: config.documents.ring || Model.defaults
    readonly property var slots: Model.slotsOf(document)
    // The registry actions a piece may run.
    readonly property var actions: Model.ringActions(hotkeys ? hotkeys.actions : [])
    readonly property bool sendsKeys: !!hyprland && typeof hyprland.sendShortcut === 'function' && !hyprland.foreign

    property bool visible: false
    // True while the key or button that opened the ring is still down: letting go runs the choice.
    // False once it stays open on its own, to be clicked.
    property bool dropOnly: false
    property bool held: false
    // The window that had the keyboard when the ring opened; a `keys` piece presses there.
    property var target: null
    property string pendingSave: ''
    property string lastError: ''
    // The key or button was let go; the window runs the choice under the pointer.
    signal released

    function open(hold) {
        // The key again closes the ring: one that stayed open, and one whose release never came.
        if (root.visible) {
            root.close();
            return;
        }
        root.target = root.hyprland && typeof root.hyprland.activeWindow === 'function' ? root.hyprland.activeWindow() : null;
        root.held = hold === true;
        root.visible = true;
    }
    function openDrop() {
        if (!root.writable || !root.dragPlugin.supported || !root.dragPlugin.wanted || root.visible)
            return;
        root.dropOnly = true;
        root.open(false);
    }
    function close() {
        root.visible = false;
        root.dropOnly = false;
        root.held = false;
    }
    function release() {
        if (root.visible && root.held)
            root.released();
    }

    // Runs `item` once the ring is gone.
    function run(item) {
        root.close();
        if (!item || root.preview || root.safeMode)
            return;
        later.item = item;
        later.restart();
    }
    function perform(item) {
        if (item.kind === 'action') {
            if (root.hotkeys && root.actions.some(entry => entry.id === item.id))
                root.hotkeys.trigger(item.id);
        } else if (item.kind === 'app') {
            if (item.id)
                Quickshell.execDetached(['sh', '-c', 'exec "$@" </dev/null >/dev/null 2>&1', 'sh', 'gtk-launch', '--', item.id]);
        } else if (item.kind === 'command') {
            // The person's own command line, as they typed it in Settings: a shell reads it, as it
            // would in their compositor's config.
            if (item.command)
                Quickshell.execDetached(['sh', '-c', item.command + ' </dev/null >/dev/null 2>&1']);
        } else if (item.kind === 'keys') {
            const keys = Model.sendKeys(item.combo);
            if (keys && root.sendsKeys && root.target)
                root.hyprland.sendShortcut(keys.mods, keys.key, root.target.address);
        }
    }
    property Timer runTimer: Timer {
        id: later
        property var item: null
        interval: 90
        onTriggered: {
            const item = later.item;
            later.item = null;
            if (item)
                root.perform(item);
        }
    }

    // ---- the editor ----

    function save(doc) {
        if (!root.writable)
            return false;
        root.pendingSave = root.config.save('ring', doc);
        return root.pendingSave !== '';
    }
    function setSlot(index, item) {
        try {
            return root.save(Model.withSlot(root.document, index, item));
        } catch (error) {
            root.lastError = String(error && error.message || error);
            return false;
        }
    }
    function reset() {
        return root.save({ schemaVersion: Model.SCHEMA_VERSION, slots: Model.DEFAULT_SLOTS.slice() });
    }
    property Connections saved: Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (id !== root.pendingSave)
                return;
            root.pendingSave = '';
            root.lastError = result && result.ok ? '' : (result && (result.message || result.reason)) || 'failed';
        }
    }
}
