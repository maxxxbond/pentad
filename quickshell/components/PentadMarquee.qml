import QtQuick
import qs.theme

Item {
    id: root

    property string text: ""
    property bool marqueeEnabled: true
    property real xAlign: 0.5
    property real offset: 0
    property real fontSize: Metrics.panelFont
    property int fontWeight: Font.Normal
    property color color: Theme.tokens.text
    // How long the text rests at its start before each pass; a resting long text ends in an ellipsis.
    property int restDuration: 1200
    property real speed: 0.028
    property bool moving: false

    implicitHeight: 22
    clip: true

    readonly property real overflow: Math.max(0, textMetrics.width - width)

    onTextChanged: {
        offset = 0
        moving = false
        if (marquee.running) marquee.restart()
    }

    TextMetrics {
        id: textMetrics
        font: label.font
        text: root.text
    }

    Text {
        textFormat: Text.PlainText
        id: label
        anchors.verticalCenter: parent.verticalCenter
        renderType: Text.NativeRendering
        x: root.overflow > 0 ? root.offset : Math.max(0, (root.width - textMetrics.width) * root.xAlign)
        width: root.overflow > 0 && !root.moving ? root.width : textMetrics.width
        text: root.text
        color: root.color
        font.family: Theme.tokens.fontFamily
        font.pixelSize: root.fontSize
        font.weight: root.fontWeight
        horizontalAlignment: Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: root.overflow > 0 && !root.moving ? Text.ElideRight : Text.ElideNone
    }

    SequentialAnimation {
        id: marquee
        running: root.visible && root.marqueeEnabled && !Motion.reducedMotion && root.overflow > 0
        loops: Animation.Infinite

        PauseAnimation { duration: root.restDuration }
        ScriptAction { script: root.moving = true }
        NumberAnimation {
            target: root
            property: "offset"
            to: -root.overflow
            duration: Math.max(1, root.overflow / root.speed)
            easing.type: Easing.Linear
        }
        PauseAnimation { duration: 1200 }
        NumberAnimation {
            target: root
            property: "offset"
            to: 0
            duration: Math.max(1, root.overflow / root.speed)
            easing.type: Easing.Linear
        }
        ScriptAction { script: root.moving = false }

        onRunningChanged: if (!running) { root.offset = 0; root.moving = false; }
    }
}
