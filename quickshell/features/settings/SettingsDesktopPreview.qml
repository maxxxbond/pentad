pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.theme

// A miniature of the desktop in a given set of theme tokens: the wallpaper, the floating bar and
// one open panel with a toggle, a slider and a selected chip. Settings draws it to show what a
// palette will look like before it is chosen. Every size is a share of the preview's height, so
// it scales with the card it sits in.
Item {
    id: root
    property url wallpaper
    required property var tokens
    property real radius: Metrics.radiusCard
    readonly property real u: height / 100

    Item {
        id: content
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle {
            anchors.fill: parent
            color: root.tokens.surface
        }
        Image {
            anchors.fill: parent
            source: root.wallpaper
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: Math.max(1, Math.ceil(root.width * 2))
            asynchronous: true
            cache: true
        }
        Rectangle {
            id: bar
            x: root.u * 4
            y: root.u * 4
            width: parent.width - 2 * x
            height: root.u * 12
            radius: height / 2
            color: root.tokens.surface
            Row {
                x: bar.height * 0.35
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.u * 2
                Repeater {
                    model: 4
                    delegate: Rectangle {
                        required property int index
                        width: index === 0 ? bar.height * 0.8 : bar.height * 0.4
                        height: bar.height * 0.4
                        radius: height / 2
                        color: index === 0 ? root.tokens.accent : root.tokens.layerHandle
                    }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: bar.width * 0.16
                height: bar.height * 0.3
                radius: height / 2
                color: root.tokens.textMuted
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: bar.height * 0.35
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.u * 2
                Repeater {
                    model: 3
                    delegate: Rectangle {
                        width: bar.height * 0.4
                        height: width
                        radius: width / 2
                        color: root.tokens.textMuted
                    }
                }
            }
        }
        Rectangle {
            id: panel
            anchors.right: parent.right
            anchors.rightMargin: root.u * 4
            y: bar.y + bar.height + root.u * 3
            width: parent.width * 0.44
            height: parent.height - y - root.u * 4
            radius: root.u * 7
            color: root.tokens.surfaceRaised
            Column {
                x: root.u * 6
                y: root.u * 6
                width: panel.width - 2 * x
                spacing: root.u * 4
                Row {
                    spacing: root.u * 3
                    Rectangle {
                        width: root.u * 11
                        height: root.u * 6
                        radius: height / 2
                        color: root.tokens.accent
                        Rectangle {
                            x: parent.width - width - root.u
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.height - 2 * root.u
                            height: width
                            radius: width / 2
                            color: root.tokens.onAccent
                        }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: panel.width * 0.4
                        height: root.u * 2.6
                        radius: height / 2
                        color: root.tokens.text
                    }
                }
                Rectangle {
                    width: parent.width * 0.75
                    height: root.u * 2
                    radius: height / 2
                    color: root.tokens.textMuted
                }
                Item {
                    width: parent.width
                    height: root.u * 3
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: root.u * 2.6
                        radius: height / 2
                        color: root.tokens.layerTrack
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * 0.62
                        height: root.u * 2.6
                        radius: height / 2
                        color: root.tokens.accent
                    }
                }
                Row {
                    spacing: root.u * 2.5
                    Repeater {
                        model: 3
                        delegate: Rectangle {
                            required property int index
                            width: (panel.width - 2 * root.u * 6 - 2 * root.u * 2.5) / 3
                            height: root.u * 9
                            radius: height / 2
                            color: index === 1 ? root.tokens.accent : root.tokens.layerWell
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id: mask
        anchors.fill: parent
        radius: root.radius
        visible: false
        layer.enabled: true
        layer.smooth: true
        color: root.tokens.text
    }
    MultiEffect {
        anchors.fill: parent
        source: content
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
    }
}
