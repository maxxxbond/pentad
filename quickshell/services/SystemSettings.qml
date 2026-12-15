import QtQuick

// System facts and settings for the settings window, through tools/pentad_system.py. Nothing runs
// until a page asks; preview runs nothing and safe mode only reads.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false
    property var about: null
    property var time: null
    property var timezones: []
    property var defaultApps: null
    property var idle: null
    property bool idleRestartRequired: false
    property string error: ""
    property int serial: 0
    signal commandFinished(string requestId, var result)

    function request(payload, done) {
        if (preview) { Qt.callLater(function() { done({ ok: false, reason: "preview" }); }); return; }
        const component = Qt.createComponent("SystemRequest.qml");
        if (component.status !== Component.Ready) { Qt.callLater(function() { done({ ok: false, reason: "unavailable" }); }); return; }
        const worker = component.createObject(root, {
            helperPath: root.config.helperPath.replace(/pentad-files\.py$/, "pentad_system.py"),
            payload: payload
        });
        if (!worker) { Qt.callLater(function() { done({ ok: false, reason: "unavailable" }); }); return; }
        worker.finished.connect(function(reply) {
            let result;
            try { result = JSON.parse(reply); } catch (error) { result = null; }
            done(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }
    // Reopening a page can share a read. A confirmed write needs a snapshot taken after it, so
    // invalidate only that read key and replace the in-flight snapshot once it has drained.
    property var reading: ({})
    function read(operation, apply, fresh) {
        const state = reading[operation];
        if (state) {
            if (fresh === true && state !== "stale")
                reading = Object.assign({}, reading, { [operation]: "stale" });
            return;
        }
        reading = Object.assign({}, reading, { [operation]: "current" });
        request({ operation: operation }, function(result) {
            const next = Object.assign({}, root.reading);
            const stale = next[operation] === "stale";
            delete next[operation];
            root.reading = next;
            if (stale) root.read(operation, apply);
            else apply(result);
        });
    }
    function refreshAbout() { read("about", function(result) { root.about = result.ok ? result : null; }); }
    function refreshTime(fresh) { read("time", function(result) { root.time = result.ok ? result : null; }, fresh); }
    function loadTimezones() {
        if (timezones.length > 0) return;
        read("timezones", function(result) { root.timezones = result.ok ? result.timezones : []; });
    }
    function refreshDefaultApps(fresh) { read("default-apps", function(result) { root.defaultApps = result; }, fresh); }
    function refreshIdle(fresh) { read("idle", function(result) { root.idle = result; }, fresh); }
    // Writes report through commandFinished and refresh what they changed.
    function write(payload, after) {
        const requestId = "system-" + (++serial);
        if (preview || safeMode) {
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: preview ? "preview" : "safe-mode" }); });
            return requestId;
        }
        request(payload, function(result) {
            root.error = result.ok ? "" : result.reason || "failed";
            if (payload.operation === "set-idle-timeout" && result.ok && result.restartRequired)
                root.idleRestartRequired = true;
            after(result.ok === true);
            root.commandFinished(requestId, result);
        });
        return requestId;
    }
    function setTimezone(zone) { return write({ operation: "set-timezone", timezone: zone }, refreshTime); }
    function setNtp(enabled) { return write({ operation: "set-ntp", enabled: enabled }, refreshTime); }
    function setDefaultApp(category, desktopId) {
        return write({ operation: "set-default-app", category: category, desktopId: desktopId }, refreshDefaultApps);
    }
    function setIdleTimeout(action, seconds) {
        return write({ operation: "set-idle-timeout", action: action, seconds: seconds,
            revision: idle && idle.ok ? idle.revision : "" }, refreshIdle);
    }
}
