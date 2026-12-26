pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-mix.mjs" as MixLogic

// The island's sound mix: one level for each kind of sound that plays (the game, voice chat, music),
// with the role's icon as its mute button and, at the end of the capsule, the output device it plays
// on; pressing the device sends the whole role to the next one. Rows come from logic/sound-mix.mjs.
// Applications outside these roles keep their own levels in the sound popup's app list. The levels and the
// calls that change them are SoundMixModel.qml's.
Column {
    id: root
    required property var services
    property string consumerId: "sound-mix"
    property bool presented: false
    readonly property alias audio: mix.audio
    readonly property alias audioState: mix.audioState
    readonly property alias streams: mix.streams
    readonly property alias outputs: mix.outputs
    readonly property alias groups: mix.groups
    readonly property alias roles: mix.roles
    readonly property alias writable: mix.writable
    readonly property alias hasGame: mix.hasGame
    readonly property alias errorText: mix.errorText
    function tr(source, args) { return mix.tr(source, args); }
    function icon(path) { return mix.icon(path); }

    spacing: Metrics.space1
    visible: groups.length > 0
    Accessible.role: Accessible.Grouping
    Accessible.name: tr("Sound mix")

    SoundMixModel {
        id: mix
        services: root.services
        consumerId: root.consumerId
        presented: root.presented
    }

    Repeater {
        model: root.roles
        delegate: Item {
            id: row
            required property var modelData
            readonly property var group: root.groups.find(function (item) { return item.role === row.modelData; }) || null
            readonly property var view: MixLogic.groupPresentation(group, root.tr)
            readonly property var output: group ? mix.outputFor(group.outputId) : null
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
                onIconPressed: if (row.group) mix.toggleMute(row.group)
                muted: !!row.group && row.group.muted
                label: row.name
                valueText: Math.round(value * 100) + "%"
                accessibleName: row.view ? row.view.title + ": " + row.name : ""
                Accessible.description: root.outputs.length > 1 ? root.tr("Plays on {device}", { device: row.outputName }) : ""
                enabled: root.writable
                onMoved: function (next) { if (row.group) mix.setLevel(row.group, next); }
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
                onClicked: if (row.group) mix.switchOutput(row.group, 1)
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse
                    onWheel: function (event) {
                        if (row.group && event.angleDelta.y !== 0) mix.switchOutput(row.group, event.angleDelta.y < 0 ? 1 : -1);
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
