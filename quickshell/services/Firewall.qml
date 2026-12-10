import QtQuick
import "../logic/firewall.mjs" as Rules

// firewalld through tools/pentad_firewall.py, for Settings → Network → Firewall and for cards a closed
// firewall breaks (the phone on the send card). Nothing runs until something acquires it; while held it
// re-reads every half minute. Changes ask for the administrator password through Pentad's polkit dialog.
// Preview shows a sample firewall and runs nothing; safe mode only reads.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false
    // Tests answer requests here instead of the helper: function(payload, done).
    property var backendOverride: null
    property var state: preview ? Rules.sampleState() : ({ kind: "unavailable", reason: "starting" })
    property var consumers: ({})
    readonly property bool held: Object.keys(consumers).length > 0
    property int serial: 0
    // The id of the change on its way, so a second click waits for the first.
    property string busy: ""
    signal commandFinished(string requestId, var result)

    function acquire(id) {
        if (!id || consumers[id]) return;
        const next = Object.assign({}, consumers);
        next[id] = true;
        consumers = next;
        refresh();
    }
    function release(id) {
        if (!id || !consumers[id]) return;
        const next = Object.assign({}, consumers);
        delete next[id];
        consumers = next;
    }

    function request(payload, done) {
        if (backendOverride) { backendOverride(payload, done); return; }
        if (preview) { Qt.callLater(function() { done({ ok: false, reason: "preview" }); }); return; }
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready && root.config && root.config.helperPath
            ? component.createObject(root, {
                helperPath: root.config.helperPath.replace(/pentad-files\.py$/, "pentad_firewall.py"),
                payload: payload
            }) : null;
        if (!worker) { Qt.callLater(function() { done({ ok: false, reason: "unavailable" }); }); return; }
        worker.finished.connect(function(reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }

    // One status read at a time; a change that lands meanwhile asks for one more afterwards.
    property bool reading: false
    property bool readAgain: false
    function refresh() {
        if (preview && !backendOverride) return;
        if (reading) { readAgain = true; return; }
        reading = true;
        request({ operation: "status" }, function(result) {
            root.state = Rules.parseStatus(result);
            root.reading = false;
            if (root.readAgain) { root.readAgain = false; root.refresh(); }
        });
    }

    // Changes report through commandFinished and re-read the firewall afterwards.
    function write(payload) {
        const requestId = "firewall-" + (++serial);
        if (busy !== "" || (!backendOverride && (preview || safeMode))) {
            const reason = busy !== "" ? "busy" : preview ? "preview" : "safe-mode";
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: reason }); });
            return requestId;
        }
        busy = requestId;
        request(payload, function(result) {
            root.busy = "";
            root.commandFinished(requestId, result);
            root.refresh();
        });
        return requestId;
    }
    // Lets an app from Rules.APPS in (or out) on the current network.
    function setApp(id, enabled) {
        const entry = Rules.app(id);
        if (!entry) return "";
        return entry.service ? write({ operation: "service", service: entry.service, enabled: enabled })
            : write({ operation: "ports", ports: entry.ports, enabled: enabled });
    }
    function allow(id) { return setApp(id, true); }
    function setService(service, enabled) { return write({ operation: "service", service: service, enabled: enabled }); }
    function setPorts(ports, enabled) { return write({ operation: "ports", ports: ports, enabled: enabled }); }
    function setZone(zone) { return write({ operation: "zone", zone: zone }); }
    function setRunning(enabled) { return write({ operation: "running", enabled: enabled }); }
    // Installs the polkit rule that lets the user read the rules, so reading stops needing a password.
    function reveal() { return write({ operation: "reveal" }); }

    property Timer poll: Timer {
        interval: 30000
        repeat: true
        running: root.held && !root.preview
        onTriggered: root.refresh()
    }
}
