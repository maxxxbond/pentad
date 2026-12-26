pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Rules
import "../../logic/voice.mjs" as Voice

// Settings → Sound → Microphone → Your voice: the switch of the microphone's filters, setting them up by
// listening to the person, and their recorded sample before and after the filters
// (services/SoundFilters.qml, logic/voice.mjs).
Column {
    id: root
    required property var services
    // The heading slot of the section around this panel (SettingsSection.accessorySlot).
    property Item headerSlot: null
    readonly property var filters: services.soundFilters || null
    readonly property var chain: filters ? filters.chain(Rules.MIC_CHAIN) : ({
            on: false,
            modules: []
        })
    readonly property bool ready: !!filters && filters.writable && filters.capabilities.known
    readonly property string phase: filters ? filters.phase : ""
    readonly property string failure: filters && chain.on ? filters.failureOf(Rules.MIC_CHAIN) : ""
    readonly property var audioState: services.audio ? services.audio.state : ({
            kind: "unavailable"
        })
    readonly property string microphone: audioState.kind === "ready" && audioState.value.input ? services.audio.inputName(audioState.value.input.id) : ""
    // Whether the sample plays through the filters.
    property bool after: true
    objectName: "settings-section-fields"

    function t(source, args) {
        return services.text(source, args);
    }
    function icon(name) {
        return Qt.resolvedUrl("../../assets/icons/material/" + name + "-symbolic.svg");
    }

    property var held: null
    Component.onCompleted: {
        held = filters;
        if (held)
            held.acquire("settings-voice");
    }
    Component.onDestruction: if (held)
        held.release("settings-voice")

    PentadToggle {
        objectName: "settings-voice-switch"
        parent: root.headerSlot ? root.headerSlot : switchFallback
        implicitHeight: Metrics.controlSmall
        accessibleName: root.t("Microphone filters")
        checked: root.chain.on
        requestedEnabled: root.ready && root.phase === ""
        onToggled: {
            root.filters.setChain(Rules.MIC_CHAIN, checked && !root.chain.modules.length ? Voice.startChain(root.chain, root.filters.capabilities) : Object.assign({}, root.chain, {
                on: checked
            }));
            checked = Qt.binding(function () {
                return root.chain.on;
            });
        }
    }
    // Outside a section (no heading to hold it) the switch keeps a row of its own.
    SettingsRow {
        visible: !root.headerSlot
        width: root.width
        label: root.t("Filters")
        Row {
            id: switchFallback
        }
    }
    SettingsRow {
        visible: root.failure !== ""
        width: root.width
        label: root.t(Rules.errorText(root.failure))
        PentadButton {
            objectName: "settings-voice-again"
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
            text: root.t("Try again")
            onClicked: root.filters.tryAgain(Rules.MIC_CHAIN)
        }
    }
    SettingsRow {
        visible: !!root.filters && root.filters.saveError !== ""
        width: root.width
        label: root.t("Could not save the filters.")
    }
    SettingsRow {
        id: tuning
        width: root.width
        label: root.phase === "quiet" ? root.t("Stay quiet, listening to the room… {seconds}", {
            seconds: root.filters.secondsLeft
        }) : root.phase === "speech" ? root.t("Now talk as you usually do… {seconds}", {
            seconds: root.filters.secondsLeft
        }) : root.phase === "measuring" ? root.t("Setting up…") : root.t("Tune to my voice")
        helpText: root.phase === "" ? root.t("Listens to the quiet room for {quiet} seconds and to your voice for {speech}, then sets the sliders below. The recording stays in memory and is removed when you leave this page.", {
            quiet: Voice.QUIET_SECONDS,
            speech: Voice.SPEECH_SECONDS
        }) : ""
        infoAccessibleName: root.t("About this setting")
        error: !!root.filters && root.filters.sampleError !== ""
        errorText: error ? root.t(Voice.sampleError(root.filters.sampleError)) : ""
        PentadButton {
            objectName: "settings-voice-tune"
            controlHeight: Metrics.controlSmall
            variant: root.phase === "" && !root.filters?.sampleReady ? "primary" : "secondary"
            restFill: Theme.tokens.surfaceOverlay
            leadingIcon: root.icon(root.phase === "" ? "media/mic" : "activity/stop-circle")
            text: root.phase !== "" ? root.t("Stop") : root.filters && root.filters.sampleReady ? root.t("Again") : root.t("Start")
            accessibleName: root.phase !== "" ? root.t("Stop") : root.t("Tune to my voice")
            requestedEnabled: root.ready && root.filters.canSample
            onClicked: root.phase === "" ? root.filters.recordSample() : root.filters.cancelSample()
        }
    }
    SettingsRow {
        visible: !!root.filters && root.filters.sampleReady
        width: root.width
        label: root.t("Your sample")
        helpText: root.t("Move the sliders while it plays to hear the difference.")
        infoAccessibleName: root.t("About this setting")
        Row {
            spacing: Metrics.space3
            PentadSegmented {
                objectName: "settings-voice-compare"
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surface
                accessibleName: root.t("Your sample")
                options: [
                    {
                        value: false,
                        label: root.t("Before")
                    },
                    {
                        value: true,
                        label: root.t("After")
                    }
                ]
                value: root.after
                onActivated: function (value) {
                    const playing = root.filters.samplePlaying;
                    root.after = value;
                    if (playing)
                        root.filters.playSample(value);
                }
            }
            PentadButton {
                objectName: "settings-voice-play"
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                leadingIcon: root.icon(root.filters && root.filters.samplePlaying ? "activity/stop-circle" : "media/play-arrow")
                text: root.filters && root.filters.samplePlaying ? root.t("Stop") : root.t("Play")
                onClicked: root.filters.samplePlaying ? root.filters.stopSample() : root.filters.playSample(root.after)
            }
        }
    }
    SettingsRow {
        visible: !!root.filters && !root.filters.preview && root.microphone !== ""
        width: root.width
        label: root.t("What apps hear")
        controlWidth: 2 * Metrics.settingsFieldWidth
        SoundLevel {
            objectName: "settings-voice-level"
            width: parent ? parent.width : implicitWidth
            nodeName: root.phase === "" && root.filters && root.filters.statusOf(Rules.MIC_CHAIN) === "on" ? Rules.nodeName(Rules.MIC_CHAIN) : root.microphone
        }
    }
}
