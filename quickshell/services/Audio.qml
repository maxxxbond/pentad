pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../logic/audio.mjs" as AudioLogic
import "../logic/microphone-use.mjs" as MicrophoneUse
import "../logic/sound-mix.mjs" as SoundMix
import "../logic/sound-filters.mjs" as SoundFilters

QtObject {
    id: root
    property bool preview: false
    property bool safeMode: false
    property var backendOverride: null
    property int nextRequestId: 1
    property double contextualFeedbackUntil: 0
    property var operations: ({})
    property var confirmedAudio: ({})
    property var probes: ({})
    property var probeGenerations: ({})
    property var mixerConsumers: ({})
    // Output moves in flight, by stream identity: { requestId, targetId, worker }.
    property var routes: ({})
    property var nodeIdentities: []
    property var knownNodes: []
    property int nextNodeIdentity: 1
    readonly property bool active: !preview && !!backend && backend.ready
    readonly property var backend: backendOverride || (!preview ? Pipewire : null)
    readonly property var state: !active
        ? ({ kind: "unavailable", reason: preview ? "preview" : "service-missing" })
        : ({ kind: "ready", value: {
            output: describe(backend.defaultAudioSink),
            input: describe(backend.defaultAudioSource),
            outputs: devices("output"),
            inputs: devices("input"),
            streams: mixerConsumersCount ? playbackStreams() : [],
            microphone: microphoneState()
        } })
    readonly property int mixerConsumersCount: Object.keys(mixerConsumers).length
    signal commandFinished(string requestId, var result)

    property Component commandWorker: Component {
        Process {
            id: process
            required property string key
            required property string requestId
            required property string kind
            required property string nodeId
            required property string field
            required property real targetValue
            required property bool targetMuted
            property bool startedOnce: false
            property bool settled: false
            property bool outputOverflow: false
            property string output: ""
            command: ["wpctl", "get-volume", nodeId]
            stdout: SplitParser {
                splitMarker: ""
                onRead: function(chunk) { process.captureChunk(chunk); }
            }
            stderr: SplitParser { splitMarker: "" }
            property Timer commandDeadline: Timer {
                interval: 1200
                running: false
                onTriggered: {
                    if (process.running) process.signal(9);
                    root.finishOperation(process.key, false, "timeout");
                }
            }
            property Timer startDeadline: Timer {
                interval: 1200
                running: true
                onTriggered: if (!process.startedOnce && !process.settled)
                    root.finishOperation(process.key, false, "unavailable");
            }
            property Timer retry: Timer {
                interval: 125
                running: false
                onTriggered: {
                    if (!process.settled && root.operations[process.key]) {
                        process.running = true;
                    }
                }
            }
            property Timer deadline: Timer {
                interval: 3000
                running: true
                onTriggered: root.finishOperation(process.key, false, "timeout");
            }
            onStarted: {
                startedOnce = true;
                output = "";
                outputOverflow = false;
                startDeadline.stop(); commandDeadline.restart();
            }
            onRunningChanged: if (!running && !startedOnce && !settled)
                root.finishOperation(key, false, "unavailable");
            onExited: function(code, exitStatus) {
                commandDeadline.stop();
                if (settled || !root.operations[key]) return;
                if (outputOverflow) {
                    root.finishOperation(key, false, "invalid-response");
                    return;
                }
                if (code !== 0 || exitStatus !== 0) {
                    root.finishOperation(key, false, "io");
                    return;
                }
                try {
                    const actual = AudioLogic.parseWpctlVolume(output);
                    const operation = root.operations[key];
                    if (operation && (!root.containsNode(operation.node)
                        || root.audioKey(operation.node) !== operation.nodeKey)) {
                        root.finishOperation(key, false, "device-removed");
                        return;
                    }
                    if (operation) root.updateFromReadback(operation, actual);
                    const matches = field === "volume"
                        ? AudioLogic.volumeMatches(actual.volume, targetValue)
                        : actual.muted === targetMuted;
                    if (matches) root.finishOperation(key, true, "ok", actual);
                    else retry.restart();
                } catch (error) {
                    root.finishOperation(key, false, error.message || "invalid-response");
                }
            }
            function captureChunk(chunk) {
                const text = String(chunk);
                if (output.length + text.length > 4096) {
                    outputOverflow = true;
                    if (running) signal(9);
                    return;
                }
                output += text;
            }
        }
    }

    property Component probeWorker: Component {
        Process {
            id: process
            required property string nodeKey
            required property string nodeAddress
            required property var node
            required property int generation
            property bool startedOnce: false
            property bool outputOverflow: false
            property string output: ""
            command: ["wpctl", "get-volume", nodeAddress]
            stdout: SplitParser {
                splitMarker: ""
                onRead: function(chunk) { process.captureChunk(chunk); }
            }
            stderr: SplitParser { splitMarker: "" }
            property Timer deadline: Timer {
                interval: 1200
                running: false
                onTriggered: {
                    if (process.running) process.signal(9);
                    root.finishProbe(process, null);
                }
            }
            onStarted: { startedOnce = true; output = ""; outputOverflow = false; deadline.restart(); }
            onRunningChanged: if (!running && !startedOnce) root.finishProbe(process, null);
            onExited: function(code, exitStatus) {
                deadline.stop();
                if (code !== 0 || exitStatus !== 0 || outputOverflow) {
                    root.finishProbe(process, null); return;
                }
                try { root.finishProbe(process, AudioLogic.parseWpctlVolume(output)); }
                catch (error) { root.finishProbe(process, null); }
            }
            function captureChunk(chunk) {
                const text = String(chunk);
                if (output.length + text.length > 4096) {
                    outputOverflow = true;
                    if (running) signal(9);
                    return;
                }
                output += text;
            }
        }
    }

    property Component defaultDeadline: Component {
        Timer {
            required property string key
            interval: 3000
            repeat: false
            onTriggered: root.finishOperation(key, false, "timeout");
        }
    }

    // Nodes whose native volume and mute signals are trusted: every device, plus playback
    // streams while a mixer consumer is visible. The same list keeps them bound.
    readonly property var watchedNodes: active && backend.nodes ? backend.nodes.values.filter(function(node) {
        return node && !root.isFilter(node) && (!node.isStream || (mixerConsumersCount && root.isPlaybackStream(node)));
    }) : []
    // Audio input streams. They are bound by their own tracker, so their properties stay live
    // without entering the volume and mute trust logic of watchedNodes.
    readonly property var captureStreams: active && backend.nodes ? backend.nodes.values.filter(function(node) {
        return root.isCaptureStream(node);
    }) : []

    // Quickshell sets the Sink flag on a playback stream (Stream/Output/Audio: it takes a program's
    // sound in) and the Source flag on a capture stream (Stream/Input/Audio: it hands recorded
    // sound to a program). Capture streams, like the visualizer's cava, never get a volume row.
    function isPlaybackStream(node) { return !!node && node.isStream && node.isSink && !isFilter(node); }
    function isCaptureStream(node) { return !!node && node.isStream && !node.isSink && !isFilter(node); }
    // Pentad's sound filters (services/SoundFilters.qml) sit between an app and its device. They are
    // neither devices nor apps, so nothing lists them, and a link to one means the device behind it.
    function isFilter(node) { return !!node && SoundFilters.isFilterNode(node.name); }
    function deviceBehind(node) {
        if (!isFilter(node)) return node;
        const end = SoundFilters.streamNodeName(node.name);
        const groups = backend.linkGroups ? backend.linkGroups.values : [];
        for (let i = 0; i < groups.length; ++i) {
            const group = groups[i];
            if (!group || !group.source || !group.target) continue;
            if (group.source.name === end) return group.target;
            if (group.target.name === end) return group.source;
        }
        return node;
    }
    // The connected outputs by PipeWire name, the way a saved filter chain names its device.
    readonly property var outputNames: active && backend.nodes ? backend.nodes.values.filter(function(node) {
        return node && node.ready && node.audio && !node.isStream && node.isSink && !root.isFilter(node);
    }).map(function(node) { return String(node.name || ""); }) : []
    function outputName(id) {
        const node = findNode("output", id);
        return node ? String(node.name || "") : "";
    }
    function inputName(id) {
        const node = findNode("input", id);
        return node ? String(node.name || "") : "";
    }
    function requestId() { return `audio-${nextRequestId++}`; }
    function finishLater(id, result) {
        Qt.callLater(function() { root.commandFinished(id, result); });
    }
    function audioNode(kind) {
        if (!active || (kind !== "input" && kind !== "output")) return null;
        const node = kind === "input" ? backend.defaultAudioSource : backend.defaultAudioSink;
        return node && node.ready && node.audio ? node : null;
    }
    function nodeId(node) { return node ? String(node.id) : ""; }
    function identity(node) {
        if (!node) return "";
        let record = nodeIdentities.find(function(item) { return item.node === node; });
        if (!record) {
            record = { node: node, token: `node-${nextNodeIdentity++}` };
            nodeIdentities = nodeIdentities.concat([record]);
        }
        return record.token;
    }
    function existingIdentity(node) {
        const record = nodeIdentities.find(function(item) { return item.node === node; });
        return record ? record.token : "";
    }
    function audioKey(node) { return existingIdentity(node) || nodeId(node); }
    function operationKey(node, field) {
        const id = audioKey(node);
        const kind = id.startsWith("node-") ? "stream" : (node.isSink ? "output" : "input");
        return `${field}:${kind}:${id}`;
    }
    function pruneNodeIdentities() {
        const nodes = backend && backend.nodes ? backend.nodes.values : [];
        const cache = Object.assign({}, confirmedAudio);
        for (let i = 0; i < knownNodes.length; ++i) {
            const node = knownNodes[i];
            if (nodes.indexOf(node) >= 0) continue;
            delete cache[audioKey(node)];
            invalidateProbe(audioKey(node));
            const keys = Object.keys(operations).filter(function(key) { return operations[key].node === node; });
            for (let j = 0; j < keys.length; ++j) finishOperation(keys[j], false, "device-removed");
        }
        confirmedAudio = cache;
        knownNodes = nodes.filter(function(node) { return node && !existingIdentity(node); });
        const live = [];
        for (let i = 0; i < nodeIdentities.length; ++i) {
            const record = nodeIdentities[i];
            if (nodes.indexOf(record.node) >= 0) live.push(record);
            else {
                const streamCache = Object.assign({}, confirmedAudio); delete streamCache[record.token]; confirmedAudio = streamCache;
                invalidateProbe(record.token);
                const keys = Object.keys(operations).filter(function(key) { return operations[key].node === record.node; });
                for (let j = 0; j < keys.length; ++j) finishOperation(keys[j], false, "device-removed");
            }
        }
        nodeIdentities = live;
        if (mixerConsumersCount) {
            for (let i = 0; i < nodes.length; ++i) {
                const node = nodes[i];
                if (isPlaybackStream(node)) identity(node);
            }
        }
    }
    function describe(node) {
        if (!node || !node.ready || !node.audio) return null;
        const confirmed = confirmedAudio[audioKey(node)];
        const volume = AudioLogic.roundVolume(confirmed ? confirmed.volume : node.audio.volume);
        // Feedback follows the pending target so fast wheel steps don't freeze or rewind on readback.
        const pending = operations[operationKey(node, "volume")];
        return Object.assign(AudioLogic.audioDevicePresentation(node), {
            id: nodeId(node),
            volume: volume,
            requestedVolume: pending ? pending.targetValue : volume,
            muted: confirmed ? confirmed.muted : node.audio.muted
        });
    }
    // The output device each playback stream plays on, by node id: the device end of its links.
    function streamOutputs() {
        const outputs = {};
        const groups = backend.linkGroups ? backend.linkGroups.values : [];
        for (let i = 0; i < groups.length; ++i) {
            const group = groups[i];
            if (!group || !group.source || !group.target) continue;
            if (!isPlaybackStream(group.source) || group.target.isStream || !group.target.isSink) continue;
            outputs[nodeId(group.source)] = nodeId(deviceBehind(group.target));
        }
        return outputs;
    }
    function playbackStreams() {
        if (!active || !mixerConsumersCount || !backend.nodes) return [];
        const outputs = streamOutputs();
        return backend.nodes.values.filter(function(node) {
            return isPlaybackStream(node) && node.ready && node.audio;
        }).map(function(node) {
            const id = existingIdentity(node), key = `stream:${id}`;
            const volumeOperation = operations[`volume:${key}`];
            const muteOperation = operations[`mute:${key}`];
            const props = node.properties || ({});
            const appName = props["application.name"] || props["application.process.binary"]
                || node.description || node.nickname || node.name || "Unknown application";
            const mediaName = props["media.name"] || "";
            const confirmed = confirmedAudio[id];
            const route = routes[id];
            return {
                id: id, nodeId: nodeId(node), appName: String(appName),
                binary: String(props["application.process.binary"] || ""),
                processId: Number(props["application.process.id"]) || 0,
                mediaRole: String(props["media.role"] || ""),
                outputId: route ? route.targetId : (outputs[nodeId(node)] || ""),
                pendingOutput: !!route,
                label: String(mediaName || appName), mediaName: String(mediaName),
                icon: String(props["application.icon-name"] || props["application.icon"] || ""),
                volume: AudioLogic.roundVolume(confirmed ? confirmed.volume : node.audio.volume),
                muted: confirmed ? confirmed.muted : node.audio.muted,
                pendingVolume: !!volumeOperation, pendingMute: !!muteOperation,
                requestedVolume: volumeOperation ? volumeOperation.targetValue
                    : AudioLogic.roundVolume(confirmed ? confirmed.volume : node.audio.volume)
            };
        });
    }
    // Applications reading from a microphone, hardware or virtual. Native objects become plain
    // records so the rules stay in microphone-use.mjs; the sources' native mute is live because
    // every device, virtual sources included, is already bound through watchedNodes.
    function microphoneState() {
        const streams = captureStreams.map(function(node) {
            return { id: nodeId(node), props: node.properties || ({}) };
        });
        // Clients owning a source: a filter's own capture stream shares one, a listener's never does.
        const sourceClients = [];
        const nodes = backend.nodes ? backend.nodes.values : [];
        for (let i = 0; i < nodes.length; ++i) {
            // Streams never own a source; skipping them first keeps this binding off their properties.
            if (!nodes[i] || nodes[i].isStream) continue;
            const props = nodes[i].properties || ({});
            if (!String(props["media.class"] || "").startsWith("Audio/Source")) continue;
            if (props["client.id"] !== undefined) sourceClients.push(String(props["client.id"]));
        }
        const groups = backend.linkGroups ? backend.linkGroups.values : [];
        const links = [];
        for (let i = 0; i < groups.length; ++i) {
            const group = groups[i];
            // A link group can briefly outlive one of its nodes while PipeWire tears it down.
            if (!group || !group.source || !group.target) continue;
            const source = group.source, microphone = deviceBehind(source);
            links.push({
                sourceId: nodeId(source), targetId: nodeId(group.target),
                // The microphone behind a filter answers for it: the filter's own node is not bound.
                sourceClass: String((microphone.properties || ({}))["media.class"] || ""),
                sourceIsStream: !!source.isStream,
                sourceMuted: !!(microphone.audio && microphone.audio.muted)
            });
        }
        const apps = MicrophoneUse.microphoneUsers(streams, links, sourceClients).map(function(user) {
            const entry = DesktopEntries.heuristicLookup(user.key);
            return {
                key: user.key,
                label: entry && entry.name ? String(entry.name) : user.key.charAt(0).toUpperCase() + user.key.slice(1),
                icon: entry && entry.icon ? String(entry.icon) : "",
                muted: user.muted
            };
        });
        return {
            active: apps.length > 0,
            muted: apps.length > 0 && apps.every(function(app) { return app.muted; }),
            apps: apps
        };
    }
    function retainMixer(consumerId) {
        if (typeof consumerId !== "string" || !consumerId) return;
        const firstConsumer = !mixerConsumersCount;
        mixerConsumers = Object.assign({}, mixerConsumers, { [consumerId]: true });
        pruneNodeIdentities();
        // Streams were unbound while nobody watched them, so their cached confirmations may be
        // stale. Rebinding syncs the native values before a stream becomes ready and listed.
        if (firstConsumer) forgetIdleStreamConfirmations();
    }
    function forgetIdleStreamConfirmations() {
        const cache = Object.assign({}, confirmedAudio);
        let changed = false;
        for (let i = 0; i < nodeIdentities.length; ++i) {
            const record = nodeIdentities[i];
            if (!cache[record.token]) continue;
            const writing = Object.keys(operations).some(function(key) { return operations[key].node === record.node; });
            if (writing) continue;
            delete cache[record.token];
            changed = true;
        }
        if (changed) confirmedAudio = cache;
    }
    function releaseMixer(consumerId) {
        if (typeof consumerId !== "string" || !mixerConsumers[consumerId]) return;
        const next = Object.assign({}, mixerConsumers); delete next[consumerId]; mixerConsumers = next;
        if (!mixerConsumersCount) {
            const ids = Object.keys(probes);
            for (let i = 0; i < ids.length; ++i)
                if (!probes[ids[i]].node || probes[ids[i]].node.isStream) invalidateProbe(ids[i]);
        }
    }
    function devices(kind) {
        if (!active || (kind !== "input" && kind !== "output")) return [];
        return AudioLogic.disambiguateAudioDevices(backend.nodes.values
            .filter(function(node) {
                return node && node.ready && node.audio && !node.isStream && !root.isFilter(node) && node.isSink === (kind === "output");
            })
            .map(function(node) { return describe(node); }));
    }
    function findNode(kind, id) {
        if (!active || !backend.nodes) return null;
        return backend.nodes.values.find(function(node) {
            return node && node.ready && node.audio && !node.isStream && !root.isFilter(node)
                && node.isSink === (kind === "output") && nodeId(node) === id;
        }) || null;
    }
    function containsNode(node) { return !!node && !!backend && !!backend.nodes
        && backend.nodes.values.indexOf(node) >= 0 && node.ready; }
    function updateFromNativeSignal(node, field) {
        if (!active || !containsNode(node) || !node.audio) return;
        // An unwatched stream is unbound, so its native values are not live.
        if (node.isStream && (!mixerConsumersCount || !existingIdentity(node))) return;
        const id = audioKey(node);
        // While a write is pending the native value is the optimistic target, not a confirmation.
        if (operations[operationKey(node, "volume")] || operations[operationKey(node, "mute")]) return;
        // Without a cached confirmation the presentation already reads the native value.
        const cached = confirmedAudio[id];
        if (!cached) return;
        // Only the field that changed is taken: after a failed write the other native field
        // may still hold an unconfirmed optimistic value.
        const next = field === "volume"
            ? { volume: node.audio.volume, muted: cached.muted }
            : { volume: cached.volume, muted: node.audio.muted };
        if (next.volume === cached.volume && next.muted === cached.muted) return;
        confirmedAudio = Object.assign({}, confirmedAudio, { [id]: next });
    }
    function updateFromReadback(operation, actual) {
        if (!containsNode(operation.node) || audioKey(operation.node) !== operation.nodeKey) return;
        confirmedAudio = Object.assign({}, confirmedAudio, {
            [operation.nodeKey]: { volume: actual.volume, muted: actual.muted }
        });
    }

    function invalidateProbe(id) {
        const generations = Object.assign({}, probeGenerations, { [id]: (probeGenerations[id] || 0) + 1 });
        probeGenerations = generations;
        const probe = probes[id];
        if (!probe) return;
        const next = Object.assign({}, probes); delete next[id]; probes = next;
        probe.deadline.stop();
        if (probe.running) probe.signal(9);
        probe.destroy();
    }
    // One-shot readback after a write that was not confirmed. Quickshell keeps its optimistic
    // value and emits nothing when the server later settles on that same value, so a late
    // success would otherwise never reach the confirmed state.
    function startProbe(node) {
        if (!active || !containsNode(node) || !node.audio) return;
        if (node.isStream && (!isPlaybackStream(node) || !mixerConsumersCount)) return;
        const id = audioKey(node);
        const writing = operations[operationKey(node, "volume")]
            || operations[operationKey(node, "mute")];
        if (writing || probes[id]) return;
        const probe = probeWorker.createObject(root, {
            nodeKey: id, nodeAddress: nodeId(node), node: node, generation: probeGenerations[id] || 0
        });
        if (!probe) return;
        probes = Object.assign({}, probes, { [id]: probe });
        probe.running = true;
    }
    function finishProbe(probe, actual) {
        if (!probe) return;
        const id = probe.nodeKey;
        const current = probes[id] === probe
            && (probeGenerations[id] || 0) === probe.generation
            && containsNode(probe.node)
            && !operations[operationKey(probe.node, "volume")]
            && !operations[operationKey(probe.node, "mute")]
            && (!probe.node.isStream || mixerConsumersCount > 0);
        if (probes[id] === probe) {
            const next = Object.assign({}, probes); delete next[id]; probes = next;
        }
        probe.deadline.stop();
        if (current && actual) {
            confirmedAudio = Object.assign({}, confirmedAudio, { [id]: actual });
        }
        probe.destroy();
    }

    function begin(key, id, kind, node, field, value, muted) {
        invalidateProbe(audioKey(node));
        if (operations[key]) finishOperation(key, false, "superseded");
        const numericId = nodeId(node), nodeKey = audioKey(node);
        if (!confirmedAudio[nodeKey]) {
            confirmedAudio = Object.assign({}, confirmedAudio, {
                [nodeKey]: { volume: node.audio.volume, muted: node.audio.muted }
            });
        }
        const worker = commandWorker.createObject(root, {
            key: key, requestId: id, kind: kind, nodeId: numericId, field: field,
            targetValue: value, targetMuted: muted
        });
        if (!worker) { finishLater(id, { ok: false, reason: "unavailable" }); return; }
        const operation = { requestId: id, key: key, kind: kind, node: node,
            nodeId: numericId, nodeKey: nodeKey, field: field, targetValue: value, targetMuted: muted,
            worker: worker, deadline: null };
        const next = Object.assign({}, operations, { [key]: operation });
        operations = next;
        if (field === "default") {
            worker.deadline.stop();
            worker.destroy();
            operation.worker = null;
            operation.deadline = defaultDeadline.createObject(root, { key: key });
            if (!operation.deadline) finishOperation(key, false, "unavailable");
            else operation.deadline.start();
        }
        return operation;
    }
    function finishOperation(key, ok, reason, actual) {
        const operation = operations[key];
        if (!operation) return;
        const next = Object.assign({}, operations);
        delete next[key];
        operations = next;
        if (operation.deadline) { operation.deadline.stop(); operation.deadline.destroy(); }
        if (operation.worker) {
            const worker = operation.worker;
            worker.settled = true;
            worker.deadline.stop(); worker.retry.stop(); worker.commandDeadline.stop(); worker.startDeadline.stop();
            if (worker.running) worker.signal(9);
            worker.destroy();
        }
        const result = ok ? operation.field === "default"
            ? { ok: true, id: operation.nodeId }
            : { ok: true, value: actual.volume, muted: actual.muted }
            : { ok: false, reason: reason, id: operation.nodeId };
        if (ok && operation.field !== "default") {
            confirmedAudio = Object.assign({}, confirmedAudio, {
                [operation.nodeKey]: { volume: actual.volume, muted: actual.muted }
            });
        }
        if (!ok && operation.field !== "default"
            && ["superseded", "unavailable", "device-removed", "service-missing", "service-stopped"].indexOf(reason) < 0
            && containsNode(operation.node) && audioKey(operation.node) === operation.nodeKey)
            startProbe(operation.node);
        finishLater(operation.requestId, result);
    }
    function cancelForBackend(reason) {
        const keys = Object.keys(operations);
        for (let i = 0; i < keys.length; ++i) finishOperation(keys[i], false, reason);
        const moves = Object.keys(routes);
        for (let i = 0; i < moves.length; ++i) finishRoute(moves[i], false, reason);
    }
    function validateWrite(kind) {
        if (safeMode) return "safe-mode";
        if (!active) return preview ? "preview" : "unavailable";
        if (kind !== "input" && kind !== "output") return "unsupported";
        return "";
    }
    function setVolume(kind, value) {
        const id = requestId(), error = validateWrite(kind);
        if (error) { finishLater(id, { ok: false, reason: error }); return id; }
        if (!Number.isFinite(value) || value < 0 || value > 1) {
            finishLater(id, { ok: false, reason: "unsupported" }); return id;
        }
        const node = audioNode(kind);
        if (!node) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        const target = Math.round(value * 100) / 100;
        const key = `volume:${kind}:${nodeId(node)}`;
        const operation = begin(key, id, kind, node, "volume", target, false);
        if (operation && operations[key] === operation) {
            node.audio.volume = target;
            operation.worker.running = true;
        }
        return id;
    }
    function streamNode(streamId) {
        if (!active || !mixerConsumersCount || typeof streamId !== "string") return null;
        return backend.nodes.values.find(function(node) {
            return isPlaybackStream(node) && node.ready && node.audio
                && existingIdentity(node) === streamId;
        }) || null;
    }
    function setStreamVolume(streamId, value) {
        const id = requestId();
        if (safeMode || !active) {
            finishLater(id, { ok: false, reason: safeMode ? "safe-mode" : (preview ? "preview" : "unavailable") });
            return id;
        }
        if (!Number.isFinite(value) || value < 0 || value > 1) {
            finishLater(id, { ok: false, reason: "unsupported" }); return id;
        }
        const node = streamNode(streamId);
        if (!node) { finishLater(id, { ok: false, reason: "device-removed" }); return id; }
        const target = Math.round(value * 100) / 100, key = `volume:stream:${streamId}`;
        const operation = begin(key, id, "stream", node, "volume", target, false);
        if (operation && operations[key] === operation && containsNode(node) && existingIdentity(node) === streamId) {
            node.audio.volume = target;
            operation.worker.running = true;
        }
        return id;
    }
    // A failed native write may leave an optimistic property behind. Subsequent input starts
    // from what is shown, except for repeated toggles while a request is still in flight.
    function requestedMute(node) {
        const pending = operations[operationKey(node, "mute")];
        const confirmed = confirmedAudio[audioKey(node)];
        return pending ? pending.targetMuted : confirmed ? confirmed.muted : node.audio.muted;
    }
    function toggleStreamMute(streamId) {
        const id = requestId();
        if (safeMode || !active) {
            finishLater(id, { ok: false, reason: safeMode ? "safe-mode" : (preview ? "preview" : "unavailable") });
            return id;
        }
        const node = streamNode(streamId);
        if (!node) { finishLater(id, { ok: false, reason: "device-removed" }); return id; }
        const muted = !requestedMute(node), key = `mute:stream:${streamId}`;
        const operation = begin(key, id, "stream", node, "muted", 0, muted);
        if (operation && operations[key] === operation && containsNode(node) && existingIdentity(node) === streamId) {
            node.audio.muted = muted;
            operation.worker.running = true;
        }
        return id;
    }
    // Sends one playback stream to an output device; the default device clears the choice, so the
    // stream follows the default again. WirePlumber remembers the choice for that application.
    function setStreamOutput(streamId, outputId) {
        const id = requestId();
        if (safeMode || !active) {
            finishLater(id, { ok: false, reason: safeMode ? "safe-mode" : (preview ? "preview" : "unavailable") });
            return id;
        }
        const node = streamNode(streamId);
        if (!node) { finishLater(id, { ok: false, reason: "device-removed" }); return id; }
        const device = typeof outputId === "string" ? findNode("output", outputId) : null;
        if (!device) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        const toDefault = !!backend.defaultAudioSink && nodeId(backend.defaultAudioSink) === outputId;
        const command = SoundMix.routeCommand(nodeId(node), String(device.name || ""), toDefault);
        if (!command) { finishLater(id, { ok: false, reason: "unsupported" }); return id; }
        finishRoute(streamId, false, "superseded");
        if (backendOverride) {
            const ok = typeof backend.moveStream === "function" && backend.moveStream(node, device) !== false;
            finishLater(id, { ok: ok, reason: ok ? "ok" : "unavailable" });
            return id;
        }
        const worker = routeWorker.createObject(root, { streamId: streamId, command: command });
        if (!worker) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        routes = Object.assign({}, routes, { [streamId]: {
            requestId: id, targetId: outputId, target: device, worker: worker
        } });
        worker.running = true;
        return id;
    }
    function finishRoute(streamId, ok, reason) {
        const route = routes[streamId];
        if (!route) return;
        const next = Object.assign({}, routes);
        delete next[streamId];
        routes = next;
        if (route.worker) {
            route.worker.settled = true;
            route.worker.deadline.stop();
            if (route.worker.running) route.worker.signal(9);
            route.worker.destroy();
        }
        finishLater(route.requestId, ok ? { ok: true, id: route.targetId } : { ok: false, reason: reason });
    }
    // A move is done once the stream's link reaches the device it was sent to.
    function checkRoutes() {
        const ids = Object.keys(routes);
        if (!ids.length) return;
        const groups = active && backend.linkGroups ? backend.linkGroups.values : [];
        for (let i = 0; i < ids.length; ++i) {
            const route = routes[ids[i]], node = streamNode(ids[i]);
            // PipeWire can reuse a numeric id. Only the original endpoints confirm the move.
            if (!node || !containsNode(route.target)) finishRoute(ids[i], false, "device-removed");
            else if (route.worker && route.worker.written && groups.some(function(group) {
                return group && group.source === node && root.deviceBehind(group.target) === route.target;
            })) finishRoute(ids[i], true, "ok");
        }
    }
    property Component routeWorker: Component {
        Process {
            id: mover
            required property string streamId
            property bool settled: false
            property bool written: false
            stdout: SplitParser { splitMarker: "" }
            stderr: SplitParser { splitMarker: "" }
            property Timer deadline: Timer {
                interval: 3000
                running: true
                onTriggered: root.finishRoute(mover.streamId, false, "timeout")
            }
            onExited: function(code, exitStatus) {
                if (settled) return;
                if (code !== 0 || exitStatus !== 0) { root.finishRoute(streamId, false, "io"); return; }
                written = true;
                root.checkRoutes();
            }
        }
    }
    property Connections linkChanges: Connections {
        target: root.backend && root.backend.linkGroups ? root.backend.linkGroups : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.checkRoutes(); }
    }
    function adjustVolume(kind, steps) {
        const node = audioNode(kind);
        if (!node || !Number.isInteger(steps)) {
            const id = requestId();
            finishLater(id, { ok: false, reason: node ? "unsupported" : "unavailable" });
            return id;
        }
        const pending = operations[operationKey(node, "volume")];
        const confirmed = confirmedAudio[audioKey(node)];
        const start = pending ? pending.targetValue : confirmed ? confirmed.volume : node.audio.volume;
        const volume = AudioLogic.adjustedVolume(start, steps);
        return setVolume(kind, Math.round(volume * 100) / 100);
    }
    function toggleMute(kind) {
        const id = requestId(), error = validateWrite(kind);
        if (error) { finishLater(id, { ok: false, reason: error }); return id; }
        const node = audioNode(kind);
        if (!node) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        const muted = !requestedMute(node);
        const key = `mute:${kind}:${nodeId(node)}`;
        const operation = begin(key, id, kind, node, "muted", 0, muted);
        if (operation && operations[key] === operation) {
            node.audio.muted = muted;
            operation.worker.running = true;
        }
        return id;
    }
    // Like toggleMute, but to a given state; asking for the state the device is already in succeeds at once.
    function setMuted(kind, muted) {
        const id = requestId(), error = validateWrite(kind);
        if (error) { finishLater(id, { ok: false, reason: error }); return id; }
        if (typeof muted !== "boolean") { finishLater(id, { ok: false, reason: "unsupported" }); return id; }
        const node = audioNode(kind);
        if (!node) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        const key = `mute:${kind}:${nodeId(node)}`;
        if (!operations[key] && node.audio.muted === muted && requestedMute(node) === muted) {
            finishLater(id, { ok: true, value: describe(node).volume, muted: muted });
            return id;
        }
        const operation = begin(key, id, kind, node, "muted", 0, muted);
        if (operation && operations[key] === operation) {
            node.audio.muted = muted;
            operation.worker.running = true;
        }
        return id;
    }
    function setDefault(kind, id) {
        const request = requestId(), error = validateWrite(kind);
        if (error) { finishLater(request, { ok: false, reason: error }); return request; }
        if (typeof id !== "string") { finishLater(request, { ok: false, reason: "unsupported" }); return request; }
        const node = findNode(kind, id);
        if (!node) { finishLater(request, { ok: false, reason: "unavailable" }); return request; }
        const current = kind === "input" ? backend.defaultAudioSource : backend.defaultAudioSink;
        if (current && nodeId(current) === id && !operations[`default:${kind}`]) {
            finishLater(request, { ok: true, id: id }); return request;
        }
        const key = `default:${kind}`;
        if (!begin(key, request, kind, node, "default", 0, false)) return request;
        if (backendOverride) backend.setDefault(kind, node);
        else if (kind === "input") backend.preferredDefaultAudioSource = node;
        else backend.preferredDefaultAudioSink = node;
        checkDefault(kind);
        return request;
    }
    function cycleDefault(kind, steps) {
        const id = requestId();
        if (!Number.isInteger(steps)) { finishLater(id, { ok: false, reason: "unsupported" }); return id; }
        if (safeMode || !active) {
            finishLater(id, { ok: false, reason: safeMode ? "safe-mode" : "unavailable" }); return id;
        }
        const current = kind === "input" ? backend.defaultAudioSource : backend.defaultAudioSink;
        const nodes = devices(kind);
        const pending = operations[`default:${kind}`];
        const currentId = pending ? pending.nodeId : nodeId(current);
        const next = AudioLogic.nextDeviceIndex(nodes, currentId, steps);
        if (next < 0) { finishLater(id, { ok: false, reason: "unavailable" }); return id; }
        return setDefault(kind, nodes[next].id);
    }
    function checkDefault(kind) {
        const key = `default:${kind}`, operation = operations[key];
        if (!operation) return;
        const actual = kind === "input" ? backend.defaultAudioSource : backend.defaultAudioSink;
        if (!containsNode(operation.node)) finishOperation(key, false, "device-removed");
        else if (actual && nodeId(actual) === operation.nodeId) finishOperation(key, true, "ok");
    }
    function checkOperations() {
        if (!active) {
            cancelForBackend("service-missing");
            const probeIds = Object.keys(probes);
            for (let i = 0; i < probeIds.length; ++i) invalidateProbe(probeIds[i]);
            confirmedAudio = ({});
            nodeIdentities = [];
            knownNodes = [];
            return;
        }
        pruneNodeIdentities();
        checkRoutes();
        const keys = Object.keys(operations);
        for (let i = 0; i < keys.length; ++i) {
            const operation = operations[keys[i]];
            if (!containsNode(operation.node)) finishOperation(keys[i], false, "device-removed");
            else if (operation.field === "default") checkDefault(operation.kind);
        }
    }

    property Connections backendChanges: Connections {
        target: root.backend
        function onReadyChanged() { root.checkOperations(); }
        function onDefaultAudioSinkChanged() { root.checkDefault("output"); }
        function onDefaultAudioSourceChanged() { root.checkDefault("input"); }
    }
    property Instantiator nativeAudioChanges: Instantiator {
        model: root.watchedNodes
        delegate: Connections {
            required property var modelData
            target: modelData ? modelData.audio : null
            ignoreUnknownSignals: true
            function onVolumesChanged() { root.updateFromNativeSignal(modelData, "volume"); }
            function onMutedChanged() { root.updateFromNativeSignal(modelData, "muted"); }
        }
    }
    property Connections nodesChanges: Connections {
        target: root.backend ? root.backend.nodes : null
        function onValuesChanged() { root.checkOperations(); }
    }
    property PwObjectTracker tracker: PwObjectTracker {
        objects: root.backendOverride ? [] : root.watchedNodes
    }
    // Stream properties (application name, media class) are only valid while the node is bound.
    property PwObjectTracker captureTracker: PwObjectTracker {
        objects: root.backendOverride ? [] : root.captureStreams
    }
    Component.onDestruction: cancelForBackend("service-stopped")
}
