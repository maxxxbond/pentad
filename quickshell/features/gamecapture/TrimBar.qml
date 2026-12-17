import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules

// The clip editor's range: a capsule track for the whole clip, the kept stretch between two
// handles, and the play position as a thin line. Dragging a handle moves that end, a press on the
// track moves the play position there. Arrow keys move the focused handle by a tenth of a second,
// Shift by a second. With a gamepad (the game hub) a handle is a focus stop: `marked` names the one
// the focus is on, A picks it up (`held`), the d-pad moves it, faster while held down, and A or B
// puts it down. The caller owns the values: bind them and write them back from the signals.
// `marks` (logic/timeline.mjs marksInClip) sit on the track as discs coloured by what they are, each
// with its kind's glyph (a death, an ace, a voice note...); the one at `current` is drawn larger, a
// press on one plays from just before it.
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
    // 'start', 'end' or '': the handle the game hub's focus is on, and the one picked up.
    property string marked: ""
    property string held: ""
    readonly property Item startHandle: handles.count > 0 ? handles.itemAt(0) : null
    readonly property Item endHandle: handles.count > 1 ? handles.itemAt(1) : null
    // [{ at, tone, icon, text }] and the index of the one to draw larger (-1 for none).
    property var marks: []
    // The game's state under the track (logic/timeline.mjs stateBand): [{ from, to, state, round }].
    // Rounds alternate in two shades; a death marks the rest of its round.
    property var band: []
    property int current: -1
    property int hovered: -1
    signal rangeMoved(real start, real end)
    signal markPressed(int index)
    signal seekRequested(real seconds)

    // Presses in a row, for a held d-pad (Rules.nudgeSeconds).
    property int streak: 0
    property double lastNudge: 0
    onMarkedChanged: if (held && held !== marked)
        held = ""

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
    // The game-state band, just under the track.
    Item {
        id: bandRow
        visible: root.band.length > 0
        x: track.x
        width: track.width
        anchors.top: track.bottom
        anchors.topMargin: Metrics.space1
        height: Metrics.space1
        Repeater {
            model: root.band
            delegate: Rectangle {
                id: stretch
                required property var modelData
                readonly property bool dead: modelData.state === 'dead'
                x: root.xOf(modelData.from) - track.x
                width: Math.max(1, root.xOf(modelData.to) - root.xOf(modelData.from) - (dead ? 0 : 1))
                height: parent.height
                radius: height / 2
                z: dead ? 1 : 0
                color: dead ? Theme.tokens.error : Theme.tokens.textStrong
                opacity: dead ? 0.55 : modelData.round % 2 ? 0.28 : 0.14
            }
        }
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
    // The marks: a glyph disc each, ringed in the surface's colour so it stands off the track and the kept
    // stretch alike, and dots close together stay apart.
    Repeater {
        model: root.marks
        delegate: Rectangle {
            id: dot
            required property var modelData
            required property int index
            readonly property bool big: index === root.current || index === root.hovered
            readonly property string tone: modelData.tone || 'muted'
            z: big ? 2 : 1
            width: big ? Metrics.controlSmall + Metrics.space1 : Metrics.controlSmall
            height: width
            radius: width / 2
            x: Math.round(root.xOf(modelData.at) - width / 2)
            anchors.verticalCenter: parent.verticalCenter
            color: tone === 'accent' ? Theme.tokens.accent : tone === 'strong' ? Theme.tokens.textStrong : tone === 'warning' ? Theme.tokens.warning : tone === 'error' ? Theme.tokens.error : Theme.tokens.textMuted
            border.width: 3
            border.color: Theme.tokens.surface
            PentadIcon {
                anchors.centerIn: parent
                visible: !!dot.modelData.icon
                source: dot.modelData.icon ? Qt.resolvedUrl('../../assets/icons/material/' + dot.modelData.icon + '-symbolic.svg') : ''
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.surface
            }
            Behavior on width {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Metrics.space1
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: root.hovered = containsMouse ? dot.index : (root.hovered === dot.index ? -1 : root.hovered)
                onClicked: root.markPressed(dot.index)
            }
        }
    }
    // The play position.
    Rectangle {
        z: 3
        visible: root.total > 0
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.xOf(root.position) - width / 2)
        width: 2
        height: Metrics.controlLarge - Metrics.space2
        radius: width / 2
        color: Theme.tokens.textStrong
    }

    Repeater {
        id: handles
        model: ["start", "end"]
        delegate: Rectangle {
            id: handle
            z: 4
            required property string modelData
            readonly property bool atStart: modelData === "start"
            readonly property bool isHeld: root.held === modelData
            readonly property bool isMarked: root.marked === modelData
            // What A does here, for the hub's button hints.
            readonly property string hint: isHeld ? "done" : "move"
            signal clicked
            onClicked: {
                root.held = isHeld ? "" : modelData;
                root.streak = 0;
                if (root.held)
                    root.seekRequested(atStart ? root.start : root.end);
            }
            // The hub's arrows: while held, left and right move this end and show its frame.
            function nudge(name) {
                if (!isHeld)
                    return false;
                if (name !== "left" && name !== "right") {
                    root.held = "";
                    return false;
                }
                const now = Date.now();
                root.streak = now - root.lastNudge < 250 ? root.streak + 1 : 0;
                root.lastNudge = now;
                const step = Rules.nudgeSeconds(root.streak, true) * (name === "left" ? -1 : 1);
                root.move(modelData, (atStart ? root.start : root.end) + step);
                root.seekRequested(atStart ? root.start : root.end);
                return true;
            }
            function release() {
                if (!isHeld)
                    return false;
                root.held = "";
                return true;
            }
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
            // The hub's focus: a soft capsule around the handle, accent while it is held, and the
            // time of this end above it.
            Rectangle {
                z: -1
                anchors.centerIn: parent
                width: parent.width + 2 * Metrics.space3
                height: parent.height + Metrics.space3
                radius: width / 2
                color: handle.isHeld ? Qt.alpha(Theme.tokens.accent, 3 * Metrics.stateSelected) : Theme.tokens.layerHover
                opacity: handle.isMarked ? 1 : 0
                Behavior on opacity {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                }
            }
            Rectangle {
                visible: handle.isMarked
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.top
                anchors.bottomMargin: Metrics.space2
                width: clock.implicitWidth + 2 * Metrics.space3
                height: Metrics.controlSmall
                radius: height / 2
                color: handle.isHeld ? Theme.tokens.accent : Theme.tokens.glass
                PentadText {
                    id: clock
                    anchors.centerIn: parent
                    role: "caption"
                    solid: true
                    color: handle.isHeld ? Theme.tokens.onAccent : Theme.tokens.onGlass
                    text: Rules.formatClock(handle.atStart ? root.start : root.end, true)
                }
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
