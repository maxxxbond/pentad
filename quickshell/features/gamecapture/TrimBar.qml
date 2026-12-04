import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules

// The clip editor's range: a capsule track for the whole clip, the kept stretch between two
// handles, and the play position as a thin line. Dragging a handle moves that end, a press on the
// track moves the play position there. Arrow keys move the focused handle by a tenth of a second,
// Shift by a second. The caller owns the values: bind them and write them back from the signals.
Item {
    id: root
    property real total: 0
    property real start: 0
    property real end: 0
    property real position: 0
    // The shortest stretch the handles leave between them, in seconds.
    property real minimum: 1
    property string startName: "Start of the clip"
    property string endName: "End of the clip"
    signal rangeMoved(real start, real end)
    signal seekRequested(real seconds)

    readonly property real handleWidth: 12
    readonly property real usable: Math.max(1, width - 2 * handleWidth)
    function xOf(seconds) {
        return handleWidth + (total > 0 ? seconds / total : 0) * usable;
    }
    function secondsAt(x) {
        return total > 0 ? Math.max(0, Math.min(total, (x - handleWidth) / usable * total)) : 0;
    }
    function move(which, seconds) {
        const range = which === "start" ? Rules.clampRange(Math.min(seconds, end - minimum), end, total, minimum) : Rules.clampRange(start, Math.max(seconds, start + minimum), total, minimum);
        rangeMoved(range.start, range.end);
    }

    implicitHeight: Metrics.controlLarge

    // The whole clip.
    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        x: root.handleWidth
        width: root.usable
        height: Metrics.controlSmall
        radius: height / 2
        color: Theme.tokens.layerTrack
    }
    // The kept stretch: an accent tint between the handles, so it reads as chosen at a glance.
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: root.xOf(root.start)
        width: Math.max(0, root.xOf(root.end) - x)
        height: track.height
        color: Theme.tokens.accent
        opacity: 3 * Metrics.stateSelected
    }
    MouseArea {
        anchors.fill: track
        cursorShape: Qt.PointingHandCursor
        onPressed: function (mouse) {
            root.seekRequested(root.secondsAt(mouse.x + track.x));
        }
        onPositionChanged: function (mouse) {
            if (pressed)
                root.seekRequested(root.secondsAt(mouse.x + track.x));
        }
    }
    // The play position.
    Rectangle {
        visible: root.total > 0
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.xOf(root.position) - width / 2)
        width: 2
        height: Metrics.controlLarge - Metrics.space2
        radius: width / 2
        color: Theme.tokens.textStrong
    }

    Repeater {
        model: ["start", "end"]
        delegate: Rectangle {
            id: handle
            required property string modelData
            readonly property bool atStart: modelData === "start"
            x: Math.round(atStart ? root.xOf(root.start) - width : root.xOf(root.end))
            anchors.verticalCenter: parent.verticalCenter
            width: root.handleWidth
            height: Metrics.controlLarge
            radius: width / 2
            color: Theme.tokens.accent
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: atStart ? root.startName : root.endName
            Accessible.description: Rules.formatClock(atStart ? root.start : root.end, true)
            Keys.onLeftPressed: function (event) {
                root.move(handle.modelData, (handle.atStart ? root.start : root.end) - (event.modifiers & Qt.ShiftModifier ? 1 : 0.1));
            }
            Keys.onRightPressed: function (event) {
                root.move(handle.modelData, (handle.atStart ? root.start : root.end) + (event.modifiers & Qt.ShiftModifier ? 1 : 0.1));
            }
            // A grip of two short lines, in the accent's ink.
            Column {
                anchors.centerIn: parent
                spacing: Metrics.space1 / 2
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        width: 2
                        height: 8
                        radius: width / 2
                        color: Theme.tokens.onAccent
                    }
                }
            }
            // The keyboard focus ring, outside the handle.
            Rectangle {
                visible: handle.activeFocus
                anchors.fill: parent
                anchors.margins: -Metrics.focusRing - 1
                radius: width / 2
                color: "transparent"
                border.width: Metrics.focusRing
                border.color: Theme.tokens.accent
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Metrics.space1
                cursorShape: Qt.SizeHorCursor
                onPositionChanged: function (mouse) {
                    if (!pressed)
                        return;
                    const point = mapToItem(root, mouse.x, mouse.y);
                    root.move(handle.modelData, root.secondsAt(point.x));
                    root.seekRequested(handle.atStart ? root.start : root.end);
                }
            }
        }
    }
}
