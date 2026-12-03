import QtQuick
import QtQuick.Shapes
import qs.theme

// A progress ring: a faint track with a short arc turning on it, for work whose length is unknown (a
// tool reading text, a search being prepared). It takes no input. With reduced motion the arc stands
// still and breathes instead of turning. With `progress` (0..1) the arc stands still and fills instead.
Item {
    id: root
    property bool running: visible
    property color color: Theme.tokens.accent
    property real lineWidth: 2
    // How far the work is, 0..1, or a negative value while nobody can tell.
    property real progress: -1
    readonly property bool measured: progress >= 0
    implicitWidth: Metrics.panelIcon
    implicitHeight: Metrics.panelIcon
    Accessible.role: Accessible.ProgressBar
    Accessible.name: "In progress"
    Accessible.description: measured ? Math.round(progress * 100) + "%" : ""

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
                sweepAngle: root.measured ? Math.max(4, 360 * Math.min(1, root.progress)) : 80
                Behavior on sweepAngle { enabled: root.measured; NumberAnimation { duration: Motion.state } }
            }
        }
        rotation: 0
        RotationAnimator on rotation {
            running: root.running && !root.measured && !Theme.tokens.reducedMotion
            onStopped: ring.rotation = 0
            from: 0
            to: 360
            duration: Motion.longDuration * 3
            loops: Animation.Infinite
        }
    }
    SequentialAnimation on opacity {
        running: root.running && !root.measured && Theme.tokens.reducedMotion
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
