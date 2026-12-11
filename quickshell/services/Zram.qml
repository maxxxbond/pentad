import QtQuick
import "../logic/zram.mjs" as Rules

// Compressed memory (zram swap) through tools/pentad_zram.py, for Settings → System → Memory.
// Nothing runs until something acquires it; while held it re-reads every 10 seconds, so the page
// shows how much zram holds. Changes ask for the administrator password through Pentad's polkit
// dialog. Preview shows a sample and runs nothing; safe mode only reads.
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

    function request(payload, timeout, done) {
        if (backendOverride) { backendOverride(payload, done); return; }
        if (preview) { Qt.callLater(function() { done({ ok: false, reason: "preview" }); }); return; }
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready && root.config && root.config.helperPath
            ? component.createObject(root, {
                helperPath: root.config.helperPath.replace(/pentad-files\.py$/, "pentad_zram.py"),
                payload: payload,
                timeout: timeout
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
        request({ operation: "status" }, 15000, function(result) {
            root.state = Rules.parseStatus(result);
            root.reading = false;
            if (root.readAgain) { root.readAgain = false; root.refresh(); }
        });
    }

    // Changes report through commandFinished and re-read zram afterwards. The helper may install
    // zram-generator and wait for a swapoff, so a change gets three minutes.
    function write(payload) {
        const requestId = "zram-" + (++serial);
        if (busy !== "" || (!backendOverride && (preview || safeMode))) {
            const reason = busy !== "" ? "busy" : preview ? "preview" : "safe-mode";
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: reason }); });
            return requestId;
        }
        busy = requestId;
        request(payload, 180000, function(result) {
            root.busy = "";
            root.commandFinished(requestId, result);
            root.refresh();
        });
        return requestId;
    }
    // Turns zram on at this size ("quarter", "half", "full"), or resizes it.
    function setSize(size) { return write({ operation: "set", size: size }); }
    function turnOff() { return write({ operation: "off" }); }

    property Timer poll: Timer {
        interval: 10000
        repeat: true
        running: root.held && !root.preview && root.busy === ""
        onTriggered: root.refresh()
    }
}
