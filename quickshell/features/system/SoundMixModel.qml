import QtQuick
import "../../logic/sound-mix.mjs" as MixLogic

// The sound mix without a look: which kinds of sound play now (logic/sound-mix.mjs mixGroups), their
// levels, and the calls that change them. SoundMix.qml draws it as capsules on the island, the game hub's Now tab
// as slim levels (features/gamecapture/GameHubLevels.qml).
Item {
    id: root
    required property var services
    property string consumerId: "sound-mix"
    property bool presented: false
    visible: false
    readonly property var audio: services && services.audio ? services.audio : null
    readonly property var audioState: audio && audio.state && audio.state.kind === "ready" ? audio.state.value : null
    readonly property var streams: audioState && Array.isArray(audioState.streams) ? audioState.streams : []
    readonly property var outputs: audioState && Array.isArray(audioState.outputs) ? audioState.outputs : []
    readonly property var games: services && services.gameMode && Array.isArray(services.gameMode.audioGames)
        ? services.gameMode.audioGames : []
    readonly property var groups: MixLogic.mixGroups(streams, games)
    readonly property bool writable: !!audio && audio.active === true && audio.safeMode !== true
    readonly property bool hasGame: groups.some(function (group) { return group.role === "game"; })
    property string errorText: ""
    // Rows keep their delegate while the role stays, so a passing snapshot never replaces a level under a drag.
    property var roles: []
    onGroupsChanged: syncRoles()
    function syncRoles() {
        const next = groups.map(function (group) { return group.role; });
        if (next.join(",") !== roles.join(",")) roles = next;
    }
    property var heldAudio: null
    property string heldConsumerId: ""

    function tr(source, args) {
        return services && typeof services.text === "function" ? services.text(source, args) : source;
    }
    function outputFor(id) {
        return outputs.find(function (output) { return String(output.id) === String(id); }) || null;
    }
    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/" + path).toString();
    }
    function remember(request) {
        errorText = "";
        if (request) pending = Object.assign({}, pending, { [String(request)]: true });
    }
    property var pending: ({})
    function setLevel(group, value) {
        if (!writable) return;
        for (let i = 0; i < group.ids.length; ++i) remember(audio.setStreamVolume(group.ids[i], value));
    }
    function toggleMute(group) {
        if (!writable) return;
        const ids = MixLogic.muteTargets(group, streams);
        for (let i = 0; i < ids.length; ++i) remember(audio.toggleStreamMute(ids[i]));
    }
    function switchOutput(group, step) {
        if (!writable || typeof audio.setStreamOutput !== "function") return;
        const fallback = audioState && audioState.output ? audioState.output.id : "";
        const next = MixLogic.nextOutput(outputs, group.outputId || fallback, step);
        if (!next) return;
        for (let i = 0; i < group.ids.length; ++i) remember(audio.setStreamOutput(group.ids[i], next));
    }

    function syncConsumer() {
        const wanted = presented && audio && consumerId;
        if (heldAudio && (!wanted || heldAudio !== audio || heldConsumerId !== consumerId)) {
            if (typeof heldAudio.releaseMixer === "function") heldAudio.releaseMixer(heldConsumerId);
            heldAudio = null;
            heldConsumerId = "";
        }
        if (wanted && !heldAudio && typeof audio.retainMixer === "function") {
            audio.retainMixer(consumerId);
            heldAudio = audio;
            heldConsumerId = consumerId;
        }
    }
    onPresentedChanged: syncConsumer()
    onAudioChanged: syncConsumer()
    onConsumerIdChanged: syncConsumer()
    Component.onCompleted: { syncRoles(); syncConsumer(); }
    Component.onDestruction: {
        if (heldAudio && typeof heldAudio.releaseMixer === "function") heldAudio.releaseMixer(heldConsumerId);
    }

    Connections {
        target: root.audio
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) {
            const request = String(requestId);
            if (!root.pending[request]) return;
            const next = Object.assign({}, root.pending);
            delete next[request];
            root.pending = next;
            if (result && !result.ok && result.reason !== "superseded")
                root.errorText = result.reason === "timeout" ? root.tr("The device did not answer in time.")
                    : root.tr("Could not change the sound mix.");
        }
    }
}
