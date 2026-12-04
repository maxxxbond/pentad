import QtQuick
import qs.components
import qs.theme

// One circle of the session group, drawn like the control centre's header actions. The first
// press arms it (the circle turns the status red and the hint asks again), a second press within
// two seconds runs it.
Item {
    id: root

    required property var context
    property url iconSource: ""
    property string label: ""
    property bool armed: false

    signal confirmed

    implicitWidth: Metrics.controlLarge - 2 * Metrics.capsulePadding
    implicitHeight: implicitWidth

    Accessible.role: Accessible.Button
    Accessible.name: root.label
    Accessible.onPressAction: root.press()

    function press(): void {
        if (root.armed) {
            disarm.stop();
            root.armed = false;
            root.confirmed();
        } else {
            root.armed = true;
            disarm.restart();
        }
    }

    Timer {
        id: disarm
        interval: 2000
        onTriggered: root.armed = false
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.armed ? Qt.alpha(Theme.tokens.error, 0.16)
            : tap.pressed ? Theme.tokens.outline
            : hover.hovered ? Theme.tokens.surfaceOverlay : "transparent"
        scale: tap.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Motion.state } }
        Behavior on scale { NumberAnimation { duration: Motion.press; easing.type: Motion.easeStandard } }

        PentadIcon {
            anchors.centerIn: parent
            source: root.iconSource
            pixelSize: Metrics.statusIcon
            color: root.armed ? Theme.tokens.error : Theme.tokens.text
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        id: tap
        onTapped: root.press()
    }

    PentadHint {
        text: root.armed ? root.context.text("Again") : root.label
        shown: root.armed || hover.hovered
        delay: root.armed ? 0 : Metrics.tooltipDelay
    }
}
