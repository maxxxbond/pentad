import QtQuick
import QtQuick.Shapes
import qs.components
import qs.theme

// The toned disc that names an island activity. The icon says what it is; the rim says how far it is,
// so the island never says one thing twice: a battery's level, a countdown emptying as its time runs out
// (`presentation.rim`), or work in progress as the turning ring with its glint and, for a queue, turns
// showing one segment per job. A recording is a breathing dot. Everything scales with `size`: a plain
// disc holds an icon three fifths of it (16 in 24 px), a disc with a rim one half (12 in 24 px), so the
// icon keeps clear of the ring.
Item {
    id: root
    property var presentation: null
    property bool actionShown: false
    property real size: Metrics.space5
    property string accessibleName: ''
    property string progressAccessibleName: "In progress"
    readonly property bool busy: !!presentation && presentation.busy === true && !actionShown
    readonly property bool pulsing: !!presentation && presentation.pulse === true && !actionShown
    readonly property string iconPath: !presentation ? '' : (actionShown ? presentation.hoverIcon : presentation.icon) || ''
    readonly property var rim: presentation && presentation.rim ? presentation.rim : null
    readonly property real rimLevel: rim && typeof rim.level === 'number' ? Math.max(0, Math.min(1, rim.level)) : 0
    readonly property bool ringed: busy || !!rim
    readonly property real lineWidth: Math.max(2, Math.round(size / 12))
    readonly property string tone: presentation ? presentation.tone || 'text' : 'text'
    readonly property color toneColor: tone === 'error' ? Theme.tokens.error
        : tone === 'warning' ? Theme.tokens.warning
        : tone === 'success' ? Theme.tokens.success
        : tone === 'accent' ? Theme.tokens.accent
        : Theme.tokens.textStrong
    // Icons come in steps of 4 px.
    readonly property real iconSize: Math.round(size * (ringed ? 0.5 : 0.6) / 4) * 4
    width: size
    height: size

    // A result lands with a small pop of its mark.
    function pop() {
        if (!Motion.reducedMotion) iconPop.restart();
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Qt.alpha(root.toneColor, root.tone === 'text' ? 0.12 : 0.2)
    }
    PentadProgressRing {
        objectName: 'island-activity-progress'
        accessibleName: root.progressAccessibleName
        anchors.fill: parent
        visible: root.busy
        running: visible && root.visible
        shine: true
        lineWidth: root.lineWidth
        color: root.tone === 'text' ? Theme.tokens.accent : root.toneColor
        progress: root.presentation && typeof root.presentation.progress === 'number' ? root.presentation.progress : -1
        segments: root.presentation && root.presentation.segments > 1 ? root.presentation.segments : 1
    }
    // The rim of a level or a countdown: an arc from the top, as long as the share.
    Shape {
        objectName: 'island-activity-rim'
        anchors.fill: parent
        visible: !!root.rim && !root.busy && root.shownLevel > 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.toneColor
            strokeWidth: root.lineWidth
            fillColor: 'transparent'
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: (root.size - root.lineWidth) / 2
                radiusY: radiusX
                startAngle: -90
                sweepAngle: 360 * root.shownLevel
            }
        }
    }
    property real shownLevel: rimLevel
    Behavior on shownLevel {
        enabled: !Motion.reducedMotion
        PentadSpatialAnimation {}
    }
    Rectangle {
        id: pulse
        objectName: 'island-activity-pulse'
        anchors.centerIn: parent
        visible: root.pulsing
        width: Math.max(Metrics.space2, Math.round(root.size / 3 / 4) * 4)
        height: width
        radius: width / 2
        color: root.toneColor
        SequentialAnimation on scale {
            running: root.pulsing && root.visible && !Motion.reducedMotion
            loops: Animation.Infinite
            onStopped: pulse.scale = 1
            PentadEffectsAnimation { to: 1.3; duration: Motion.slowSpatial * 1.4 }
            PentadEffectsAnimation { to: 1; duration: Motion.slowSpatial * 1.4 }
        }
    }
    PentadIcon {
        objectName: 'island-activity-icon'
        anchors.centerIn: parent
        visible: !root.pulsing
        width: root.iconSize
        height: root.iconSize
        pixelSize: root.iconSize
        color: root.toneColor
        accessibleName: root.accessibleName
        source: root.iconPath ? Qt.resolvedUrl('../../assets/icons/material/' + root.iconPath + '-symbolic.svg') : ''
        PentadSpatialAnimation on scale {
            id: iconPop
            running: false
            speed: 'fast'
            from: 0.4
            to: 1
        }
    }
}
