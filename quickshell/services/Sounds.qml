import QtQuick
import Quickshell
import Quickshell.Io
import qs.theme
import '../logic/sounds.mjs' as Rules

// Interface sounds (logic/sounds.mjs): a short sound for a screenshot, a notification, a recording,
// a device and an error. Features call play(name); the level, the device list and the capture tools
// are watched here. Nothing plays in preview or safe mode, nor during the first seconds after start,
// when every device and level is read for the first time.
QtObject {
    id: root
    property var config
    property var audio
    property var desktop
    property var screenshot
    property var jobs
    property var gameMode
    property var instantReplay
    property var quickSettings
    property var gamepad
    property bool preview: false
    property bool safeMode: false

    readonly property bool active: !preview && !safeMode
    readonly property var document: config && config.documents ? config.documents.interface : null
    readonly property var settings: Rules.soundSettings(document)
    readonly property string directory: decodeURIComponent(String(Qt.resolvedUrl('../assets/sounds')).replace(/^file:\/\//, ''))
    property bool ready: false
    property var lastPlayed: ({})
    property var previousAudio: null
    property var previousDevices: []
    property string lastDeviceSound: ""
    property double lastDeviceSoundAt: 0
    property var previousDocument: null

    // A held dial can pass several teeth in one pointer sample. Unlike the occasional interface
    // sounds, it must never spawn concurrent players; the UI caps outstanding beats and clears
    // them on release. This one process has no queue and is silent without a confirmed output.
    readonly property bool ratchetEnabled: active && ready && !Theme.tokens.reducedMotion
        && Rules.canPlayRatchet(settings, audioState)
    property Process dialPlayer: Process {
        command: Rules.playCommand(Rules.soundPath(root.directory, "ratchet"), root.settings.volume)
    }
    function playRatchet() {
        if (!ratchetEnabled || dialPlayer.running) return false;
        dialPlayer.running = true;
        return true;
    }
    onRatchetEnabledChanged: if (!ratchetEnabled && dialPlayer && dialPlayer.running) dialPlayer.running = false

    // Plays `name` when the settings allow it now. `force` skips the settings, for a feature with its
    // own switch (game captures); the level still applies.
    function play(name, force) {
        if (!active || !ready || name === "ratchet" || !Rules.SOUNDS[name]) return false;
        const now = Date.now();
        const allowed = force === true
            ? settings.enabled && !(Rules.MIN_GAP_MS[name] && now - (lastPlayed[name] || 0) < Rules.MIN_GAP_MS[name])
            : Rules.shouldPlay(name, settings, {
                playing: !!gameMode && gameMode.playing === true, lastPlayed: lastPlayed, now: now });
        if (!allowed) return false;
        lastPlayed = Object.assign({}, lastPlayed, { [name]: now });
        Quickshell.execDetached(Rules.playCommand(Rules.soundPath(directory, name), settings.volume));
        return true;
    }

    property Timer settle: Timer {
        interval: 3000
        running: root.active
        onTriggered: root.ready = true
    }

    readonly property var audioState: audio ? audio.state : null
    onAudioStateChanged: {
        const before = previousAudio;
        previousAudio = audioState;
        // The sound popup's own slider is heard through the speakers already; keys and the wheel tick.
        if (audio && Date.now() < audio.contextualFeedbackUntil) return;
        if (Rules.volumeStep(before, audioState)) play('volume');
    }

    readonly property var deviceList: {
        const state = active && quickSettings ? quickSettings.state : null;
        const bluetooth = state && state.kind === 'ready' && state.value ? state.value.bluetoothDevices : [];
        return Rules.deviceKeys(bluetooth, gamepad ? gamepad.connected : []);
    }
    onDeviceListChanged: {
        const change = Rules.deviceChange(previousDevices, deviceList);
        previousDevices = deviceList;
        if (!change) return;
        const now = Date.now();
        if (change === lastDeviceSound && now - lastDeviceSoundAt < Rules.DEVICE_SOUND_GAP_MS) return;
        lastDeviceSound = change;
        lastDeviceSoundAt = now;
        play(change);
    }

    // A screen recording (Desktop) or a recording of the whole game (InstantReplay) just began.
    readonly property bool recording: (!!desktop && desktop.recording === true)
        || (!!instantReplay && instantReplay.recording === true)
    onRecordingChanged: if (recording) play('record-start')

    property Connections desktopConnections: Connections {
        target: root.desktop
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            if (Rules.isGameCapture(kind)) {
                if (result && result.ok !== true) root.play(Rules.soundForTool(kind, result));
                return;
            }
            const name = Rules.soundForTool(kind, result);
            if (name) root.play(name);
        }
    }
    property Connections screenshotConnections: Connections {
        target: root.screenshot
        ignoreUnknownSignals: true
        function onLastExportChanged() {
            const name = Rules.soundForExport(root.screenshot.lastExport);
            if (name) root.play(name);
        }
    }
    property Connections jobConnections: Connections {
        target: root.jobs
        ignoreUnknownSignals: true
        function onJobFinished(jobId, result) {
            const name = Rules.soundForJob(result);
            if (name) root.play(name);
        }
    }

    // Turning a group on, or the main switch, plays a sample; moving the level plays a notification at
    // the new level once the slider rests.
    onDocumentChanged: {
        const before = previousDocument;
        previousDocument = document;
        if (!before || !ready) return;
        const group = Rules.groupTurnedOn(before, document);
        if (group) {
            play(Rules.GROUP_SAMPLES[group], true);
            return;
        }
        if (Rules.soundSettings(before).volume !== settings.volume) levelSample.restart();
    }
    property Timer levelSample: Timer {
        interval: 250
        onTriggered: root.play('notification', true)
    }

    Component.onCompleted: {
        previousAudio = audioState;
        previousDevices = deviceList;
        previousDocument = document;
    }
}
