pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.theme

// A progress ring: a faint track with a short arc turning on it, for work whose length is unknown (a
// tool reading text, a search being prepared). It takes no input. With reduced motion the arc stands
// still and breathes instead of turning. With `progress` (0..1) the arc stands still and fills instead.
// `shine` sends a short glint round the ring while it fills, so slow work still looks alive between
// two steps of progress; with reduced motion the glint is left out.
Item {
    id: root
    property bool running: visible
    property color color: Theme.tokens.accent
    property real lineWidth: 2
    // How far the work is, 0..1, or a negative value while nobody can tell.
    property real progress: -1
    readonly property bool measured: progress >= 0
    property bool shine: false
    readonly property bool shining: shine && running && measured && !Theme.tokens.reducedMotion
    // The glint has to show on the faint track and on the filled arc alike: on dark surfaces it is the
    // light ink, on light ones a tone halfway between the accent and the surface.
    readonly property color glintColor: Theme.config.appearance === "light"
        ? Qt.tint(color, Qt.alpha(Theme.tokens.surface, 0.45)) : Theme.tokens.textStrong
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
    // The glint: a bright head with a tail that fades behind it, drawn as short segments of falling
    // strength, turning once round the ring in about a second and a half.
    Shape {
        id: glint
        objectName: "progress-ring-glint"
        anchors.fill: parent
        visible: root.shining
        preferredRendererType: Shape.CurveRenderer
        readonly property real radius: ring.radius
        GlintSegment { step: 0 }
        GlintSegment { step: 1 }
        GlintSegment { step: 2 }
        GlintSegment { step: 3 }
        GlintSegment { step: 4 }
        GlintSegment { step: 5 }
        GlintSegment { step: 6 }
        GlintSegment { step: 7 }
        GlintSegment { step: 8 }
        GlintSegment { step: 9 }
        GlintSegment { step: 10 }
        GlintSegment { step: 11 }
        rotation: 0
        RotationAnimator on rotation {
            running: root.shining
            onStopped: glint.rotation = 0
            from: 0
            to: 360
            duration: Motion.longDuration * 5
            loops: Animation.Infinite
        }
    }

    component GlintSegment: ShapePath {
        id: segment
        property int step: 0
        readonly property real span: 5
        strokeColor: Qt.alpha(root.glintColor, 0.95 * Math.pow(1 - segment.step / 12, 2))
        strokeWidth: root.lineWidth
        capStyle: ShapePath.FlatCap
        fillColor: "transparent"
        PathAngleArc {
            centerX: glint.width / 2
            centerY: glint.height / 2
            radiusX: glint.radius
            radiusY: glint.radius
            startAngle: -90 - (segment.step + 1) * segment.span
            sweepAngle: segment.span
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
