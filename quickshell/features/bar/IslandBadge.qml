import QtQuick
import qs.components
import qs.theme

// The toned disc that names an island activity, shared by the compact island and its card. Everything
// inside scales with `size`: the icon is about three fifths of the disc, so a 24 px disc holds a 16 px
// icon and the card's 40 px disc a 24 px one. Work in progress is only a ring that fills, with a glint running round it and, for a queue, turns
// showing one segment per job, and a
// recording a breathing dot.
Item {
    id: root
    property var presentation: null
    property bool actionShown: false
    property real size: Metrics.space5
    property string accessibleName: ''
    readonly property bool busy: !!presentation && presentation.busy === true && !actionShown
    readonly property bool pulsing: !!presentation && presentation.pulse === true && !actionShown
    readonly property string iconPath: !presentation ? '' : (actionShown ? presentation.hoverIcon : presentation.icon) || ''
    readonly property string tone: presentation ? presentation.tone || 'text' : 'text'
    readonly property color toneColor: tone === 'error' ? Theme.tokens.error
        : tone === 'warning' ? Theme.tokens.warning
        : tone === 'success' ? Theme.tokens.success
        : tone === 'accent' ? Theme.tokens.accent
        : Theme.tokens.textStrong
    // Icons come in steps of 4 px: 16 in the compact disc, 24 in the card.
    readonly property real iconSize: Math.max(Metrics.panelIcon, Math.round(size * 0.6 / 4) * 4)
    width: size
    height: size

    // A result lands with a small pop of its mark.
    function pop() {
        if (!Motion.reducedMotion) iconPop.restart();
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        visible: !root.busy
        color: Qt.alpha(root.toneColor, root.tone === 'text' ? 0.12 : 0.2)
    }
    PentadProgressRing {
        objectName: 'island-activity-progress'
        anchors.fill: parent
        visible: root.busy
        running: visible && root.visible
        shine: true
        lineWidth: Math.max(2, Math.round(root.size / 9))
        progress: root.presentation && typeof root.presentation.progress === 'number' ? root.presentation.progress : -1
        segments: root.presentation && root.presentation.segments > 1 ? root.presentation.segments : 1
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
        visible: !root.busy && !root.pulsing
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
