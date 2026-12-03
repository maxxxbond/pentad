import QtQuick
import QtQuick.Shapes
import qs.theme

// An indeterminate progress ring: a faint track with a short arc turning on it, for work whose length
// is unknown (a tool reading text, a search being prepared). It takes no input. With reduced motion the
// arc stands still and breathes instead of turning.
Item {
    id: root
    property bool running: visible
    property color color: Theme.tokens.accent
    property real lineWidth: 2
    implicitWidth: Metrics.panelIcon
    implicitHeight: Metrics.panelIcon
    Accessible.role: Accessible.ProgressBar
    Accessible.name: "In progress"

    Shape {
        id: ring
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        readonly property real radius: (Math.min(width, height) - root.lineWidth) / 2
        ShapePath {
            strokeColor: Qt.alpha(root.color, 0.25)
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            PathAngleArc {
                centerX: ring.width / 2
                centerY: ring.height / 2
                radiusX: ring.radius
                radiusY: ring.radius
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.color
            strokeWidth: root.lineWidth
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            PathAngleArc {
                centerX: ring.width / 2
                centerY: ring.height / 2
                radiusX: ring.radius
                radiusY: ring.radius
                startAngle: -90
                sweepAngle: 80
            }
        }
        RotationAnimator on rotation {
            running: root.running && !Theme.tokens.reducedMotion
            from: 0
            to: 360
            duration: Motion.longDuration * 3
            loops: Animation.Infinite
        }
    }
    SequentialAnimation on opacity {
        running: root.running && Theme.tokens.reducedMotion
        loops: Animation.Infinite
        NumberAnimation {
            from: 1
            to: 0.45
            duration: Motion.longDuration * 2
        }
        NumberAnimation {
            from: 0.45
            to: 1
            duration: Motion.longDuration * 2
        }
        onStopped: root.opacity = 1
    }
}
