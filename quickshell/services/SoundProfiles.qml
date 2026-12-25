import QtQuick
import "../logic/sound-profiles.mjs" as Rules

// The Music, Games and Calls profiles (Settings → Sound → Profiles): follows a game or a call, moves
// the output, its volume and its equalizer to the profile, and puts back what the person had when
// it ends. The rules are logic/sound-profiles.mjs; the profiles are saved with the sound filters.
QtObject {
    id: root
    property var audio: null
    property var filters: null
    // A game is open, also behind another window: Alt+Tab must not move the sound.
    property bool playing: false
    property bool preview: false
    property bool safeMode: false

    readonly property var profiles: filters && filters.document.profiles ? filters.document.profiles : Rules.profileDefaults
    readonly property bool ready: !preview && !safeMode && !!audio && audio.state.kind === "ready" && !!audio.state.value.output
    // The microphone is watched only for a Calls profile that does something.
    readonly property bool calling: ready && profiles.auto && Rules.changesSomething(profiles.call) && Rules.inCall(audio.state.value.microphone.apps)
    readonly property string heard: Rules.detectedProfile(profiles, playing, calling)
    // `heard` once it lasted.
    property string detected: ""
    property string chosen: ""
    property string over: ""
    readonly property string current: Rules.activeProfile(profiles, detected, chosen, over)

    onHeardChanged: {
        settle.interval = heard === "" || (detected === "call" && heard !== "call") ? Rules.END_MS : Rules.START_MS;
        settle.restart();
    }
    property Timer settle: Timer {
        onTriggered: {
            root.detected = root.heard;
            if (root.detected === "")
                root.over = "";
        }
    }
    function choose(kind) {
        over = detected;
        chosen = kind;
    }

    // ---- carrying a profile out ----

    property var held: null
    property var steps: []
    property string request: ""
    readonly property var profile: current !== "" ? profiles[current] : null
    // Saving another part of the sound document must not undo a volume the person moved since.
    readonly property string wish: JSON.stringify([current, profile])
    onWishChanged: soon.restart()
    // Headphones that connect during a game get its profile then.
    readonly property bool arrived: ready && !!profile && profile.output !== "" && audio.outputNames.indexOf(profile.output) >= 0
    onArrivedChanged: if (arrived)
        soon.restart()
    onReadyChanged: if (ready)
        soon.restart()
    property Timer soon: Timer {
        interval: 150
        onTriggered: root.follow()
    }

    function now() {
        const volumes = {};
        const value = audio.state.value;
        for (const device of value.outputs)
            volumes[audio.outputName(device.id)] = device.volume;
        const output = audio.outputName(value.output.id);
        volumes[output] = value.output.volume;
        return {
            output: output,
            volumes: volumes
        };
    }
    function follow() {
        if (!ready)
            return;
        if (request !== "") {
            soon.restart();
            return;
        }
        const plan = Rules.planProfile(held, current, profile, now());
        held = plan.held;
        steps = plan.steps;
        step();
    }
    function step() {
        if (steps.length === 0) {
            tune();
            return;
        }
        const next = steps[0];
        steps = steps.slice(1);
        if (next.kind === "volume") {
            request = audio.setVolume("output", next.value);
            return;
        }
        const device = audio.state.value.outputs.find(function (item) {
            return root.audio.outputName(item.id) === next.name;
        });
        request = audio.setDefault("output", device ? device.id : "");
    }
    property Connections answers: Connections {
        target: root.audio
        function onCommandFinished(id, result) {
            if (root.request === "" || id !== root.request)
                return;
            root.request = "";
            // Without the right output the next volume would land on the wrong one.
            if (!result || !result.ok) {
                root.steps = [];
                if (root.held)
                    root.held = Object.assign({}, root.held, {
                        volume: null
                    });
            }
            root.step();
        }
    }

    // The equalizer goes with the output in use.
    readonly property string output: ready ? audio.outputName(audio.state.value.output.id) : ""
    onOutputChanged: tune()
    function tune() {
        if (!filters || !ready)
            return;
        const preset = profile ? profile.preset : "";
        const before = filters.overlay;
        if (before && before.output === output && before.preset === preset && before.kind === current)
            return;
        filters.overlay = preset !== "" ? {
            output: output,
            preset: preset,
            kind: current
        } : null;
    }
}
