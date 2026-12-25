pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import "../logic/sound-filters.mjs" as Rules
import "../logic/status-reads.mjs" as StatusReads

// Sound filters at runtime (logic/sound-filters.mjs): the `sound` config document, and one
// `pipewire` process for every chain that is on and whose device is connected, started through
// tools/pentad_sound.py. With every chain off nothing runs and nothing is read.
// Moving a slider changes the running chain in place; adding, removing or reordering a filter
// starts it anew, and the sound goes straight to the device for that moment. Preview edits a sample
// and runs nothing; safe mode runs no filters.
QtObject {
    id: root
    required property var config
    property var audio: null
    property var plugins: null
    property bool preview: false
    property bool safeMode: false
    // Tests answer helper requests here: function(payload, done).
    property var backendOverride: null

    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, "pentad_sound.py") : ""
    readonly property bool writable: !safeMode && (preview || !config.preview)

    // ---- the document ----

    // What the user changed last, until its save comes back, so a slider never jumps under the hand.
    property var edited: null
    readonly property var document: edited || (config && config.documents && config.documents.sound) || Rules.filterDefaults
    // The equalizer preset a sound profile plays on one output: { output, preset, kind }, or null.
    property var overlay: null
    readonly property var playing: overlay ? Rules.withEqualizer(document, overlay.output, overlay.preset) : document
    property string saveRequest: ""
    property bool saveAgain: false
    property string saveError: ""

    function chain(target) {
        return Rules.chainOf(document, target);
    }
    function setChain(target, next, label) {
        // Lists that came through a signal or a Repeater are no JS arrays any more; the copy's are.
        if (writable)
            edit(Rules.withChain(document, target, JSON.parse(JSON.stringify(next)), label || ""));
    }
    // `kind` is "music", "game", "call", or "" for the switch above them (logic/sound-profiles.mjs).
    function setProfile(kind, change) {
        if (writable)
            edit(Rules.withProfile(document, kind, change));
    }
    function setQuality(change) {
        if (writable)
            edit(Rules.withQuality(document, change));
    }
    function edit(next) {
        saveError = "";
        edited = next;
        if (preview)
            return;
        saveSoon.restart();
    }
    property Timer saveSoon: Timer {
        interval: 400
        onTriggered: root.save()
    }
    function save() {
        if (!edited)
            return;
        if (saveRequest !== "") {
            saveAgain = true;
            return;
        }
        saveRequest = config.save("sound", edited);
    }
    property Connections saves: Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (root.saveRequest === "" || id !== root.saveRequest)
                return;
            root.saveRequest = "";
            const again = root.saveAgain;
            root.saveAgain = false;
            if (!result || !result.ok)
                root.saveError = "io";
            if (again)
                root.save();
            else if (!root.saveSoon.running)
                root.edited = null;
        }
    }

    // ---- what this computer has ----

    property var capabilities: preview ? Rules.sampleCapabilities : Rules.parseProbe(null)
    property bool probing: false
    property var consumers: Object.create(null)
    readonly property bool held: Object.keys(consumers).length > 0
    readonly property bool anyOn: Rules.anyOn(playing)
    readonly property bool wanted: held || (anyOn && !safeMode)
    onWantedChanged: if (wanted)
        probe(false)

    // A settings page holds the service while it shows, so the packages are looked up only then.
    function acquire(id) {
        consumers = StatusReads.withConsumer(consumers, id);
    }
    function release(id) {
        consumers = StatusReads.withoutConsumer(consumers, id);
        if (!held)
            listening = false;
    }
    function probe(again) {
        if (preview || probing || (capabilities.known && !again))
            return;
        probing = true;
        request({
            operation: "probe"
        }, 15000, function (reply) {
            root.probing = false;
            root.capabilities = Rules.parseProbe(reply);
            root.reconcile();
        });
    }

    property string installing: ""
    property string installError: ""
    function install(name) {
        if (installing !== "" || !writable || preview || !plugins)
            return;
        installing = name;
        installError = "";
        plugins.installPackages([name], function (reply) {
            root.installing = "";
            root.installError = reply && reply.ok ? "" : (reply && reply.reason) || "io";
            root.effects = null;
            root.probe(true);
        });
    }

    function request(payload, timeout, done) {
        if (backendOverride) {
            backendOverride(payload, done);
            return;
        }
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready && helperPath !== "" ? component.createObject(root, {
            helperPath: helperPath,
            payload: payload,
            timeout: timeout
        }) : null;
        if (!worker) {
            Qt.callLater(function () {
                done({
                    ok: false,
                    reason: "unavailable"
                });
            });
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try {
                result = JSON.parse(reply);
            } catch (error) {}
            done(result && typeof result === "object" ? result : {
                ok: false,
                reason: "io"
            });
        });
        worker.running = true;
    }

    // Headphone models whose name matches; only the newest search answers.
    property int searchSerial: 0
    function searchHeadphones(query, done) {
        const serial = ++searchSerial;
        if (preview && !backendOverride) {
            done([]);
            return;
        }
        request({
            operation: "headphones",
            query: query,
            limit: 8
        }, 10000, function (reply) {
            if (serial === root.searchSerial)
                done(reply.ok && Array.isArray(reply.presets) ? reply.presets : []);
        });
    }
    // The LADSPA effects installed here: null until they were read.
    property var effects: preview ? [] : null
    property bool readingEffects: false
    function loadEffects() {
        if (effects !== null || readingEffects)
            return;
        readingEffects = true;
        request({
            operation: "plugins"
        }, 60000, function (reply) {
            root.readingEffects = false;
            root.effects = reply.ok && Array.isArray(reply.plugins) ? reply.plugins : [];
        });
    }

    // ---- the running chains ----

    readonly property var outputs: audio ? audio.outputNames : []
    readonly property bool audioReady: !!audio && audio.active
    // Chain id → { target, key, graph, applied, process, started }.
    property var running: ({})
    // Chain id → { count, reason }: chains that stopped by themselves.
    property var failures: ({})

    // "off", "on", "starting", or "failed" with the reason in failureOf().
    function statusOf(target) {
        const item = running[Rules.chainId(target)];
        if (failureOf(target) !== "")
            return "failed";
        return item ? (item.started ? "on" : "starting") : "off";
    }
    function failureOf(target) {
        const failure = failures[Rules.chainId(target)];
        return failure && failure.count >= Rules.MAX_RESTARTS ? failure.reason : "";
    }
    function tryAgain(target) {
        forgetFailure(Rules.chainId(target));
        reconcile();
    }
    function forgetFailure(id) {
        if (!failures[id])
            return;
        const next = Object.assign({}, failures);
        delete next[id];
        failures = next;
    }

    onPlayingChanged: soon.restart()
    onOutputsChanged: soon.restart()
    onAudioReadyChanged: soon.restart()
    // Several properties change together; the chains follow once.
    property Timer soon: Timer {
        interval: 30
        onTriggered: root.reconcile()
    }

    function reconcile() {
        const runs = !preview && !safeMode && audioReady && capabilities.known;
        const wantedChains = runs ? Rules.runningChains(playing, outputs, capabilities) : [];
        const next = Object.assign({}, running);
        const keep = {};
        for (let i = 0; i < wantedChains.length; i++) {
            const item = wantedChains[i], key = Rules.graphKey(item.graph), current = next[item.id];
            keep[item.id] = true;
            if (current && current.key === key) {
                current.graph = item.graph;
                applyControls(item.id, current);
                continue;
            }
            // A change to the chain is a new start: earlier failures do not count against it.
            if (current) {
                stop(current);
                delete next[item.id];
                forgetFailure(item.id);
            }
            const failure = failures[item.id];
            if (failure && (failure.key === key && (failure.waiting || failure.count >= Rules.MAX_RESTARTS)))
                continue;
            if (failure && failure.key !== key)
                forgetFailure(item.id);
            const started = start(item, key);
            if (started)
                next[item.id] = started;
        }
        for (const id of Object.keys(next)) {
            if (keep[id])
                continue;
            stop(next[id]);
            delete next[id];
        }
        for (const id of Object.keys(failures))
            if (!keep[id])
                forgetFailure(id);
        running = next;
    }
    function start(item, key) {
        const process = runner.createObject(root, {
            chainId: item.id,
            payload: {
                operation: "run",
                name: item.id,
                config: Rules.chainConfig(item.target, item.graph, item.target === Rules.MIC_CHAIN ? "Pentad microphone filters" : "Pentad sound filters")
            }
        });
        if (!process)
            return null;
        process.running = true;
        return {
            target: item.target,
            key: key,
            graph: item.graph,
            applied: Rules.graphControls(item.graph),
            process: process,
            started: false
        };
    }
    function stop(item) {
        item.process.retire();
    }
    // The process of a chain is up long enough to take changes and to count as working.
    function settled(id, process) {
        const item = running[id];
        if (!item || item.process !== process)
            return;
        item.started = true;
        running = Object.assign({}, running);
        applyControls(id, item);
    }
    function ended(id, process, reason) {
        const item = running[id];
        if (!item || item.process !== process)
            return;
        const next = Object.assign({}, running);
        delete next[id];
        running = next;
        const count = item.started && process.age() > Rules.STABLE_MS ? 1 : ((failures[id] && failures[id].count) || 0) + 1;
        failures = Object.assign({}, failures, {
            [id]: {
                key: item.key,
                count: count,
                reason: reason,
                waiting: true
            }
        });
        if (count < Rules.MAX_RESTARTS)
            restart.after(count);
    }
    property Timer restart: Timer {
        function after(count) {
            interval = 500 * Math.pow(2, count);
            restart();
        }
        onTriggered: {
            const next = {};
            for (const id of Object.keys(root.failures))
                next[id] = Object.assign({}, root.failures[id], {
                    waiting: false
                });
            root.failures = next;
            root.reconcile();
        }
    }

    // Moves the controls of a running chain to what the document says, one command at a time: a
    // slider sends many values and only the newest matters.
    function applyControls(id, item) {
        if (!item.started || item.process.tuning.running)
            return;
        const target = Rules.graphControls(item.graph);
        const changed = Rules.changedControls(item.applied, target);
        if (!Object.keys(changed).length)
            return;
        item.applied = target;
        item.process.tuning.command = Rules.controlCommand(Rules.nodeName(item.target), changed);
        item.process.tuning.running = true;
    }
    function tuned(id, process) {
        const item = running[id];
        if (item && item.process === process)
            applyControls(id, item);
    }

    property Component runner: Component {
        Process {
            id: process
            required property string chainId
            required property var payload
            property bool retired: false
            property string reason: ""
            property double since: 0
            function age() {
                return Date.now() - since;
            }
            function retire() {
                retired = true;
                if (running)
                    running = false;
                else
                    destroy();
            }
            command: ["python3", "-I", root.helperPath]
            stdinEnabled: true
            onStarted: {
                since = Date.now();
                write(JSON.stringify(payload) + "\n");
                stdinEnabled = false;
                ready.start();
            }
            // Only a failure prints a line; a chain that runs has become `pipewire` and stays silent.
            stdout: SplitParser {
                onRead: function (line) {
                    try {
                        process.reason = String(JSON.parse(line).reason || "");
                    } catch (error) {}
                }
            }
            stderr: SplitParser {}
            onRunningChanged: {
                if (running)
                    return;
                ready.stop();
                if (!retired)
                    root.ended(chainId, process, reason || (since ? "stopped" : "unavailable"));
                destroy();
            }
            readonly property Timer ready: Timer {
                interval: Rules.START_MS
                onTriggered: root.settled(process.chainId, process)
            }
            readonly property Process tuning: Process {
                stdout: SplitParser {}
                stderr: SplitParser {}
                onRunningChanged: if (!running)
                    root.tuned(process.chainId, process)
            }
        }
    }

    // ---- hearing yourself ----

    // Plays the microphone, filters included, on the current output while a page asks for it.
    property bool listening: false
    readonly property bool canListen: writable && !preview && capabilities.listen
    function setListening(value) {
        listening = value === true && canListen;
    }
    property Process listener: Process {
        command: ["python3", "-I", root.helperPath]
        stdinEnabled: true
        running: root.listening && root.audioReady && root.canListen
        onStarted: {
            write("{\"operation\":\"listen\"}\n");
            stdinEnabled = false;
        }
        stdout: SplitParser {}
        stderr: SplitParser {}
        onExited: {
            stdinEnabled = true;
            root.listening = false;
        }
    }
}
