pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import qs.features.system
import "../../logic/sound-mix.mjs" as MixLogic

// The sound mix on the game hub's Now tab: one slim level for each kind of sound that plays (the game, voice
// chat, music), side by side. A drag or the wheel sets it, a press on the icon mutes it. With a pad a level
// is a focus stop: A takes it, left and right change it, A or B lets go.
Row {
    id: root
    required property var services
    property bool presented: false
    property real zoom: 1
    property var tokens: Theme.tokens
    // The hub's focused item, to mark the level it is on.
    property var focusedItem: null
    property int levelWidth: 150
    readonly property var items: {
        const list = [];
        for (let index = 0; index < repeater.count; index++) {
            const item = repeater.itemAt(index);
            if (item) list.push(item);
        }
        return list;
    }
    spacing: Metrics.space5
    visible: mix.groups.length > 0

    SoundMixModel {
        id: mix
        services: root.services
        consumerId: 'game-hub-sound-mix'
        presented: root.presented
    }
    Repeater {
        id: repeater
        model: mix.roles
        delegate: Item {
            id: level
            required property var modelData
            readonly property var group: mix.groups.find(item => item.role === modelData) || null
            readonly property var view: MixLogic.groupPresentation(group, mix.tr)
            readonly property bool muted: !!group && group.muted
            readonly property bool marked: root.focusedItem === level
            readonly property string name: view ? (modelData === 'game' ? view.title : view.detail || view.title) : ''
            property bool held: false
            readonly property string hint: held ? 'done' : 'adjust'
            // Under a drag the level follows the pointer; else it is what the system says.
            property real dragged: 0
            readonly property real value: pointer.pressed ? dragged : group ? group.volume : 0
            signal clicked
            onClicked: held = !held
            onMarkedChanged: if (!marked) held = false
            function set(next) {
                const wanted = Math.max(0, Math.min(1, next));
                dragged = wanted;
                if (group) mix.setLevel(group, wanted);
            }
            function nudge(name) {
                if (!held) return false;
                if (name !== 'left' && name !== 'right') {
                    held = false;
                    return false;
                }
                set(value + (name === 'left' ? -0.05 : 0.05));
                return true;
            }
            function release() {
                if (!held) return false;
                held = false;
                return true;
            }
            objectName: 'game-hub-level-' + modelData
            width: root.levelWidth
            height: Metrics.controlLarge
            visible: !!group
            enabled: mix.writable
            Accessible.role: Accessible.Slider
            Accessible.name: view ? view.title + (view.detail ? ': ' + view.detail : '') : ''
            Accessible.description: percent.text
            Accessible.onIncreaseAction: level.set(level.value + 0.05)
            Accessible.onDecreaseAction: level.set(level.value - 0.05)

            HubFocusRing { shown: level.marked; cornerRadius: Metrics.radiusMedium; anchors.margins: -Metrics.space2 }
            PentadIcon {
                id: glyph
                y: Math.round((Metrics.space5 - height) / 2)
                source: level.view ? mix.icon('material/' + (level.muted ? 'volume-off' : level.view.icon) + '-symbolic.svg') : ''
                pixelSize: Metrics.statusIcon
                rasterScale: root.zoom
                color: level.muted ? root.tokens.textMuted : root.tokens.text
                Accessible.role: Accessible.Button
                Accessible.name: level.muted ? mix.tr('Unmute {name}', { name: level.name }) : mix.tr('Mute {name}', { name: level.name })
                Accessible.onPressAction: if (level.group) mix.toggleMute(level.group)
            }
            HubCentredText {
                anchors.left: glyph.right
                anchors.leftMargin: Metrics.space2
                anchors.right: percent.left
                anchors.rightMargin: Metrics.space2
                height: Metrics.space5
                clip: true
                font.pixelSize: Metrics.textSection
                color: level.muted ? root.tokens.textMuted : root.tokens.text
                text: level.name
            }
            HubCentredText {
                id: percent
                anchors.right: parent.right
                height: Metrics.space5
                font.pixelSize: Metrics.textSection
                font.features: { 'tnum': 1 }
                color: root.tokens.textMuted
                text: Math.round(level.value * 100) + '%'
            }
            Rectangle {
                id: track
                y: Metrics.space6
                width: parent.width
                height: Metrics.space2 + 2
                radius: height / 2
                color: Qt.alpha(root.tokens.text, 0.18)
                Rectangle {
                    // A thin slice keeps the round end of the track: never narrower than it is high.
                    width: level.value > 0 ? Math.max(height, Math.round(parent.width * level.value)) : 0
                    height: parent.height
                    radius: height / 2
                    color: level.muted ? root.tokens.textMuted : root.tokens.accent
                }
            }
            MouseArea {
                id: pointer
                anchors.fill: track
                anchors.topMargin: -Metrics.space2
                anchors.bottomMargin: -Metrics.space2
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                onPressed: mouse => level.set(mouse.x / width)
                onPositionChanged: mouse => { if (pressed) level.set(mouse.x / width); }
            }
            MouseArea {
                anchors.left: parent.left
                width: glyph.width + 2 * Metrics.space2
                anchors.leftMargin: -Metrics.space2
                height: Metrics.space5
                cursorShape: Qt.PointingHandCursor
                onClicked: if (level.group) mix.toggleMute(level.group)
            }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse
                onWheel: event => level.set(level.value + (event.angleDelta.y > 0 ? 0.05 : -0.05))
            }
        }
    }
}
