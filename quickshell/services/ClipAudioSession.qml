pragma ComponentBehavior: Bound
import QtQml
import Quickshell.Io
import "../logic/clip-audio.mjs" as Audio

// Scoped to one visible clip editor. No capture is ever rewritten. The private preview is created
// on Play and leased through a pipe until the snapshot it belongs to is no longer used.
QtObject {
    id: root
    property string path: ""
    property string helpersDir: ""
    property bool enabled: false
    property bool wantsPlayback: false
    readonly property string contextKey: enabled && path ? JSON.stringify([helpersDir, path]) : ""
    property string inspectedKey: ""
    property string inspectState: "idle"
    readonly property string status: !contextKey ? "idle" : contextKey !== inspectedKey ? "reading" : inspectState
    property var inspectedTracks: []
    property string sourceId: ""
    readonly property var tracks: status === "ready" ? inspectedTracks : []
    property var levels: ({})
    property var previousLevels: ({})
    readonly property var audioMix: status === "ready" ? Audio.selection(tracks, levels) : undefined
    readonly property var route: status === "ready" ? Audio.route(tracks, levels) : ({mode:"default", ordinal:-2, gain:1})
    readonly property string mixKey: route.mode === "mix" ? JSON.stringify([contextKey, audioMix]) : ""
    property string leasedKey: ""
    property string leasedUri: ""
    property string failedKey: ""
    readonly property string mixUri: mixKey && mixKey === leasedKey ? leasedUri : ""
    readonly property bool mixFailed: !!mixKey && failedKey === mixKey
    readonly property bool holding: status === "reading" || (!!mixKey && !mixUri && !mixFailed)

    property var probe: null
    property var preview: null
    function retire(job) {
        if (!job) return;
        job.stdinEnabled = false;
        if (job.running) job.signal(15);
    }
    function stopProbe() {
        const job = probe;
        probe = null;
        retire(job);
    }
    function stopPreview() {
        const job = preview;
        preview = null;
        leasedUri = "";
        leasedKey = "";
        retire(job);
    }
    function inspect() {
        stopProbe();
        stopPreview();
        inspectedKey = contextKey;
        inspectState = !contextKey ? "idle" : !helpersDir ? "failed" : "reading";
        inspectedTracks = [];
        sourceId = "";
        levels = ({});
        previousLevels = ({});
        failedKey = "";
        if (inspectState !== "reading") return;
        probe = worker.createObject(root, {
            key: contextKey, mix: false,
            command: ["python3", "-I", helpersDir + "/pentad_replay_audio.py", "probe", path]
        });
        if (probe) probe.running = true;
        else inspectState = "failed";
    }
    function syncPreview() {
        if (preview && (preview.key !== mixKey || (!wantsPlayback && !mixUri)))
            stopPreview();
        if (!mixKey || mixFailed || !wantsPlayback || preview) return;
        preview = worker.createObject(root, {
            key: mixKey, mix: true,
            command: ["python3", "-I", helpersDir + "/pentad_replay_audio.py", "preview", path, JSON.stringify(audioMix)].concat(sourceId ? [sourceId] : [])
        });
        if (preview) preview.running = true;
        else failedKey = mixKey;
    }
    function rejectMix() {
        if (!mixUri) return;
        failedKey = mixKey;
        stopPreview();
    }
    function retry() {
        if (status === "failed") inspect();
        else {
            stopPreview();
            failedKey = "";
            syncPreview();
        }
    }
    function setLevel(index, level) {
        if (!tracks.some(track => track.index === index) || !Number.isFinite(level)) return;
        const old = Audio.gainOf(levels, index);
        const gain = Math.round(Math.max(0, Math.min(1, level)) * 100) / 100;
        if (gain === old) return;
        if (gain === 0 && old > 0) {
            const saved = Object.assign({}, previousLevels);
            saved[index] = old;
            previousLevels = saved;
        }
        const next = Object.assign({}, levels);
        next[index] = gain;
        levels = next;
    }
    function toggle(index) {
        setLevel(index, Audio.gainOf(levels, index) > 0 ? 0 : (previousLevels[index] || 1));
    }
    function received(job, value) {
        // Closing/reopening the same clip or A -> B -> A cannot adopt A's retired process.
        if (job.mix) {
            if (job !== preview || job.key !== mixKey) return;
            if (value && value.ok === true && typeof value.uri === "string" && value.uri.startsWith("file:///")) {
                leasedKey = job.key;
                leasedUri = value.uri;
            } else {
                failedKey = job.key;
                stopPreview();
            }
        } else {
            if (job !== probe || job.key !== contextKey) return;
            sourceId = value && typeof value.sourceId === "string" ? value.sourceId : "";
            const found = value && value.ok === true ? Audio.readTracks(value.tracks) : null;
            inspectedTracks = found || [];
            levels = Audio.initialLevels(inspectedTracks);
            inspectState = found === null ? "failed" : "ready";
        }
    }
    function exited(job) {
        if (job === preview) {
            if (job.key === mixKey) failedKey = job.key;
            preview = null;
            leasedUri = "";
            leasedKey = "";
        } else if (job === probe) {
            if (!job.replied && job.key === contextKey) inspectState = "failed";
            probe = null;
        }
        job.destroy();
    }
    property bool initialized: false
    onContextKeyChanged: if (initialized) inspect()
    // Coalesce binding changes and held-key repeats; never attach an obsolete URI in the meantime.
    onMixKeyChanged: previewDebounce.restart()
    onWantsPlaybackChanged: Qt.callLater(syncPreview)
    property Timer previewDebounce: Timer {
        interval: 120
        onTriggered: root.syncPreview()
    }
    Component.onCompleted: { initialized = true; inspect(); }
    Component.onDestruction: { stopProbe(); stopPreview(); }

    property Component worker: Component {
        Process {
            id: job
            required property string key
            required property bool mix
            property bool replied: false
            property bool didStart: false
            property bool finished: false
            stdinEnabled: mix
            onStarted: didStart = true
            stdout: SplitParser {
                onRead: function(line) {
                    if (job.replied || job.finished) return;
                    job.replied = true;
                    let result = null;
                    try { result = JSON.parse(line); } catch (ignore) {}
                    root.received(job, result);
                }
            }
            onExited: complete()
            function complete() {
                if (finished) return;
                finished = true;
                root.exited(job);
            }
            onRunningChanged: if (!running && !didStart) Qt.callLater(complete)
        }
    }
}
