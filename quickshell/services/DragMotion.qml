pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/hypr-plugin.mjs" as Rules

// The experimental drag motion plugin for Hyprland (native/drag-motion, tools/pentad_hypr_plugin.py).
//
// While interface.dragMotion is on, the plugin is built on this computer if needed and loaded into
// Hyprland; the icon of any drag, from any app, then leans and trails with the pointer's speed. Hyprland
// forgets plugins when it exits, so the shell loads it again at every start. Turning the setting off
// unloads it. A minute after a load the plugin is marked healthy; if Hyprland ends before that, the next
// start leaves it off ("crashed") until the person presses Try again. The shell itself never depends on
// the plugin: every failure only ends up as a line in Settings. Preview and safe mode never run it.
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false

    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_hypr_plugin.py') : ''
    readonly property bool active: !preview && !safeMode && helperPath !== '' && !!config && config.settled === true
    readonly property bool wanted: !!config && !!config.documents && !!config.documents.interface
        && config.documents.interface.dragMotion === true
    property var status: Rules.idle()
    property bool busy: false
    // A change that came in while a request was running; applied when it finishes.
    property bool dirty: false
    property bool everLoaded: false

    function request(payload, timeout, done) {
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: timeout }) : null;
        if (!worker) {
            Qt.callLater(() => done({ ok: false, reason: 'io' }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === 'object' ? result : { ok: false, reason: 'io' });
        });
        worker.running = true;
    }

    // Brings Hyprland in line with the setting. force skips the crash guard (Try again).
    function apply(force) {
        if (!root.active) return;
        if (root.busy) { root.dirty = true; return; }
        if (!root.wanted && !root.everLoaded) { root.status = Rules.idle(); return; }
        root.busy = true;
        root.dirty = false;
        healthyTimer.stop();
        const enabling = root.wanted;
        if (enabling) root.status = Rules.working();
        // A first build compiles C++ and can take a few minutes on a slow machine.
        root.request({ operation: enabling ? 'enable' : 'disable', plugin: 'drag-motion', force: force === true },
            enabling ? 660000 : 20000, function (reply) {
            root.busy = false;
            root.status = Rules.fromReply(reply);
            if (root.status.phase === 'on') { root.everLoaded = true; healthyTimer.restart(); }
            if (root.status.phase === 'off') root.everLoaded = false;
            if (root.dirty || root.wanted !== enabling) root.apply(false);
        });
    }
    function retry() { root.apply(true); }

    onWantedChanged: apply(false)
    onActiveChanged: if (active && wanted) apply(false)

    property Timer healthyTimer: Timer {
        interval: Rules.HEALTHY_AFTER_MS
        onTriggered: if (root.status.phase === 'on') root.request({ operation: 'healthy', plugin: 'drag-motion' }, 10000, function () {})
    }
}
