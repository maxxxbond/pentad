import QtQuick
import QtQuick.Shapes
import qs.components
import qs.theme

// The glyph at the end of the compact island that says an activity's state at a glance
// (logic/island-activities.mjs statusGlyph): a battery that fills, a ring as full as a device's battery,
// a countdown ring that empties, the progress ring with its queue, a round button with the action, a
// count, a live dot, or a toned disc with a mark. Everything is drawn in a `size` box, so it sits
// concentric in the capsule's end: a 20 px glyph in a 32 px island leaves 6 px all round.
Item {
    id: root
    objectName: 'island-glyph'
    property var glyph: null
    property real size: Metrics.space4 + Metrics.space1
    readonly property string kind: glyph ? glyph.kind || '' : ''
    readonly property real level: glyph && typeof glyph.level === 'number' ? Math.max(0, Math.min(1, glyph.level)) : 0
    readonly property color toneColor: toneOf(glyph ? glyph.tone || 'text' : 'text')
    // Rings are drawn a little finer than the progress ring, so a battery reads as a level, not work.
    readonly property real lineWidth: Math.max(2, Math.round(size / 8 * 2) / 2)

    function toneOf(tone) {
        return tone === 'error' ? Theme.tokens.error
            : tone === 'warning' ? Theme.tokens.warning
            : tone === 'success' ? Theme.tokens.success
            : tone === 'accent' ? Theme.tokens.accent
            : Theme.tokens.textStrong;
    }
    function iconUrl(path) {
        return path ? Qt.resolvedUrl('../../assets/icons/material/' + path + '-symbolic.svg') : '';
    }

    // A battery is wider than tall; a count grows with its number.
    implicitWidth: kind === 'battery' ? Math.round(size * 1.35)
        : kind === 'count' ? Math.max(size, Math.ceil(countLabel.implicitWidth) + Metrics.space3)
        : kind === '' ? 0 : size
    implicitHeight: size
    width: implicitWidth
    height: implicitHeight
    visible: kind !== ''
    Accessible.ignored: true

    // Level ring (a device's battery) and countdown ring: a faint track and an arc from the top.
    Shape {
        objectName: 'island-glyph-ring'
        anchors.fill: parent
        visible: root.kind === 'level' || root.kind === 'countdown'
        preferredRendererType: Shape.CurveRenderer
        readonly property real radius: (root.size - root.lineWidth) / 2
        ShapePath {
            strokeColor: Qt.alpha(root.toneColor, 0.22)
            strokeWidth: root.lineWidth
            fillColor: 'transparent'
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: (root.size - root.lineWidth) / 2
                radiusY: radiusX
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.toneColor
            strokeWidth: root.lineWidth
            fillColor: 'transparent'
            capStyle: root.level > 0.02 ? ShapePath.RoundCap : ShapePath.FlatCap
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: (root.size - root.lineWidth) / 2
                radiusY: radiusX
                startAngle: -90
                sweepAngle: 360 * root.shownLevel
            }
        }
        // A paused countdown shows the pause mark inside its ring.
        PentadIcon {
            anchors.centerIn: parent
            visible: !!root.glyph && root.glyph.paused === true
            width: Math.round(root.size / 2 / 2) * 2
            height: width
            pixelSize: width
            color: root.toneColor
            source: root.iconUrl('activity/pause')
        }
    }
    property real shownLevel: level
    Behavior on shownLevel {
        enabled: !Motion.reducedMotion
        PentadSpatialAnimation {}
    }

    // Battery: a rounded body that fills from the left, its nub, and a bolt while it charges.
    Item {
        objectName: 'island-glyph-battery'
        anchors.fill: parent
        visible: root.kind === 'battery'
        Rectangle {
            id: body
            width: parent.width - 3
            height: Math.round(root.size * 0.6)
            anchors.verticalCenter: parent.verticalCenter
            radius: Math.round(height / 3)
            color: Qt.alpha(root.toneColor, 0.25)
            Rectangle {
                x: 2
                y: 2
                height: parent.height - 4
                width: Math.max(height * 0.6, (parent.width - 4) * root.shownLevel)
                radius: Math.max(1, parent.radius - 2)
                color: root.toneColor
            }
            PentadIcon {
                anchors.centerIn: parent
                visible: !!root.glyph && root.glyph.charging === true
                width: parent.height + 2
                height: width
                pixelSize: width
                color: Theme.tokens.surface
                source: root.iconUrl('activity/bolt')
            }
        }
        Rectangle {
            x: body.width + 1
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: Math.round(body.height * 0.4)
            radius: width / 2
            color: Qt.alpha(root.toneColor, 0.45)
        }
    }

    // A round button with the activity's action (stop, resume, play). The island itself is the button;
    // this says what pressing it does.
    Rectangle {
        objectName: 'island-glyph-button'
        anchors.fill: parent
        visible: root.kind === 'button'
        radius: width / 2
        color: root.toneColor
        PentadIcon {
            anchors.centerIn: parent
            width: Math.round(root.size * 0.6 / 2) * 2
            height: width
            pixelSize: width
            color: root.glyph && root.glyph.tone === 'accent' ? Theme.tokens.onAccent : Theme.tokens.surface
            source: root.glyph ? root.iconUrl(root.glyph.icon) : ''
        }
    }

    // A toned disc with a mark (a finished timer).
    Rectangle {
        anchors.fill: parent
        visible: root.kind === 'mark'
        radius: width / 2
        color: Qt.alpha(root.toneColor, 0.2)
        PentadIcon {
            anchors.centerIn: parent
            width: Math.round(root.size * 0.6 / 2) * 2
            height: width
            pixelSize: width
            color: root.toneColor
            source: root.glyph ? root.iconUrl(root.glyph.icon) : ''
        }
    }

    // A count in a toned chip.
    Rectangle {
        anchors.fill: parent
        visible: root.kind === 'count'
        radius: height / 2
        color: Qt.alpha(root.toneColor, 0.2)
        PentadText {
            id: countLabel
            anchors.centerIn: parent
            text: root.glyph && root.kind === 'count' ? root.glyph.text || '' : ''
            role: 'caption'
            font.weight: Font.DemiBold
            font.features: { 'tnum': 1 }
            color: root.toneColor
            renderType: Text.NativeRendering
        }
    }

    // Something going out live: a dot in a halo that breathes.
    Item {
        anchors.fill: parent
        visible: root.kind === 'live'
        Rectangle {
            id: halo
            anchors.centerIn: parent
            width: Math.round(root.size * 0.7)
            height: width
            radius: width / 2
            color: Qt.alpha(root.toneColor, 0.25)
            SequentialAnimation on scale {
                running: root.kind === 'live' && root.visible && !Motion.reducedMotion
                loops: Animation.Infinite
                onStopped: halo.scale = 1
                PentadEffectsAnimation { to: 1.25; duration: Motion.slowSpatial * 1.4 }
                PentadEffectsAnimation { to: 1; duration: Motion.slowSpatial * 1.4 }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: Math.round(root.size * 0.4)
            height: width
            radius: width / 2
            color: root.toneColor
        }
    }

    // Work in progress: the filling ring with its glint and, in turns, one segment per queued job.
    PentadProgressRing {
        objectName: 'island-glyph-progress'
        anchors.fill: parent
        visible: root.kind === 'progress'
        running: visible && root.visible
        shine: true
        color: root.toneColor
        lineWidth: Math.max(2, Math.round(root.size / 9))
        progress: root.glyph && typeof root.glyph.progress === 'number' ? root.glyph.progress : -1
        segments: root.glyph && root.glyph.segments > 1 ? root.glyph.segments : 1
    }
}
