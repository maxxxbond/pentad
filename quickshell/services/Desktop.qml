import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/telemetry.mjs" as Telemetry
import "../logic/bar-tools.mjs" as Tools
import "../logic/local-file-uri.mjs" as LocalFile
import "../logic/capture.mjs" as Capture
import "../logic/tool-feedback.mjs" as Feedback
import "../logic/keyboard-layout.mjs" as KeyboardLayout

QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property bool preview: false
    property bool safeMode: false
    property var screenshotController: null
    // The resident helper (services.worker); OCR and barcode use local worker operations.
    property var worker: null
    property string barcodeHelperPath: ""
    property var writeQrText: null
    property var qrResults: null
    property int qrSelectionSerial: 0
    property int qrWorkerId: 0
    property var qrDecodeProcess: null
    property var qrPendingCopy: null
    property int qrCopySerial: 0
    property Component qrRequestFactory: Component { FileToolRequest {} }
    property Timer qrResultsDeadline: Timer {
        interval: 120000
        onTriggered: root.closeQrResults()
    }
    property Timer qrCopyDeadline: Timer {
        interval: 15000
        onTriggered: if (root.qrPendingCopy)
            root.finishQrCopy(root.qrPendingCopy.token, { ok: false })
    }
    onSafeModeChanged: if (safeMode) cancelQrForMode()
    onPreviewChanged: if (preview) cancelQrForMode()
    property var barTools: null
    property int inhibitSeconds: 0
    property bool focusActive: false
    property string scriptRequest: ""
    // Path of the enlarged capture shown by the magnifier window; empty when it is closed.
    property string magnifierSource: ""
    // The last translation of a picked area, { text, area } with the area in compositor coordinates,
    // shown over that area by shell/TranslationWindow.qml until closed; null otherwise.
    property var translation: null
    readonly property string focusMarker: Tools.focusPath(Quickshell.env("HOME") || "")
    // Only the route lives here. The inspector, process snapshots and helpers exist only
    // while the user is looking at the top-level window. Multiple outputs share this route.
    property string inspectedResource: ""
    signal resourceInspectorRequested()
    function openResourceInspector(resource) {
        if (!/^(cpu|ram|network|gpu|gpu:card[0-9]{1,6})$/.test(resource)) return false;
        inspectedResource = resource;
        resourceInspectorRequested();
        return true;
    }
    function closeResourceInspector() { inspectedResource = ""; }

    property bool telemetryEnabled: true
    property var cpuPrevious: null
    property var networkPrevious: null
    property double sampleTime: 0
    property int loadedFiles: 0
    property int gpuGeneration: 0
    property int gpuExpected: 0
    property int gpuSettled: 0
    property string drmRoot: "/sys/class/drm"
    // DRM cards found by the last listing; null until the first listing finishes.
    property var gpuCards: null
    property bool gpuCardsListed: true
    // One FileView per card and sysfs file, kept between ticks.
    property var gpuReaders: []
    property var gpuSamples: []
    property var gpuPercent: null
    property bool samplingPending: true
    property bool telemetrySampleAvailable: false
    property bool recording: false
    property string recordingPath: ""
    // The chosen output stays fixed through the countdown and recorder start. For an area,
    // remember its bounds on that output so a layout change cannot move the crop elsewhere.
    property var recordingScreens: Quickshell.screens.map(screen => ({
        name: String(screen.name || ""), x: screen.x, y: screen.y, width: screen.width, height: screen.height
    }))
    readonly property var recordingOutputs: recordingScreens.map(screen => screen.name)
    readonly property string recordingDefaultOutput: Capture.recordingOutput(recordingOutputs,
        root.compositor.focusedMonitor ? String(root.compositor.focusedMonitor.name) : "")
    onRecordingScreensChanged: if (recordRequest && recordTarget && !recording)
        validateRecordingTarget(recordRequest)
    property int recordCountdown: 0
    property var recordTarget: null
    property var pendingRecording: null
    property Timer recordCountdownTimer: Timer {
        interval: 1000
        repeat: true
        onTriggered: {
            root.recordCountdown = Math.max(0, root.recordCountdown - 1);
            if (root.recordCountdown > 0) return;
            stop();
            const pending = root.pendingRecording;
            root.pendingRecording = null;
            if (pending && root.validateRecordingTarget(pending.requestId))
                root.run(["xdg-user-dir", "PICTURES"], "pictures:" + JSON.stringify({
                    record: true, target: root.recordTarget, settings: pending.settings
                }), pending.requestId);
        }
    }
    property var keyboardLayoutValue: null
    property var keyboardLayoutNames: ({})
    readonly property var keyboardMenuRows: keyboardLayoutValue
        ? KeyboardLayout.keyboardLayoutMenuRows(keyboardLayoutValue.layouts, keyboardLayoutNames) : []
    property bool keyboardLayoutStale: false
    property int serial: 0
    readonly property var tailscaleEntry: DesktopEntries.applications.values.find(function(entry) {
        return entry.id === "dev.deedles.Trayscale";
    }) || null
    readonly property bool tailscaleAvailable: !preview && !safeMode && !!tailscaleEntry
    property string inhibitRequest: ""
    property bool inhibitStopping: false
    property bool inhibitStarted: false
    property bool recordStopping: false
    property bool recordStarting: false
    property string recordRequest: ""
    property var recordSettings: Capture.recordingDefaults
    property var recordResult: null
    property string recordingHelper: decodeURIComponent(Qt.resolvedUrl('../helpers/pentad_recording.py').toString().replace(/^file:\/\//, ''))
    property var recordingDevices: null
    readonly property bool recordingDevicesLoading: recordingDeviceReader.running
    readonly property bool recordPending: recordRequest !== "" || recordStarting || recordStopping
        || (recorderProcess.running && !recording)
    readonly property bool inhibitPending: inhibitRequest !== "" || inhibitStopping
        || (inhibitProcess.running && !inhibitStarted)
    property var telemetryValue: ({ cpuPercent: null, memory: null, rxBytesPerSecond: null, txBytesPerSecond: null, gpuPercent: null, gpus: [] })
    readonly property bool telemetryActive: !preview && telemetryEnabled
    readonly property bool telemetryReady: telemetryActive && telemetrySampleAvailable
    readonly property var state: ({
        kind: preview ? "unavailable" : "ready",
        reason: preview ? "preview-disabled" : "",
        value: {
            telemetry: telemetryReady ? telemetryValue : null,
            telemetryStatus: {
                kind: !telemetryEnabled ? "disabled" : (telemetryReady ? "ready" : "unavailable"),
                reason: !telemetryEnabled ? "telemetry-disabled" : (telemetryReady ? "" : "procfs-unavailable")
            },
            recording: recording,
            // The sound the running recording takes (capture.mjs recordingAudioModes), for the island's scene.
            recordingAudio: recordSettings && recordSettings.audio ? String(recordSettings.audio) : "",
            recordPending: recordPending,
            recordStarting: recordStarting,
            recordCountdown: recordCountdown,
            recordTarget: recordTarget,
            keyboardLayout: keyboardLayoutValue ? keyboardLayoutValue.label : null,
            keyboardLayoutName: keyboardLayoutValue ? keyboardLayoutValue.name : "",
            keyboardLayoutIndex: keyboardLayoutValue ? keyboardLayoutValue.index : -1,
            keyboardLayoutCount: keyboardLayoutValue ? keyboardLayoutValue.count : 0,
            keyboardLayouts: keyboardMenuRows,
            inhibited: inhibitProcess.running,
            inhibitPending: inhibitPending,
            inhibitSeconds: inhibitSeconds,
            focus: focusActive,
            toolBusy: scriptRequest !== "",
            toolWorking: toolWorking,
            toolArea: toolArea,
            dndAvailable: false
        }
    })
    signal commandFinished(string requestId, var result)
    // A capture tool ended: `kind` is its action name ('ocr', 'record', ...), `result` the same answer
    // commandFinished carried, plus `words` for recognised text. The bar and the island turn it into
    // feedback (logic/tool-feedback.mjs).
    signal toolFinished(string kind, var result)
    // The tool working on an area the user already chose, while it works; the island shows it.
    property string toolWorking: ""
    // The area that tool reads, in compositor coordinates, while it reads it (the scanner draws over it).
    property var toolArea: null
    // Requests that belong to such a tool, by request id: { kind, words? }.
    property var toolRequests: ({})
    onCommandFinished: function(requestId, result) {
        const entry = toolRequests[requestId];
        if (!entry) return;
        const next = Object.assign({}, toolRequests);
        delete next[requestId];
        toolRequests = next;
        if (toolWorking === entry.kind) { toolWorking = ""; toolArea = null; }
        root.toolFinished(entry.kind, entry.words !== undefined ? Object.assign({}, result, { words: entry.words }) : result);
    }
    function trackTool(requestId, kind) {
        const next = Object.assign({}, toolRequests);
        next[requestId] = { kind: kind };
        toolRequests = next;
    }

    property FileView cpuFile: FileView {
        path: root.telemetryActive ? "/proc/stat" : ""; watchChanges: false; printErrors: false
        onLoaded: root.fileLoaded(1)
        onLoadFailed: root.fileLoadFailed(1)
    }
    property FileView memoryFile: FileView {
        path: root.telemetryActive ? "/proc/meminfo" : ""; watchChanges: false; printErrors: false
        onLoaded: root.fileLoaded(2)
        onLoadFailed: root.fileLoadFailed(2)
    }
    property FileView networkFile: FileView {
        path: root.telemetryActive ? "/proc/net/dev" : ""; watchChanges: false; printErrors: false
        onLoaded: root.fileLoaded(4)
        onLoadFailed: root.fileLoadFailed(4)
    }
    property Timer sampler: Timer {
        interval: 1000; repeat: true
        running: root.telemetryActive
        onTriggered: root.sample()
    }
    property Timer gpuDeadline: Timer {
        interval: 1800
        onTriggered: root.finishGpuSample(root.gpuGeneration, false)
    }
    // Cards rarely appear or disappear, so the directory is listed on start and then once a minute;
    // every tick only re-reads the sysfs files below without starting a process.
    property Process gpuCardReader: Process {
        command: ["ls", "-1", root.drmRoot]
        stdout: StdioCollector {
            id: gpuCardOutput
        }
        onExited: function(code, status) { root.applyGpuCards(code === 0 ? gpuCardOutput.text : ""); }
        // A listing that could not start never exits.
        onRunningChanged: if (!running && !root.gpuCardsListed) root.applyGpuCards("")
    }
    property Timer gpuCardRefresh: Timer {
        interval: 60000; repeat: true
        running: root.telemetryActive
        onTriggered: root.listGpuCards()
    }
    property Component gpuReaderComponent: Component {
        FileView {
            id: reader
            required property string card
            required property string field
            // Set while this tick waits for the read; reads that finish after a cancel are ignored.
            property bool waiting: false
            property bool ok: false
            property string value: ""
            property int failures: 0
            property int skipTicks: 0
            watchChanges: false; printErrors: false
            onLoaded: root.settleGpuReader(reader, true)
            onLoadFailed: root.settleGpuReader(reader, false)
        }
    }

    // Hyprland announces layout changes per keyboard, so the main keyboard is re-read from the device list.
    property Process keyboardLayoutReader: Process {
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector { onStreamFinished: root.applyKeyboardLayout(text) }
        onRunningChanged: if (!running && root.keyboardLayoutStale) root.readKeyboardLayout()
    }
    property Connections keyboardLayoutEvents: Connections {
        target: root.preview || root.safeMode ? null : root.compositor
        function onRawEvent(event) {
            const name = event ? event.name : "";
            if (name === "activelayout" || name === "configreloaded") root.readKeyboardLayout();
        }
    }
    // A compositor that reports its layouts itself (services/Compositor.qml keyboardLayouts).
    property Connections compositorLayouts: Connections {
        target: root.preview || root.safeMode || root.compositor.kind === "hyprland" ? null : root.compositor
        function onKeyboardLayoutsChanged() { root.applyCompositorLayouts(); }
    }
    function applyCompositorLayouts() {
        const layouts = root.compositor.keyboardLayouts;
        if (!layouts || !Array.isArray(layouts.names) || !layouts.names.length) return;
        applyKeyboardLayout(JSON.stringify({ keyboards: [{ main: true, layout: layouts.names.join(","),
            active_layout_index: layouts.current, active_keymap: layouts.names[layouts.current] || "" }] }));
    }
    // Names for the layout list; without the registry the list falls back to the short codes.
    property FileView keyboardLayoutRegistry: FileView {
        path: root.preview || root.safeMode ? "" : "/usr/share/X11/xkb/rules/evdev.lst"
        watchChanges: false; printErrors: false
        onLoaded: root.keyboardLayoutNames = KeyboardLayout.keyboardLayoutNames(text())
    }
    Component.onCompleted: { readKeyboardLayout(); applyCompositorLayouts(); }

    // The focus marker is the same file that puts the repository's agents in quiet mode.
    // The watch sees the marker created, deleted or replaced; it also watches the parent directory.
    property FileView focusFile: FileView {
        path: root.preview || root.safeMode ? "" : root.focusMarker
        watchChanges: true; printErrors: false
        onLoaded: root.focusActive = true
        onLoadFailed: root.focusActive = false
        onFileChanged: reload()
    }
    // Fallback only: a watch set up while ~/.cache was missing, or lost when it was recreated, sees
    // nothing; reload() re-reads the marker and sets the watch up again.
    property Timer focusPoll: Timer {
        interval: 30000; repeat: true; running: !root.preview && !root.safeMode
        onTriggered: root.focusFile.reload()
    }
    property Process inhibitProcess: Process {
        command: Tools.inhibitCommand(root.inhibitSeconds)
        onStarted: {
            root.inhibitStarted = true;
            if (root.inhibitRequest) {
                const requestId = root.inhibitRequest;
                root.inhibitRequest = "";
                root.commandFinished(requestId, { ok: true, reason: "ok", message: "" });
            } else inhibitProcess.signal(9);
        }
        onExited: function(code, status) {
            root.inhibitStarted = false;
            if (root.inhibitRequest) {
                const requestId = root.inhibitRequest;
                const wasStopping = root.inhibitStopping;
                root.inhibitRequest = "";
                root.inhibitStopping = false;
                root.commandFinished(requestId, wasStopping
                    ? { ok: true, reason: "ok", message: "Sleep inhibition stopped" }
                    : { ok: false, reason: "unavailable", message: "systemd-inhibit exited before becoming active" });
            }
        }
        onRunningChanged: {
            if (!running && root.inhibitRequest && !root.inhibitStopping && !root.inhibitStarted) {
                const requestId = root.inhibitRequest;
                root.inhibitRequest = "";
                root.commandFinished(requestId, { ok: false, reason: "unavailable", message: "systemd-inhibit could not start" });
            }
        }
    }
    property Process recordingDeviceReader: Process {
        property bool answered: false
        command: ["python3", "-I", root.recordingHelper, "devices"]
        stdout: StdioCollector { id: recordingDeviceOutput }
        stderr: StdioCollector {}
        onExited: function(code, status) {
            answered = true;
            try {
                const value = JSON.parse(recordingDeviceOutput.text);
                if (code !== 0 || !Array.isArray(value.microphones)) throw new Error('Invalid audio device list');
                root.recordingDevices = value;
            } catch (error) {
                root.recordingDevices = { ok: false, microphones: [], mixing: false };
            }
        }
        onRunningChanged: if (!running)
            Qt.callLater(function() {
                if (!root.recordingDeviceReader.running && !root.recordingDeviceReader.answered)
                    root.recordingDevices = { ok: false, microphones: [], mixing: false };
            })
    }
    property Timer recordingDeviceDeadline: Timer {
        interval: 5000
        running: recordingDeviceReader.running
        onTriggered: if (root.recordingDeviceReader.processId > 0) root.recordingDeviceReader.signal(9)
            else root.recordingDeviceReader.running = false
    }
    function refreshRecordingDevices(fresh) {
        if (preview || safeMode) {
            recordingDevices = { ok: false, microphones: [], mixing: false };
            return;
        }
        if (fresh) recordingDevices = null;
        if (!recordingDeviceReader.running) {
            recordingDeviceReader.answered = false;
            recordingDeviceReader.running = true;
        }
    }
    function cancelRecordingDevices() {
        if (!recordingDeviceReader.running) return;
        if (recordingDeviceReader.processId > 0) recordingDeviceReader.signal(9);
        else recordingDeviceReader.running = false;
    }
    function recordingEvent(line) {
        let event;
        try { event = JSON.parse(line); } catch (error) { return; }
        if (event.event === "started") {
            if (!recordRequest || recordStopping) { recorderProcess.signal(15); return; }
            if (!validateRecordingTarget(recordRequest)) return;
            recordStarting = false;
            recording = true;
            if (recordRequest && !recordStopping) {
                const requestId = recordRequest;
                recordRequest = "";
                commandFinished(requestId, { ok: true, reason: "ok", message: "Recording started", path: recordingPath });
            }
        } else if (event.event === "finished") {
            recordResult = { ok: true, reason: "ok", message: "Recording stopped", path: recordingPath };
        } else if (event.event === "error") {
            recordResult = { ok: false, reason: event.reason || "unavailable", message: event.message || "Recording failed", path: recordingPath };
        }
    }
    property Process recorderProcess: Process {
        property bool launched: false
        property bool aborted: false
        stdout: SplitParser { onRead: function(line) { root.recordingEvent(line); } }
        stderr: StdioCollector {}
        onStarted: {
            launched = true;
            if (aborted) signal(15);
        }
        onExited: function(code, status) {
            const result = root.recordResult || { ok: false, reason: "unavailable", message: "The recording helper could not finish", path: root.recordingPath };
            root.recording = false;
            root.recordStarting = false;
            root.recordStopping = false;
            root.recordTarget = null;
            if (root.recordRequest) {
                const requestId = root.recordRequest;
                root.recordRequest = "";
                root.commandFinished(requestId, result);
            } else if (!aborted && !result.ok) root.toolFinished("record", result);
        }
        onRunningChanged: {
            if (!running && !launched && root.recordStarting && root.recordRequest) {
                root.failRecordingStart(root.recordRequest, "unavailable", "The recording helper could not start");
            }
        }
    }
    property Timer inhibitStartDeadline: Timer {
        interval: 8000; running: root.inhibitRequest !== "" && !root.inhibitStarted && !root.inhibitStopping
        onTriggered: {
            if (!root.inhibitRequest) return;
            const requestId = root.inhibitRequest;
            root.inhibitRequest = ""; root.inhibitProcess.signal(9); root.inhibitStarted = false;
            root.commandFinished(requestId, { ok: false, reason: "timeout", message: "systemd-inhibit start timed out" });
        }
    }
    property Timer recordStartDeadline: Timer {
        interval: 8000; running: root.recordStarting
        onTriggered: {
            if (root.recordRequest)
                root.failRecordingStart(root.recordRequest, "timeout", "Recording start timed out");
        }
    }
    property Timer recordStopDeadline: Timer {
        interval: 100000; running: root.recordStopping
        onTriggered: if (root.recorderProcess.running) root.recorderProcess.signal(15)
    }
    property Timer recordCleanupDeadline: Timer {
        interval: 7000
        running: root.recorderProcess.running && !root.recordStarting && !root.recording && !root.recordStopping
        onTriggered: root.recorderProcess.signal(9)
    }
    property Timer inhibitStopDeadline: Timer {
        interval: 5000; running: root.inhibitStopping
        onTriggered: if (root.inhibitProcess.running) root.inhibitProcess.signal(9)
    }

    property Component commandWorker: Component {
        Process {
            id: worker
            required property string requestId
            required property string purpose
            required property var argv
            property bool settled: false
            property int timeout: purpose.startsWith("script:") ? 110000 : 8000
            command: argv
            stdout: StdioCollector { }
            stderr: StdioCollector { }
            property Timer deadline: Timer {
                interval: worker.timeout; running: true
                onTriggered: {
                    if (worker.running) worker.signal(9);
                    root.processFailed(worker, "Desktop command timed out or did not start");
                }
            }
            onExited: function(code, status) {
                root.processFinished(worker, code, status);
            }
            onRunningChanged: {
                if (!running && !settled && deadline.running)
                    root.processFailed(worker, "Desktop command could not start");
            }
        }
    }

    function fileLoaded(bit) {
        if (!telemetryActive) return;
        loadedFiles |= bit;
        finishSampleIfReady();
    }

    function fileLoadFailed(bit) {
        if (!telemetryActive) return;
        loadedFiles |= bit;
        finishSampleIfReady();
    }

    function finishSampleIfReady() {
        if (loadedFiles !== 7 || gpuDeadline.running) return;
        samplingPending = false;
        if (telemetryActive && cpuFile.loaded && memoryFile.loaded && networkFile.loaded) readSnapshot();
        else telemetrySampleAvailable = false;
    }

    function sample() {
        if (!telemetryActive || samplingPending) return;
        samplingPending = true;
        loadedFiles = 0;
        startGpuSample();
        cpuFile.reload(); memoryFile.reload(); networkFile.reload();
    }

    function startGpuSample() {
        if (!telemetryActive) return;
        cancelGpuSample();
        gpuDeadline.start();
        // Before the first listing finishes, applyGpuCards starts the reads for this tick.
        if (gpuCards === null) listGpuCards();
        else readGpuFiles(gpuGeneration);
    }

    function listGpuCards() {
        if (!telemetryActive || gpuCardReader.running) return;
        gpuCardsListed = false;
        gpuCardReader.running = true;
    }

    function applyGpuCards(text) {
        if (gpuCardsListed) return;
        gpuCardsListed = true;
        if (!telemetryActive) return;
        const cards = Telemetry.drmCards(text);
        if (gpuCards !== null && cards.join("\n") === gpuCards.join("\n")) return;
        destroyGpuReaders();
        gpuCards = cards;
        const readers = [];
        for (const card of cards) {
            for (const field of Object.keys(Telemetry.gpuFiles)) {
                const reader = gpuReaderComponent.createObject(root, { card: card, field: field,
                    path: root.drmRoot + "/" + card + "/device/" + Telemetry.gpuFiles[field] });
                if (reader) readers.push(reader);
            }
        }
        gpuReaders = readers;
        // The readers of a waiting tick were replaced, so it reads the new ones.
        if (gpuDeadline.running) readGpuFiles(gpuGeneration);
    }

    function readGpuFiles(generation) {
        if (!telemetryActive || generation !== gpuGeneration || !gpuDeadline.running) return;
        const due = [];
        for (const reader of gpuReaders) {
            reader.waiting = false;
            reader.ok = false;
            if (reader.skipTicks > 0) reader.skipTicks--;
            else due.push(reader);
        }
        gpuExpected = due.length;
        gpuSettled = 0;
        if (!due.length) { finishGpuSample(generation, true); return; }
        for (const reader of due) reader.waiting = true;
        // A read still running from a cancelled tick is reused: reload() starts no second read.
        for (const reader of due) reader.reload();
    }

    function settleGpuReader(reader, ok) {
        if (!reader.waiting) return;
        reader.waiting = false;
        reader.ok = ok;
        reader.value = ok ? reader.text().trim() : "";
        reader.failures = ok ? 0 : reader.failures + 1;
        reader.skipTicks = Telemetry.gpuRetryDelay(reader.failures);
        if (!telemetryActive || !gpuDeadline.running) return;
        gpuSettled++;
        if (gpuSettled >= gpuExpected) finishGpuSample(gpuGeneration, true);
    }

    function finishGpuSample(generation, complete) {
        if (generation !== gpuGeneration || !gpuDeadline.running || !telemetryActive) return;
        gpuDeadline.stop();
        for (const reader of gpuReaders) reader.waiting = false;
        gpuSamples = complete ? Telemetry.gpuSamplesFromReadings(gpuReaders.map(reader => ({
            card: reader.card, field: reader.field, ok: reader.ok, value: reader.value
        }))) : [];
        gpuPercent = complete ? Telemetry.gpuPercent(gpuSamples) : null;
        finishSampleIfReady();
    }

    function cancelGpuSample() {
        gpuGeneration++;
        gpuDeadline.stop();
        for (const reader of gpuReaders) reader.waiting = false;
        gpuExpected = 0; gpuSettled = 0;
    }

    function destroyGpuReaders() {
        const readers = gpuReaders;
        gpuReaders = [];
        for (const reader of readers) reader.destroy();
    }

    function readSnapshot() {
        if (!telemetryActive || loadedFiles !== 7) return;
        const cpu = Telemetry.parseCpu(cpuFile.text());
        const memory = Telemetry.memoryUsage(memoryFile.text());
        const network = Telemetry.networkBytes(networkFile.text());
        const now = Date.now() / 1000;
        const traffic = Telemetry.rates(networkPrevious, network, now - sampleTime);
        telemetryValue = {
            cpuPercent: Telemetry.cpuUsage(cpuPrevious, cpu), memory: memory,
            rxBytesPerSecond: traffic ? traffic.rxBytesPerSecond : null,
            txBytesPerSecond: traffic ? traffic.txBytesPerSecond : null,
            gpuPercent: gpuPercent, gpus: gpuSamples
        };
        cpuPrevious = cpu; networkPrevious = network; sampleTime = now;
        telemetrySampleAvailable = true;
    }

    onTelemetryActiveChanged: {
        loadedFiles = 0;
        telemetrySampleAvailable = false;
        samplingPending = telemetryActive;
        if (telemetryActive) {
            samplingPending = true;
            listGpuCards();
            cpuFile.reload(); memoryFile.reload(); networkFile.reload();
        } else {
            cancelGpuSample();
            destroyGpuReaders();
            gpuCards = null;
            gpuSamples = []; gpuPercent = null;
            cpuPrevious = null; networkPrevious = null; sampleTime = 0;
            telemetryValue = ({ cpuPercent: null, memory: null, rxBytesPerSecond: null, txBytesPerSecond: null, gpuPercent: null, gpus: [] });
        }
    }

    function run(argv, purpose, requestId) {
        const worker = commandWorker.createObject(root, { argv: argv, purpose: purpose, requestId: requestId });
        if (purpose.startsWith("script:")) console.log("[bar-tools] spawn " + purpose + (worker ? "" : " FAILED to create the worker"));
        if (!worker) {
            if (purpose.startsWith("record-dir:") || (purpose.startsWith("pictures:") && requestId === recordRequest))
                failRecordingStart(requestId, "unavailable", "Could not start desktop command");
            else commandFinished(requestId, { ok: false, reason: "unavailable", message: "Could not start desktop command" });
            return;
        }
        worker.running = true;
    }

    function processFinished(worker, code, status) {
        if (worker.settled) return;
        worker.settled = true;
        const requestId = worker.requestId;
        const output = worker.stdout.text.trim();
        const error = worker.stderr.text.trim();
        const purpose = worker.purpose;
        worker.destroy();
        if (purpose === "notice") return;
        if (purpose.startsWith("pictures:")) {
            const capture = JSON.parse(purpose.slice("pictures:".length));
            if (capture.record && !validateRecordingTarget(requestId)) return;
            const pictures = code === 0 && output.startsWith("/") && !output.includes("\n")
                ? output : (Quickshell.env("HOME") || "/tmp") + "/Pictures";
            const directory = pictures + "/Pentad";
            const filename = "pentad-" + new Date().toISOString().replace(/[:.]/g, "-") + (capture.record ? ".mp4" : ".png");
            const path = directory + "/" + filename;
            if (capture.record) recordingPath = path;
            run(["mkdir", "-p", directory], (capture.record ? "record-dir:" : "screenshot-dir:")
                + JSON.stringify(Object.assign({}, capture, { path: path })), requestId);
            return;
        }
        if (purpose.startsWith("script:")) {
            // script:<kind>[:<engine id>]; exit 1 is a cancelled region selection.
            const parts = purpose.split(":");
            console.log("[bar-tools] finished " + purpose + " exit=" + code + (error ? " stderr=" + error.slice(0, 300) : ""));
            discardPick(requestId);
            if (code !== 0) {
                root.scriptRequest = "";
                const reasons = { 1: "cancelled", 3: "missing-key", 4: "no-text", 5: "service-failed", 7: "missing-tool", 124: "timeout" };
                // The script reports the failures it knows by itself; anything else must not stay silent.
                if (!reasons[code]) run(["notify-send", "-a", "Pentad", "--", "Pentad", error || "Tool failed (exit " + code + ")"], "notice", requestId);
                else if (code === 124) run(["notify-send", "-a", "Pentad", "Pentad", "The tool timed out"], "notice", requestId);
                commandFinished(requestId, { ok: false, reason: reasons[code] || "unavailable", message: error });
            } else if (parts[1] === "capture" && parts[2]) {
                const urls = output.split("\n").filter(function(line) { return /^(https:\/\/|file:\/\/\/)/.test(line); });
                if (!urls.length) { root.scriptRequest = ""; commandFinished(requestId, { ok: false, reason: "unavailable", message: "Unknown search engine" }); }
                else run(["sh", "-c", 'for url in "$@"; do xdg-open "$url" >/dev/null 2>&1 </dev/null & done; wait', "pentad"].concat(urls), "opened", requestId);
            } else {
                root.scriptRequest = "";
                if (parts[1] === "magnifier") {
                    if (!output.startsWith("/") || output.includes("\n")) { commandFinished(requestId, { ok: false, reason: "service-failed", message: "No image was captured" }); return; }
                    root.closeMagnifier();
                    root.magnifierSource = output;
                }
                if (parts[1] === "translate" && output) root.translation = { text: output, area: root.toolArea };
                commandFinished(requestId, { ok: true, reason: parts[1] === "capture" ? "choose" : "ok", message: output });
            }
            return;
        }
        if (purpose === "opened" || purpose === "focus") {
            if (purpose === "focus") focusFile.reload();
            else root.scriptRequest = "";
            commandFinished(requestId, { ok: code === 0, reason: code === 0 ? purpose === "focus" ? "ok" : "opened" : "unavailable", message: error });
            return;
        }
        if (code !== 0) {
            if (purpose.startsWith("record-dir:")) {
                failRecordingStart(requestId, "unavailable", "Could not create the recording directory");
                return;
            }
            commandFinished(requestId, { ok: false, reason: "unavailable", message: error || "Desktop utility failed or is unavailable" });
            return;
        }
        if (purpose === "keyboard-layout") {
            readKeyboardLayout();
            commandFinished(requestId, { ok: true, reason: "ok", message: "" });
        } else if (purpose === "picker") {
            commandFinished(requestId, { ok: true, reason: "ok", message: "" });
        } else if (purpose.startsWith("screenshot-dir:") || purpose.startsWith("record-dir:")) {
            const record = purpose.startsWith("record-dir:");
            const payload = JSON.parse(purpose.slice(record ? "record-dir:".length : "screenshot-dir:".length));
            if (record) {
                // The selected screen may have gone away after the countdown or directory lookup.
                if (!validateRecordingTarget(requestId)) return;
                const command = Capture.recordingCommand(recordingHelper, payload.path, payload.target, payload.settings);
                if (!command) {
                    failRecordingStart(requestId, "record-area-moved");
                    return;
                }
                recordStarting = true;
                recordResult = null;
                recorderProcess.launched = false;
                recorderProcess.aborted = false;
                recorderProcess.command = command; recorderProcess.running = true;
            } else run(["grim", "-g", payload.geometry, payload.path], "screenshot:" + payload.path, requestId);
        } else if (purpose.startsWith("screenshot:")) {
            commandFinished(requestId, { ok: true, reason: "ok", message: "Screenshot saved", path: purpose.slice("screenshot:".length) });
        }
    }

    function processFailed(worker, error) {
        if (worker.settled) return;
        worker.settled = true;
        const purpose = worker.purpose;
        const requestId = worker.requestId;
        worker.destroy();
        if (purpose === "notice") return;
        if (purpose.startsWith("script:")) console.log("[bar-tools] failed " + purpose + ": " + error);
        if (purpose.startsWith("pictures:")) {
            const capture = JSON.parse(purpose.slice("pictures:".length));
            if (capture.record && !validateRecordingTarget(requestId)) return;
            const directory = (Quickshell.env("HOME") || "/tmp") + "/Pictures/Pentad";
            const filename = "pentad-" + new Date().toISOString().replace(/[:.]/g, "-") + (capture.record ? ".mp4" : ".png");
            const path = directory + "/" + filename;
            if (capture.record) recordingPath = path;
            run(["mkdir", "-p", directory], (capture.record ? "record-dir:" : "screenshot-dir:")
                + JSON.stringify(Object.assign({}, capture, { path: path })), requestId);
            return;
        }
        if (purpose.startsWith("record-dir:")) {
            failRecordingStart(requestId, "unavailable", "Could not create the recording directory");
            return;
        }
        if (purpose.startsWith("script:") || purpose === "opened") { scriptRequest = ""; discardPick(requestId); }
        commandFinished(requestId, { ok: false, reason: "unavailable", message: "Desktop utility could not start" });
    }

    property var networkLinks: null
    function openTailscale(requestId) {
        Qt.callLater(function() {
            if (!root.tailscaleAvailable) {
                root.commandFinished(requestId, { ok: false, reason: "unavailable", message: "Trayscale is unavailable" });
                return;
            }
            const entry = root.tailscaleEntry;
            root.networkLinks.launch(entry.id + ".desktop", function(reply) {
                root.commandFinished(requestId, reply.ok ? { ok: true, reason: "accepted", message: "" } : reply);
                if (reply.ok && reply.standard && entry) entry.execute();
            });
        });
    }

    function closeTranslation() { translation = null; }

    // Drop the enlarged capture and remove its file.
    function closeMagnifier() {
        const old = magnifierSource;
        magnifierSource = "";
        if (old) run(["rm", "-f", old], "notice", "");
    }

    // Files made by the area picker that still belong to a running tool, by request id.
    property var pickFiles: ({})
    // Tools waiting for the user to choose an area, by request id.
    property var pendingPicks: ({})

    function discardPick(requestId) {
        const path = pickFiles[requestId];
        if (!path) return;
        const next = Object.assign({}, pickFiles);
        delete next[requestId];
        pickFiles = next;
        if (/^\/.*\/pentad-pick-[0-9a-f]{32}\.png$/.test(path)) run(["rm", "-f", path], "notice", "");
    }

    function failRecordingStart(requestId, reason, message) {
        if (recordRequest !== requestId) return;
        if (recordStarting && recorderProcess.running) {
            recorderProcess.aborted = true;
            if (recorderProcess.processId > 0) recorderProcess.signal(15);
        }
        recordCountdownTimer.stop();
        pendingRecording = null;
        recordCountdown = 0;
        recordStarting = false;
        recordTarget = null;
        recordRequest = "";
        Qt.callLater(function() { root.commandFinished(requestId, {
            ok: false, reason: reason, message: message || Capture.recordingProblemText(reason)
        }); });
    }

    function validateRecordingTarget(requestId) {
        if (recordRequest !== requestId) return false;
        const issue = preview || safeMode ? "denied" : Capture.recordingTargetIssue(recordTarget, recordingScreens);
        if (!issue) return true;
        failRecordingStart(requestId, issue);
        return false;
    }

    // Three seconds to get ready, counted over the exact output or region wf-recorder will start on.
    function beginRecording(requestId, output, area) {
        const screen = recordingScreens.find(item => item.name === output);
        const bounds = area && screen ? { x: screen.x, y: screen.y, width: screen.width, height: screen.height } : null;
        recordTarget = { output: output, area: area || null, bounds: bounds };
        if (!validateRecordingTarget(requestId)) return;
        pendingRecording = { requestId: requestId, settings: recordSettings };
        recordCountdown = Capture.RECORD_COUNTDOWN;
        recordCountdownTimer.restart();
    }
    // Pressing Record again during the countdown calls it off.
    function cancelCountdown() {
        const pending = pendingRecording;
        if (!pending) return false;
        failRecordingStart(pending.requestId, "cancelled", "");
        return true;
    }

    function recordFullScreen(requestId, requestedOutput) {
        const output = Capture.recordingOutput(recordingOutputs, recordingDefaultOutput, requestedOutput);
        beginRecording(requestId, output);
    }

    // Ask the Pentad overlay for an area; the tool continues in onPicked below.
    function startPick(kind, requestId, forcedEngine) {
        const config = barTools || {};
        const controller = screenshotController;
        const fail = function(reason, message) {
            if (kind === "record") recordRequest = "";
            else scriptRequest = "";
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: reason, message: message }); });
        };
        if (!controller || typeof controller.pick !== "function") { fail("unavailable", "The area picker is unavailable"); return; }
        const engines = kind === "image-search" ? Tools.imageSearchOffers(config, forcedEngine) : [];
        if (kind === "image-search" && !engines.length) {
            fail("no-engines", "Enable a search engine in settings");
            return;
        }
        pendingPicks[requestId] = { kind: kind, offers: engines };
        const zoom = kind === "magnifier" && config.magnifier && Tools.magnifierZooms.indexOf(config.magnifier.zoom) >= 0 ? config.magnifier.zoom : 1;
        if (!controller.pick(requestId, { label: Tools.pickLabel(kind, function(source) { return source; }), scale: zoom, engines: engines })) {
            delete pendingPicks[requestId];
            fail("busy", "The screenshot overlay is busy");
        }
    }

    function pickDone(requestId, result) {
        const entry = pendingPicks[requestId];
        if (!entry) return;
        delete pendingPicks[requestId];
        const kind = entry.kind;
        const config = barTools || {};
        console.log("[bar-tools] picked " + kind + " " + Math.round(result.rect.width) + "x" + Math.round(result.rect.height));
        const wrap = function(script, args) { return ["timeout", "100", "sh", "-c", script, "pentad"].concat(args); };
        const withFile = function(script, args, purpose) {
            pickFiles[requestId] = result.path;
            run(wrap(script, [result.path].concat(args)), purpose, requestId);
        };
        const languages = config.ocr && config.ocr.languages ? config.ocr.languages : "eng";
        if (["ocr", "translate", "qr-scan", "image-search", "record"].indexOf(kind) >= 0) toolWorking = kind;
        toolArea = Feedback.scanKinds.indexOf(kind) >= 0 && result.logical ? { x: result.logical.x, y: result.logical.y,
            width: result.logical.width, height: result.logical.height } : null;
        if (kind === "magnifier") {
            scriptRequest = "";
            closeMagnifier();
            magnifierSource = result.path;
            commandFinished(requestId, { ok: true, reason: "ok", message: result.path });
        } else if (kind === "ruler") {
            pickFiles[requestId] = result.path;
            discardPick(requestId);
            run(wrap(Tools.rulerScript, [Math.round(result.rect.width) + "x" + Math.round(result.rect.height)]), "script:ruler", requestId);
        } else if (kind === "record") {
            pickFiles[requestId] = result.path;
            discardPick(requestId);
            if (!result.logical) {
                failRecordingStart(requestId, "record-area-moved");
                return;
            }
            beginRecording(requestId, result.outputId, result.logical);
        } else if (kind === "ocr") {
            if (root.worker && root.worker.accepts("image.ocr")) recognizeInWorker(requestId, result.path, languages);
            else withFile(Tools.ocrScript(languages), [], "script:ocr");
        } else if (kind === "qr-scan") {
            scanQrInOwner(requestId, result.path);
        } else if (kind === "translate") {
            closeTranslation();
            const translate = config.translate || {};
            withFile(Tools.translateScript({ target: translate.target, provider: translate.provider, languages: languages }),
                [Tools.expandHome(translate.keyFile || "", Quickshell.env("HOME") || "")], "script:translate");
        } else if (kind === "image-search") {
            const engines = !preview && !safeMode ? Tools.reviewedImageEngines(entry.offers, result.engines, config) : [];
            if (!engines.length) {
                // Older pickers without confirmed ids, revoked settings, and malformed receipts fail closed.
                pickFiles[requestId] = result.path;
                discardPick(requestId);
                scriptRequest = "";
                commandFinished(requestId, { ok: false, reason: "cancelled", message: "" });
                return;
            }
            const specs = engines.map(engine => engine.url + "|" + (engine.upload ? engine.upload.url + "|" + engine.upload.field : "|"));
            withFile(Tools.imageCaptureScript, specs, "script:capture:" + engines.map(engine => engine.id).join(","));
        }
    }

    function closeQrResults() {
        if (qrResultsDeadline) qrResultsDeadline.stop();
        qrResults = null;
    }

    function cancelQrForMode() {
        closeQrResults();
        if (qrWorkerId && worker) worker.cancel(qrWorkerId);
        if (qrDecodeProcess) qrDecodeProcess.cancel("Canceled");
    }

    function finishQrScan(requestId, result, notice) {
        if (scriptRequest !== requestId) return;
        discardPick(requestId);
        scriptRequest = "";
        qrWorkerId = 0;
        qrDecodeProcess = null;
        if (notice)
            run(["notify-send", "-a", "Pentad", "--", notice], "notice", requestId);
        commandFinished(requestId, result);
    }

    function scanQrInOwner(requestId, path) {
        closeQrResults();
        pickFiles[requestId] = path;
        if (preview || safeMode) {
            finishQrScan(requestId, { ok: false, reason: "denied", message: "" }, "");
            return;
        }
        if (worker && worker.accepts("image.barcode")) {
            qrWorkerId = worker.request("image.barcode", { uri: LocalFile.fileUri(path) }, {
                timeoutMs: 100000,
                onResult: answer => root.qrScanned(requestId, answer, false)
            });
            return;
        }
        // Only a worker unavailable before dispatch uses the existing one-shot
        // file helper, which is also a client of the same installed Tools owner.
        if (!barcodeHelperPath) {
            finishQrScan(requestId, { ok: false, reason: "missing-tool", message: "" }, "Install compatible Pentad Tools and retry");
            return;
        }
        const request = qrRequestFactory.createObject(root, {
            helperPath: barcodeHelperPath,
            payload: { operation: "image.barcode", inputs: [LocalFile.fileUri(path)], options: {} },
            timeoutMs: 100000
        });
        if (!request) {
            finishQrScan(requestId, { ok: false, reason: "unavailable", message: "" }, "Could not start QR scanner");
            return;
        }
        qrDecodeProcess = request;
        request.completed.connect(answer => {
            root.qrScanned(requestId, answer, true);
            if (!request.startedOnce) request.destroy();
        });
        request.running = true;
    }

    function qrScanned(requestId, answer, oneShot) {
        if (scriptRequest !== requestId || !pickFiles[requestId]) return;
        qrWorkerId = 0;
        qrDecodeProcess = null;
        const area = toolArea;
        discardPick(requestId);
        if (preview || safeMode) {
            finishQrScan(requestId, { ok: false, reason: "denied", message: "" }, "");
            return;
        }
        if (!answer || answer.ok !== true) {
            const reason = answer && answer.cancelled ? (answer.reason === "Stopped after the time limit" ? "timeout" : "cancelled") : answer && answer.reason;
            const missing = reason === "unavailable" || reason === "unsupported" || reason === "service-missing"
                || (oneShot && typeof reason === "string" && reason.startsWith("Install compatible Pentad Tools"));
            const terminal = reason === "cancelled" || reason === "timeout" ? reason : missing ? "missing-tool" : "service-failed";
            finishQrScan(requestId, { ok: false, reason: terminal, message: "" },
                terminal === "cancelled" ? "" : missing ? "Install compatible Pentad Tools and retry" : "QR scan failed");
            return;
        }
        const records = Tools.qrScanRecords(oneShot ? answer : answer.value, oneShot);
        const choice = Tools.qrScanChoice(records);
        if (choice === "empty" || choice === "invalid") {
            finishQrScan(requestId, { ok: false, reason: choice === "empty" ? "no-text" : "invalid-response", message: "" },
                choice === "empty" ? "No code found" : "QR scan failed");
        } else if (choice === "copy" && !qrPendingCopy) {
            startQrCopy(requestId, 0, records[0]);
        } else {
            // Multiple, binary or empty codes are held only in memory until
            // the user chooses or dismisses them. Nothing is copied yet.
            closeQrResults();
            qrResults = { token: ++qrSelectionSerial, records: records, area: area, error: false };
            qrResultsDeadline.restart();
            finishQrScan(requestId, { ok: true, reason: "choose", message: "" }, "");
        }
    }

    function copyQrResult(token, index) {
        const results = qrResults;
        if (!results || results.token !== token || !Number.isInteger(index)
                || index < 0 || index >= results.records.length || preview || safeMode || qrPendingCopy) return false;
        return startQrCopy("", token, results.records[index]);
    }

    function startQrCopy(requestId, selectionToken, record) {
        if (preview || safeMode || !record || !record.text || qrPendingCopy) {
            if (requestId) finishQrScan(requestId, { ok: false, reason: "denied", message: "" }, "");
            return false;
        }
        const token = ++qrCopySerial;
        qrPendingCopy = { token: token, requestId: requestId, selectionToken: selectionToken, record: record };
        qrCopyDeadline.restart();
        let started = false;
        try {
            started = typeof writeQrText === "function" && writeQrText(record.text, answer => root.finishQrCopy(token, answer));
        } catch (error) { }
        if (!started) finishQrCopy(token, { ok: false });
        return started;
    }

    function finishQrCopy(token, answer) {
        const pending = qrPendingCopy;
        if (!pending || pending.token !== token) return;
        qrPendingCopy = null;
        qrCopyDeadline.stop();
        const ok = !!answer && answer.ok === true && !preview && !safeMode;
        const result = { ok: ok, reason: ok ? pending.record.binary ? "binary-copied" : "ok" : "service-failed",
            message: ok && !pending.record.binary ? pending.record.text : "" };
        const notice = ok ? pending.record.binary ? "Base64 copied" : "Code copied" : "Could not copy the code";
        if (pending.requestId) {
            finishQrScan(pending.requestId, result, notice);
        } else if (qrResults && qrResults.token === pending.selectionToken) {
            if (ok) closeQrResults();
            else qrResults = Object.assign({}, qrResults, { error: true });
            run(["notify-send", "-a", "Pentad", "--", notice], "notice", "");
            root.toolFinished("qr-scan", result);
        }
    }

    // Bar OCR in the resident worker: the same languages, --psm 6 and blank-line filter as the
    // script, plus the worker's result cache. A fixed script copies the text it gets as an
    // argument. When the worker cannot run the job, the old script runs instead.
    function recognizeInWorker(requestId, path, languages) {
        pickFiles[requestId] = path;
        worker.request("image.ocr", { uri: Tools.fileUri(path), language: languages, psm: 6, filterInstalled: true }, {
            timeoutMs: 100000,
            onResult: function(answer) { root.recognized(requestId, path, languages, answer); }
        });
    }

    function recognized(requestId, path, languages, answer) {
        const wrap = function(script, args) { return ["timeout", "100", "sh", "-c", script, "pentad"].concat(args); };
        if (answer && answer.ok === true) {
            const text = Tools.clipUtf8(String(answer.value && answer.value.text || "").trim(), Tools.ocrTextBytes);
            if (text) {
                if (toolRequests[requestId]) {
                    const next = Object.assign({}, toolRequests);
                    next[requestId] = Object.assign({}, next[requestId], { words: Feedback.wordCount(text) });
                    toolRequests = next;
                }
                run(wrap(Tools.ocrCopyScript, [text]), "script:ocr", requestId);
                return;
            }
            discardPick(requestId);
            scriptRequest = "";
            run(["notify-send", "-a", "Pentad", "Pentad", "No text found"], "notice", requestId);
            commandFinished(requestId, { ok: false, reason: "no-text", message: "" });
            return;
        }
        const reason = answer && answer.reason ? answer.reason : "io";
        if (["unavailable", "service-stopped", "service-missing", "invalid-response", "unsupported", "busy"].indexOf(reason) >= 0) {
            console.log("[bar-tools] worker OCR " + reason + ", running the script");
            run(wrap(Tools.ocrScript(languages), [path]), "script:ocr", requestId);
            return;
        }
        discardPick(requestId);
        scriptRequest = "";
        if (reason !== "cancelled")
            run(["notify-send", "-a", "Pentad", "Pentad", reason === "timeout" ? "The tool timed out" : "Text recognition failed"], "notice", requestId);
        commandFinished(requestId, { ok: false, reason: reason === "cancelled" || reason === "timeout" ? reason : "service-failed",
            message: answer && answer.message ? String(answer.message) : "" });
    }

    function pickCancelled(requestId) {
        const entry = pendingPicks[requestId];
        if (!entry) return;
        delete pendingPicks[requestId];
        if (entry.kind === "record") { recordRequest = ""; recordStarting = false; }
        else scriptRequest = "";
        commandFinished(requestId, { ok: false, reason: "cancelled", message: "" });
    }

    property Connections pickConnections: Connections {
        target: root.screenshotController
        ignoreUnknownSignals: true
        function onPicked(token, result) { root.pickDone(token, result); }
        function onPickCancelled(token) { root.pickCancelled(token); }
        // The capture overlay already holds an area and the user chose one of the tools for it.
        function onActionRequested(name) { root.command(name); }
    }

    function startScript(kind, requestId, forcedEngine) {
        if (scriptRequest) {
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: "busy", message: "Another tool is running" }); });
            return;
        }
        closeQrResults();
        console.log("[bar-tools] start " + kind + " " + requestId);
        scriptRequest = requestId;
        if (kind === "audio-output") {
            run(["timeout", "100", "sh", "-c", Tools.audioOutputScript, "pentad"], "script:audio", requestId);
            return;
        }
        // Everything else works on an area the user chooses in the Pentad overlay.
        startPick(kind, requestId, forcedEngine);
    }

    function readKeyboardLayout() {
        if (preview || safeMode) return;
        keyboardLayoutStale = keyboardLayoutReader.running;
        if (root.compositor.kind !== 'hyprland') return;
        if (!keyboardLayoutReader.running) keyboardLayoutReader.running = true;
    }

    function applyKeyboardLayout(text) {
        keyboardLayoutValue = KeyboardLayout.keyboardLayoutState(text, keyboardLayoutValue);
    }

    // "keyboard-layout" moves to the next layout, "keyboard-layout:<index>" picks one from the list.
    function keyboardLayoutCommand(name) {
        if (name === "keyboard-layout") return ["hyprctl", "switchxkblayout", "current", "next"];
        const index = Number(name.slice("keyboard-layout:".length));
        const count = keyboardLayoutValue ? keyboardLayoutValue.count : 0;
        return Number.isInteger(index) && index >= 0 && index < count
            ? ["hyprctl", "switchxkblayout", "current", String(index)] : null;
    }

    function command(name) {
        const requestId = "desktop-" + (++serial);
        const output = name.startsWith("record-screen:") ? name.slice("record-screen:".length) : undefined;
        if (output !== undefined) name = "record-screen";
        let inhibitFor = 0;
        if (name.startsWith("inhibit:")) { inhibitFor = parseInt(name.slice(8)); name = "inhibit"; }
        if (preview || safeMode) {
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: "denied", message: "Desktop actions are disabled in preview or safe mode" }); });
            return requestId;
        }
        if ((name === "record" || name === "record-screen") && pendingRecording) {
            const cancelled = cancelCountdown();
            Qt.callLater(function() { root.commandFinished(requestId, { ok: cancelled, reason: cancelled ? "cancelled" : "busy", message: "" }); });
            return requestId;
        }
        if (((name === "record" || name === "record-screen") && recordPending)
            || (name === "record-screen" && recording) || (name === "inhibit" && inhibitPending)) {
            const action = name;
            Qt.callLater(function() {
                root.commandFinished(requestId, { ok: false, reason: "busy", message: action === "record" || action === "record-screen"
                    ? "A recording operation is already in progress" : "A sleep inhibition operation is already in progress" });
            });
            return requestId;
        }
        if (name === "screenshot" || name === "long-screenshot") {
            const accepted = screenshotController && (name === "screenshot" ? screenshotController.open('edit', '')
                : typeof screenshotController.openInMode === 'function' && screenshotController.openInMode('long', ''));
            Qt.callLater(function() {
                root.commandFinished(requestId, { ok: !!accepted, reason: accepted ? 'accepted' : 'unavailable',
                    message: accepted ? '' : 'Screenshot editor is unavailable or busy' });
            });
        }
        else if (name === "record" && recording) {
            trackTool(requestId, "record");
            recordRequest = requestId; recordStopping = true; recorderProcess.signal(2);
        }
        else if (name === "record-screen") {
            recordSettings = Capture.parseRecordingSettings(barTools ? barTools.recording : undefined);
            trackTool(requestId, "record");
            recordRequest = requestId;
            recordFullScreen(requestId, output);
        }
        else if (name === "record") {
            recordSettings = Capture.parseRecordingSettings(barTools ? barTools.recording : undefined);
            trackTool(requestId, "record");
            recordRequest = requestId;
            startPick("record", requestId, "");
        }
        else if ((name === "keyboard-layout" || name.startsWith("keyboard-layout:")) && root.compositor.kind !== "hyprland") {
            const layoutIndex = name === "keyboard-layout" ? -1 : Number(name.slice("keyboard-layout:".length));
            const switched = root.compositor.switchKeyboardLayout(layoutIndex);
            Qt.callLater(function() { root.commandFinished(requestId, switched ? { ok: true } : { ok: false, reason: "unavailable" }); });
        }
        else if (name === "keyboard-layout" || name.startsWith("keyboard-layout:")) {
            const argv = keyboardLayoutCommand(name);
            if (argv) run(argv, "keyboard-layout", requestId);
            else Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: "unavailable", message: "Unknown keyboard layout" }); });
        }
        else if (name === "tailscale") openTailscale(requestId);
        else if (name === "color-picker" || name === "picker")
            run(Tools.pickerCommand(barTools && barTools.picker ? barTools.picker.format : "hex"), "picker", requestId);
        else if (Tools.scriptActions.indexOf(name) >= 0) {
            if (Feedback.captureKinds.indexOf(name) >= 0 || name === "ruler") trackTool(requestId, name);
            startScript(name, requestId, "");
        }
        else if (name.startsWith("image-search:")) {
            trackTool(requestId, "image-search");
            startScript("image-search", requestId, name.slice("image-search:".length));
        }
        else if (name.startsWith("image-open:")) {
            const engine = Tools.searchEngine(name.slice("image-open:".length));
            if (!engine || scriptRequest) Qt.callLater(function() {
                root.commandFinished(requestId, { ok: false, reason: engine ? "busy" : "unavailable", message: "" });
            });
            else { scriptRequest = requestId; run(["xdg-open", engine.url], "opened", requestId); }
        }
        else if (name === "focus")
            run(["sh", "-c", 'f="$1"; if [ -e "$f" ]; then rm -f "$f"; else mkdir -p "${f%/*}" && : > "$f"; fi', "pentad", focusMarker], "focus", requestId);
        else if (name === "inhibit" && inhibitProcess.running) {
            // SIGTERM, not SIGINT: systemd-inhibit ignores SIGINT (it leaves it to its child, which a
            // signal sent to its own pid never reaches), so an interrupt left Keep awake on until the
            // stop deadline killed it five seconds later.
            inhibitRequest = requestId; inhibitStopping = true; inhibitProcess.signal(15);
        } else if (name === "inhibit") {
            inhibitSeconds = Tools.inhibitDurations.indexOf(inhibitFor) >= 0 ? inhibitFor : 0;
            inhibitRequest = requestId; inhibitStarted = false; inhibitProcess.running = true;
        } else if (name === "dnd")
            Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: "unavailable", message: "No notification service is available to control DND" }); });
        else Qt.callLater(function() { root.commandFinished(requestId, { ok: false, reason: "unavailable", message: "Unknown desktop action" }); });
        return requestId;
    }

    Component.onDestruction: {
        if (recorderProcess.running && recorderProcess.processId > 0) recorderProcess.signal(15);
        cancelRecordingDevices();
        if (qrWorkerId && worker) worker.cancel(qrWorkerId);
        if (qrDecodeProcess) qrDecodeProcess.cancel("Canceled");
        closeQrResults();
    }

}
