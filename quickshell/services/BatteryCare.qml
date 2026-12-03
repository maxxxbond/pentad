pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Wayland
import "../logic/battery-care.mjs" as Rules

// Battery care, on top of services.power's battery reading:
// - warnings at 20, 10 and 5 percent while discharging, once each per discharge (interface.batteryWarnings);
// - on battery only, the screens turn off after interface.batteryScreenOff minutes without input, and
//   come back on the next input. hypridle's own timers stay as they are; this only adds a shorter one;
// - UPower's charge limit (tools/pentad_battery.py), read when Settings asks and switched from there.
// Preview and safe mode do none of it.
QtObject {
    id: root
    property var config
    property var power
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool warningsOn: documentValue.batteryWarnings !== false
    readonly property int screenOffSeconds: Rules.screenOffSeconds(documentValue.batteryScreenOff)
    readonly property var battery: power && power.state && power.state.kind === "ready" ? power.state.value.battery : null
    readonly property bool discharging: !!battery && battery.state === "discharging"
    readonly property bool active: !preview && !safeMode
    property string warned: ""
    property bool screensOff: false

    property var limit: Rules.parseLimit(null)
    property bool limitBusy: false
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_battery.py') : ''

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }

    function evaluate() {
        const next = Rules.step(root.battery, root.warned);
        root.warned = next.warned;
        if (!next.warn || !root.active || !root.warningsOn) return;
        const message = Rules.warningMessage(next.warn.id, root.battery.percent, root.t);
        Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=battery-caution",
            "--urgency=" + message.urgency, "--", message.title, message.body]);
    }
    onBatteryChanged: evaluate()

    function setScreens(on) {
        if (root.screensOff === !on) return;
        root.screensOff = !on;
        Quickshell.execDetached(Rules.dpmsCommand(on));
    }
    // Plugging in while the screens are off from here wakes them; hypridle handles AC from then on.
    onDischargingChanged: if (!discharging && screensOff) setScreens(true)

    property IdleMonitor batteryIdle: IdleMonitor {
        enabled: root.active && root.discharging && root.screenOffSeconds > 0
        timeout: Math.max(1, root.screenOffSeconds)
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && enabled) root.setScreens(false);
            else if (!isIdle) root.setScreens(true);
        }
    }

    function request(payload, done) {
        if (!root.active || root.helperPath === "") {
            Qt.callLater(() => done({ ok: false, reason: root.preview ? "preview" : "unavailable" }));
            return;
        }
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: 30000 }) : null;
        if (!worker) {
            Qt.callLater(() => done({ ok: false, reason: "unavailable" }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }
    function refreshLimit() {
        if (root.limitBusy) return;
        root.limitBusy = true;
        request({ operation: "status" }, function (reply) {
            root.limitBusy = false;
            root.limit = Rules.parseLimit(reply);
        });
    }
    // done(result) gets the helper's reply; the reading updates either way.
    function setLimit(enabled, done) {
        const finish = typeof done === "function" ? done : function () {};
        if (root.limitBusy) { Qt.callLater(() => finish({ ok: false, reason: "busy" })); return; }
        root.limitBusy = true;
        request({ operation: "set-limit", enabled: enabled === true }, function (reply) {
            root.limitBusy = false;
            if (reply.ok === true) root.limit = Rules.parseLimit(reply);
            finish(reply);
        });
    }
}
