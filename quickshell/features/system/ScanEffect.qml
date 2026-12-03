pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components

// The scanner drawn over an area while a tool reads it: a tinted frame with corner brackets and a beam
// that sweeps down through the area. `phase` is 'scanning', 'success' or 'error'; a finish stops the
// beam, washes the area in the result's colour (an error shakes once) and the owner fades it out.
// With reduced motion the beam stands still and the wash breathes instead.
Item {
    id: root
    property rect area: Qt.rect(0, 0, 0, 0)
    property string phase: 'scanning'
    readonly property bool scanning: phase === 'scanning'
    readonly property color ink: phase === 'success' ? Theme.tokens.success : phase === 'error' ? Theme.tokens.error : Theme.tokens.accent
    readonly property real corner: Metrics.radiusSmall
    readonly property real bracket: Math.min(Metrics.space4, area.width / 3, area.height / 3)

    Item {
        id: frame
        x: root.area.x
        y: root.area.y
        width: root.area.width
        height: root.area.height
        transform: Translate { id: shake }

        // The wash: faint while reading, stronger for a moment when the result arrives.
        Rectangle {
            id: wash
            anchors.fill: parent
            radius: root.corner
            color: root.ink
            opacity: root.scanning ? 0.06 : 0.16
            Behavior on color { PentadColorAnimation { speed: 'fast' } }
            Behavior on opacity { NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
            SequentialAnimation on opacity {
                running: root.scanning && Theme.tokens.reducedMotion
                loops: Animation.Infinite
                NumberAnimation { to: 0.14; duration: Motion.longDuration * 2 }
                NumberAnimation { to: 0.06; duration: Motion.longDuration * 2 }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: root.corner
            color: 'transparent'
            border.width: 1
            border.color: Qt.alpha(root.ink, 0.7)
        }
        // Corner brackets, like a viewfinder.
        Repeater {
            model: 4
            delegate: Item {
                id: cornerMark
                required property int index
                readonly property bool atRight: index === 1 || index === 3
                readonly property bool atBottom: index >= 2
                width: root.bracket
                height: root.bracket
                x: atRight ? frame.width - width : 0
                y: atBottom ? frame.height - height : 0
                Rectangle {
                    width: parent.width
                    height: 3
                    radius: 1.5
                    y: cornerMark.atBottom ? parent.height - height : 0
                    color: root.ink
                }
                Rectangle {
                    width: 3
                    height: parent.height
                    radius: 1.5
                    x: cornerMark.atRight ? parent.width - width : 0
                    color: root.ink
                }
            }
        }
        // The beam: a bright line with a fading trail above it, clipped to the area.
        Item {
            anchors.fill: parent
            clip: true
            visible: root.scanning && !Theme.tokens.reducedMotion
            Item {
                id: beam
                width: parent.width
                height: Math.min(Metrics.space6 * 2, parent.height * 0.6)
                property real travel: 0
                y: -height + (parent.height + height) * travel
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.alpha(root.ink, 0) }
                        GradientStop { position: 1; color: Qt.alpha(root.ink, 0.32) }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 2
                    y: parent.height - height
                    color: Qt.lighter(root.ink, 1.6)
                }
                NumberAnimation on travel {
                    running: root.scanning && !Theme.tokens.reducedMotion
                    from: 0
                    to: 1
                    duration: Motion.longDuration * 3
                    loops: Animation.Infinite
                    easing.type: Easing.InOutSine
                }
            }
        }
    }

    onPhaseChanged: {
        if (phase === 'error' && !Theme.tokens.reducedMotion) shakeAnimation.restart();
    }
    SequentialAnimation {
        id: shakeAnimation
        NumberAnimation { target: shake; property: 'x'; to: -4; duration: Motion.press; easing.type: Easing.OutQuad }
        NumberAnimation { target: shake; property: 'x'; to: 4; duration: Motion.press; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shake; property: 'x'; to: -2; duration: Motion.press; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shake; property: 'x'; to: 0; duration: Motion.press; easing.type: Easing.OutQuad }
    }
}
