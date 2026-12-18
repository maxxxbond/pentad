import QtQuick
import "../logic/live-lists.mjs" as LiveLists

// Private networks (Tailscale with its devices and exit nodes, Mullvad, NetBird, Cloudflare WARP) and
// the connection check, through tools/pentad_vpn.py. Every program is optional: one that is not
// installed reads as null. Nothing runs until a view acquires the service; while held, a status read
// repeats every 5 s. Preview runs nothing and safe mode only reads.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false
    // Tests answer requests here instead of the helper: function(payload, done).
    property var backendOverride: null
    // The helper's status reply: { tailscale, mullvad, netbird, warp }, or null before the first read.
    property var status: null
    // The last check: { device, steps }, or null.
    property var checkResult: null
    property bool checking: false
    // The provider an action runs for ("tailscale", "mullvad", …), or "".
    property string busy: ""
    // The last failed action: { provider, reason }, or null.
    property var failure: null
    // The value last copied, shown as "Copied" for a moment.
    property string copied: ""
    property var writeText: null
    property var consumers: []
    readonly property bool live: consumers.length > 0 && !preview
    signal commandFinished(string requestId, var result)
    property int serial: 0

    function acquire(owner) {
        if (!owner || consumers.indexOf(owner) >= 0) return;
        consumers = consumers.concat([owner]);
        if (consumers.length === 1) refresh();
    }
    function release(owner) {
        if (consumers.indexOf(owner) >= 0) consumers = consumers.filter(function(item) { return item !== owner; });
    }

    function request(payload, done) {
        if (backendOverride) { backendOverride(payload, done); return; }
        if (preview) { Qt.callLater(function() { done({ ok: false, reason: "preview" }); }); return; }
        const component = Qt.createComponent("SystemRequest.qml");
        if (component.status !== Component.Ready) { Qt.callLater(function() { done({ ok: false, reason: "unavailable" }); }); return; }
        const worker = component.createObject(root, {
            helperPath: root.config.helperPath.replace(/pentad-files\.py$/, "pentad_vpn.py"),
            payload: payload,
            timeout: 40000
        });
        if (!worker) { Qt.callLater(function() { done({ ok: false, reason: "unavailable" }); }); return; }
        worker.finished.connect(function(reply) {
            let result;
            try { result = JSON.parse(reply); } catch (error) { result = null; }
            done(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }

    // One status read at a time; a request that lands meanwhile asks for one more afterwards.
    property bool reading: false
    property bool readAgain: false
    function refresh() {
        if (reading) { readAgain = true; return; }
        reading = true;
        request({ operation: "status" }, function(result) {
            // The same reply every 5 s keeps the old value, so the device and peer rows are not rebuilt.
            if (result && result.ok && LiveLists.signature(result) !== LiveLists.signature(root.status)) root.status = result;
            root.reading = false;
            if (root.readAgain) { root.readAgain = false; root.refresh(); }
        });
    }

    function act(provider, action, node) {
        const requestId = "private-" + (++serial);
        if (busy || (!backendOverride && (preview || safeMode))) {
            Qt.callLater(function() {
                root.commandFinished(requestId, { ok: false, reason: root.busy ? "busy" : root.preview ? "preview" : "safe-mode" });
            });
            return requestId;
        }
        busy = provider;
        failure = null;
        const payload = { operation: "action", provider: provider, action: action };
        if (action === "exit-node") payload.node = node || "";
        request(payload, function(result) {
            root.busy = "";
            root.failure = result.ok ? null : { provider: provider, reason: result.reason || "failed" };
            root.commandFinished(requestId, result);
            root.refresh();
        });
        return requestId;
    }
    function setActive(provider, on) { return act(provider, on ? "on" : "off"); }
    function setExitNode(ip) { return act("tailscale", "exit-node", ip); }

    function check() {
        if (checking) return;
        checking = true;
        request({ operation: "check" }, function(result) {
            root.checking = false;
            root.checkResult = result && result.ok ? result : { device: "", steps: [], failed: true };
        });
    }

    function copyText(value, done) {
        if (!value || preview || safeMode || !writeText) return false;
        return writeText(String(value), function(reply) {
            if (reply && reply.ok === true) {
                root.copied = String(value);
                copiedReset.restart();
            }
            if (done) done(reply);
        });
    }
    property Timer copiedReset: Timer {
        interval: 1600
        onTriggered: root.copied = ""
    }
    property Timer poller: Timer {
        interval: 5000
        repeat: true
        running: root.live
        onTriggered: root.refresh()
    }
}
