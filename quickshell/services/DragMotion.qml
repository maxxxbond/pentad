pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/hypr-plugin.mjs" as Rules

// One independent loader and crash guard per Hyprland drag plugin.
// Disabling an effect must not unload the Ring's gesture observer.
QtObject {
    id: root
    property var config
    property string pluginName: 'drag-motion'
    property string setting: 'dragMotion'
    property bool supported: true
    property bool preview: false
    property bool safeMode: false

    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_hypr_plugin.py') : ''
    readonly property bool active: supported && !preview && !safeMode && helperPath !== '' && !!config && config.settled === true
    readonly property bool wanted: !!config && !!config.documents && !!config.documents.interface
        && config.documents.interface[root.setting] === true
    property var status: Rules.idle()
    property bool busy: false
    property var dependencyPlan: Rules.emptyDependencyPlan()
    property bool resolving: false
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
        if (!root.wanted && !root.everLoaded) {
            root.status = Rules.idle(); root.dependencyPlan = Rules.emptyDependencyPlan(); return;
        }
        root.busy = true;
        root.dirty = false;
        healthyTimer.stop();
        const enabling = root.wanted;
        root.dependencyPlan = Rules.emptyDependencyPlan();
        if (enabling) root.status = Rules.working();
        // A first build compiles C++ and can take a few minutes on a slow machine.
        root.request({ operation: enabling ? 'enable' : 'disable', plugin: root.pluginName, force: force === true },
            enabling ? 660000 : 20000, function (reply) {
            root.busy = false;
            root.status = Rules.fromReply(reply);
            root.dependencyPlan = Rules.dependencyPlanFromReply(reply);
            if (root.status.phase === 'on') { root.everLoaded = true; healthyTimer.restart(); }
            if (root.status.phase === 'off') root.everLoaded = false;
            if (root.dirty || root.wanted !== enabling) root.apply(false);
        });
    }
    function retry() { root.apply(true); }

    // Only the explicit Settings action reaches this operation. The helper computes the
    // package list again; there is no package input from QML and no automatic privilege prompt.
    function resolveDependencies() {
        if (!root.active || !root.wanted || root.busy || !root.dependencyPlan.canInstall) return;
        root.resolving = true;
        root.busy = true;
        root.dirty = false;
        const previousPlan = root.dependencyPlan;
        root.status = Rules.working();
        root.request({ operation: 'resolve-dependencies', plugin: root.pluginName }, 750000, function (reply) {
            root.resolving = false;
            root.busy = false;
            const rechecked = Rules.dependencyPlanFromReply(reply);
            root.dependencyPlan = rechecked.reason ? rechecked : previousPlan;
            if (!root.active) { root.status = Rules.idle(); return; }
            if (!root.wanted) { root.apply(false); return; }
            if (reply.ok === true && rechecked.reason === 'ready') {
                // A normal enable re-checks prerequisites and the crash guard.
                root.apply(false);
                return;
            }
            root.status = Rules.fromReply(reply);
        });
    }

    onWantedChanged: Qt.callLater(root.apply, false)
    onActiveChanged: if (active && wanted) Qt.callLater(root.apply, false)

    property Timer healthyTimer: Timer {
        interval: Rules.HEALTHY_AFTER_MS
        onTriggered: if (root.status.phase === 'on') root.request({ operation: 'healthy', plugin: root.pluginName }, 10000, function () {})
    }
}
