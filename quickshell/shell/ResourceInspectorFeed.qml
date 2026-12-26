pragma ComponentBehavior: Bound
import QtQuick
import "../logic/resource-sampling.mjs" as Sampling

// One visible inspector owns its one sampler and its bounded, in-memory history.
// No PID data leaves this window. A replaced process may drain an old line while
// stopping; the generation gate prevents a response for GPU A appearing on GPU B.
QtObject {
    id: feed
    required property string helperDir
    property string route: ""
    property bool shown: false
    property bool paused: false
    property bool samplingAllowed: true
    readonly property string wantedKey: shown && !paused && samplingAllowed && helperDir
        ? Sampling.streamKey(route) : ""
    property var history: []
    property var gpuReport: null
    property string error: ""
    // Delivery state, independent of the retained measurements. An old report
    // remains inspectable but never certifies that a new stream is live.
    property string streamState: "inactive"
    readonly property int staleAfterMs: 8000
    property var stream: null
    required property Component streamFactory
    property int generation: 0
    property bool initialized: false

    function stopStream() {
        ++generation;
        firstDataDeadline.stop();
        if (!stream) return;
        const old = stream;
        stream = null;
        old.halt();
        old.destroy();
    }
    function syncStream() {
        if (!initialized) return;
        stopStream();
        error = "";
        streamState = "inactive";
        const key = wantedKey;
        if (!key) return;
        streamState = "waiting";
        firstDataDeadline.interval = staleAfterMs;
        const ticket = generation;
        let terminalUnavailable = false;
        let lastPacketTime = -1;
        let ended = false;
        const source = streamFactory.createObject(feed, { key, helperDir: helperDir });
        if (!source) {
            error = "Resource sampling is unavailable";
            streamState = "failed";
            return;
        }
        stream = source;
        source.lineReady.connect(function(line) {
            if (ended || ticket !== feed.generation || feed.wantedKey !== key) return;
            const report = Sampling.decodeReport(line, key);
            if (!report) {
                feed.error = "Unable to read resource counters";
                feed.streamState = "failed";
                return;
            }
            const previous = key === "system" ? feed.history[feed.history.length - 1] : feed.gpuReport;
            // Do not renew freshness when the same packet is repeated, including
            // when resuming the same key with the previous history retained.
            if (report.time === lastPacketTime || (previous && report.time === previous.time)) return;
            lastPacketTime = report.time;
            terminalUnavailable = key !== "system" && report.status === "unavailable";
            if (key === "system") feed.history = Sampling.appendReport(feed.history, report);
            else feed.gpuReport = report;
            const age = Date.now() - report.time;
            if (age >= feed.staleAfterMs || age < -1000) {
                feed.streamState = "failed";
                feed.error = "Resource counters are not responding";
                return;
            }
            firstDataDeadline.interval = Math.max(1, feed.staleAfterMs - Math.max(0, age));
            firstDataDeadline.restart();
            feed.streamState = "sampling";
            feed.error = "";
        });
        source.ended.connect(function(code) {
            if (ticket !== feed.generation || ended) return;
            ended = true;
            firstDataDeadline.stop();
            if (code === 0 && terminalUnavailable) feed.streamState = "unavailable";
            else {
                feed.streamState = "failed";
                feed.error = "Resource sampling stopped";
            }
        });
        firstDataDeadline.start();
        source.begin();
    }
    // Clear per-card evidence on card changes, including while paused. Keep the
    // selected card's last evidence on pause; a different card must start empty.
    onRouteChanged: if (gpuReport && "gpu:" + gpuReport.deviceId !== route) gpuReport = null
    onWantedKeyChanged: syncStream()
    property Timer firstDataDeadline: Timer {
        interval: feed.staleAfterMs
        onTriggered: if (feed.wantedKey) {
            feed.streamState = "failed";
            feed.error = "Resource counters are not responding";
        }
    }
    Component.onCompleted: {
        initialized = true;
        syncStream();
    }
    Component.onDestruction: {
        initialized = false;
        stopStream();
    }
}
