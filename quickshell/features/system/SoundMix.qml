pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-mix.mjs" as MixLogic

// The island's sound mix: one level for each kind of sound that plays (the game, voice chat, music),
// with the role's icon as its mute button and, at the end of the capsule, the output device it plays
// on; pressing the device sends the whole role to the next one. Rows come from logic/sound-mix.mjs.
// Applications outside these roles keep their own levels in the sound popup's app list.
Column {
    id: root
    required property var services
    property string consumerId: "sound-mix"
    property bool presented: false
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

    spacing: Metrics.space1
    visible: groups.length > 0
    Accessible.role: Accessible.Grouping
    Accessible.name: tr("Sound mix")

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

    Repeater {
        model: root.roles
        delegate: Item {
            id: row
            required property var modelData
            readonly property var group: root.groups.find(function (item) { return item.role === row.modelData; }) || null
            readonly property var view: MixLogic.groupPresentation(group, root.tr)
            readonly property var output: group ? root.outputFor(group.outputId) : null
            readonly property string name: view ? (view.detail || view.title) : ""
            readonly property string outputName: output ? output.shortLabel : group && group.mixed
                ? root.tr("Several devices") : root.tr("Default output")
            objectName: "sound-mix-" + modelData
            width: root.width
            height: Metrics.controlLarge
            visible: !!group
            Accessible.role: Accessible.Grouping
            Accessible.name: view ? view.title : ""

            PentadScrubber {
                id: level
                objectName: "sound-mix-level-" + row.modelData
                anchors.fill: parent
                relativeDrag: true
                ticks: 0
                from: 0
                to: 1
                stepSize: 0.01
                wheelStepSize: 0.05
                trailingSlot: root.outputs.length > 1 ? height : 0
                iconSource: row.view ? root.icon("material/" + row.view.icon + "-symbolic.svg") : ""
                iconButton: true
                iconButtonObjectName: "sound-mix-mute-" + row.modelData
                iconButtonEnabled: root.writable
                iconButtonName: row.group && row.group.muted ? root.tr("Unmute {name}", { name: row.name })
                    : root.tr("Mute {name}", { name: row.name })
                onIconPressed: if (row.group) root.toggleMute(row.group)
                muted: !!row.group && row.group.muted
                label: row.name
                valueText: Math.round(value * 100) + "%"
                accessibleName: row.view ? row.view.title + ": " + row.name : ""
                Accessible.description: root.outputs.length > 1 ? root.tr("Plays on {device}", { device: row.outputName }) : ""
                enabled: root.writable
                onMoved: function (next) { if (row.group) root.setLevel(row.group, next); }
                Binding {
                    target: level
                    property: "value"
                    value: row.group ? row.group.volume : 0
                    when: !level.held
                    restoreMode: Binding.RestoreNone
                }
            }
            // The device this role plays on, in the capsule's own end slot; pressing it moves the role
            // to the next device, the wheel goes either way.
            PentadButton {
                id: device
                objectName: "sound-mix-output-" + row.modelData
                visible: level.trailingSlot > 0
                x: row.width - width
                width: row.height
                controlHeight: row.height
                text: ""
                iconSource: row.output ? root.icon(row.output.icon) : root.icon("material/volume-up-symbolic.svg")
                iconSize: Metrics.statusIcon
                ink: level.endOnFill ? Theme.tokens.onAccent : Theme.tokens.text
                requestedEnabled: root.writable
                accessibleName: root.tr("Output for {name}: {device}. Switch output", { name: row.name, device: row.outputName })
                background: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: Metrics.controlLarge - Metrics.space1
                        height: width
                        radius: width / 2
                        color: device.down ? Theme.tokens.layerHandle : Theme.tokens.layerTrack
                        opacity: device.enabled && (device.down || device.hovered) ? 1 : 0
                        border.width: device.visualFocus ? Metrics.focusRing : 0
                        border.color: Theme.tokens.accent
                        Behavior on opacity { NumberAnimation { duration: Motion.state } }
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                PentadToolTip { visible: device.hovered; text: row.outputName }
                onClicked: if (row.group) root.switchOutput(row.group, 1)
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse
                    onWheel: function (event) {
                        if (row.group && event.angleDelta.y !== 0) root.switchOutput(row.group, event.angleDelta.y < 0 ? 1 : -1);
                    }
                }
            }
        }
    }

    PentadText {
        visible: root.errorText !== ""
        x: Metrics.space4
        width: root.width - Metrics.space4 * 2
        text: root.errorText
        role: "caption"
        color: Theme.tokens.error
        wrapMode: Text.Wrap
    }
}
