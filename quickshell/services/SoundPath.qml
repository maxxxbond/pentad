import QtQuick
import "../logic/signal-path.mjs" as Rules
import "../logic/sound-mix.mjs" as Mix
import "../logic/status-reads.mjs" as StatusReads

// What reaches the output device (logic/signal-path.mjs): reads the path of every sound while a view
// holds the service, lets PipeWire follow the track's sample rate, and keeps one output for music.
// The two settings are saved with the sound filters and are off at first.
QtObject {
    id: root
    property var audio: null
    property var filters: null
    property bool preview: false
    property bool safeMode: false
    readonly property var quality: filters && filters.document.quality ? filters.document.quality : Rules.qualityDefaults
    readonly property bool ready: !preview && !safeMode && !!audio && audio.active && !!filters

    // ---- the path ----

    property var paths: []
    property bool known: false
    property var consumers: Object.create(null)
    readonly property bool held: Object.keys(consumers).length > 0
    property bool reading: false
    function acquire(id) {
        consumers = StatusReads.withConsumer(consumers, id);
    }
    function release(id) {
        consumers = StatusReads.withoutConsumer(consumers, id);
    }
    property Timer poll: Timer {
        interval: 3000
        repeat: true
        triggeredOnStart: true
        running: root.held && root.ready
        onTriggered: root.read()
        onRunningChanged: if (!running)
            root.known = false
    }
    function read() {
        if (reading)
            return;
        reading = true;
        filters.request({
            operation: "path"
        }, 8000, function (reply) {
            root.reading = false;
            const next = Rules.parsePaths(reply);
            if (JSON.stringify(next) !== JSON.stringify(root.paths))
                root.paths = next;
            root.known = true;
        });
    }
    function othersOn(path) {
        return paths.filter(function (item) {
            return item.device.name === path.device.name;
        }).length - 1;
    }

    // ---- the track's sample rate ----

    // Whether the setting is in force in the PipeWire that runs now.
    property bool following: false
    property bool followFailed: false
    readonly property bool wantsFollow: ready && quality.follow
    // PipeWire forgets the rates when it restarts, and `ready` drops with it.
    onReadyChanged: if (!ready)
        following = false
    onWantsFollowChanged: applyFollow()
    function applyFollow() {
        if (!ready || wantsFollow === following)
            return;
        const on = wantsFollow;
        following = on;
        filters.request({
            operation: "follow",
            on: on,
            before: quality.before
        }, 12000, function (reply) {
            root.followFailed = !reply || !reply.ok;
            if (root.followFailed) {
                root.following = !on;
                return;
            }
            if (JSON.stringify(reply.before) !== JSON.stringify(root.quality.before))
                root.filters.setQuality({
                    before: reply.before
                });
            root.applyFollow();
        });
    }

    // ---- an output kept for music ----

    readonly property bool wantsMusic: ready && quality.output !== ""
    readonly property var audioState: ready && audio.state.kind === "ready" ? audio.state.value : null
    readonly property string musicDevice: wantsMusic ? deviceId(quality.output) : ""
    // Moved once per stream: a stream the person sends elsewhere stays there.
    property var moved: ({})
    property bool defaultMoved: false
    readonly property string streamKey: musicDevice !== "" && audioState ? audioState.streams.map(function (stream) {
        return stream.id + ":" + stream.outputId;
    }).join(" ") : ""
    onWantsMusicChanged: if (wantsMusic)
        audio.retainMixer("music-output")
    onMusicDeviceChanged: {
        moved = {};
        defaultMoved = false;
        if (musicDevice !== "")
            place.restart();
    }
    onStreamKeyChanged: if (musicDevice !== "")
        place.restart()
    property Timer place: Timer {
        interval: 300
        onTriggered: root.placeMusic()
    }
    function deviceId(name) {
        const device = audioState ? audioState.outputs.find(function (item) {
            return root.audio.outputName(item.id) === name;
        }) : null;
        return device ? device.id : "";
    }
    function outputIds() {
        return audioState.outputs.map(function (item) {
            return item.id;
        });
    }
    function placeMusic() {
        if (musicDevice === "" || !audioState || !audioState.output)
            return;
        const plan = Rules.planMusicOutput(musicDevice, audioState.streams, audioState.output.id, outputIds());
        if (!plan)
            return;
        // The default moves away once, when the mode starts or the device connects; chosen again by
        // hand later, it stays.
        if (plan.output !== "" && !defaultMoved) {
            defaultMoved = true;
            audio.setDefault("output", plan.output);
            // Most sounds follow the default by themselves; the rest is looked at after that.
            place.restart();
            return;
        }
        defaultMoved = true;
        for (const move of plan.moves) {
            if (moved[move.id])
                continue;
            moved[move.id] = true;
            audio.setStreamOutput(move.id, move.to);
        }
    }
    // `name` '' gives the device back: it is the default output again if it was before, and music
    // follows the default.
    function keepForMusic(name, label) {
        if (!filters || !filters.writable)
            return;
        const before = quality.output !== "" ? deviceId(quality.output) : "";
        if (before !== "" && name !== quality.output) {
            const home = quality.returns ? before : audioState.output.id;
            const placed = audioState.streams.filter(function (stream) {
                return root.moved[stream.id] || (stream.outputId === before && Mix.streamRole(stream) === "music");
            });
            if (home !== audioState.output.id)
                audio.setDefault("output", home);
            leaving = placed.map(function (stream) {
                return stream.id;
            });
            settleLeaving.restart();
        }
        const current = audioState && audioState.output ? audio.outputName(audioState.output.id) : "";
        filters.setQuality({
            output: name,
            outputLabel: label || "",
            returns: name !== "" && name === current
        });
        if (name === "")
            settleLeaving.restart();
    }
    property var leaving: []
    // The default output is back by now, so sending the moved sounds there clears their own targets.
    property Timer settleLeaving: Timer {
        interval: 600
        onTriggered: {
            if (root.audioState && root.audioState.output)
                for (const id of root.leaving)
                    root.audio.setStreamOutput(id, root.audioState.output.id);
            root.leaving = [];
            if (!root.wantsMusic && root.audio)
                root.audio.releaseMixer("music-output");
        }
    }
}
