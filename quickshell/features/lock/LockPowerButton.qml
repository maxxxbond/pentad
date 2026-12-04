import QtQuick
import qs.components
import qs.theme

// A glass circle with a caption; the first press arms it, a second press within two seconds runs it.
Item {
    id: root

    required property var context
    property url iconSource: ""
    property string label: ""
    property bool armed: false

    signal confirmed

    // As wide as the circle; the caption may run past it, the row keeps the gap for that.
    implicitWidth: Metrics.lockPowerButton
    implicitHeight: Metrics.lockPowerButton + Metrics.statusGap + caption.implicitHeight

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

    ContinuousSurface {
        id: disc
        width: Metrics.lockPowerButton
        height: Metrics.lockPowerButton
        anchors.horizontalCenter: parent.horizontalCenter
        capsule: true
        fill: root.armed ? Theme.tokens.layerTrack : hover.hovered ? Theme.tokens.layerSelected : Theme.tokens.layerWash
        edge: root.armed ? Theme.tokens.text : Theme.tokens.layerHandle
        edgeWidth: Metrics.focusRing
        scale: root.armed ? 1.08 : 1
        Behavior on fill { ColorAnimation { duration: Motion.short } }
        Behavior on edge { ColorAnimation { duration: Motion.short } }
        Behavior on scale { PentadSpatialAnimation { speed: "fast" } }

        PentadIcon {
            anchors.centerIn: parent
            source: root.iconSource
            pixelSize: Metrics.lockPowerIcon
            color: Theme.tokens.text
        }

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            onTapped: root.press()
        }
    }

    PentadText {
        id: caption
        anchors.top: disc.bottom
        anchors.topMargin: Metrics.statusGap
        anchors.horizontalCenter: parent.horizontalCenter
        role: "caption"
        wrapMode: Text.NoWrap
        textFormat: Text.PlainText
        color: root.armed ? Theme.tokens.text : Theme.tokens.textMuted
        text: root.armed ? root.context.text("Again") : root.label
        Behavior on color { ColorAnimation { duration: Motion.short } }
    }
}
