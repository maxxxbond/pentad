pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme
import "../../logic/capture.mjs" as Capture

// One per output: the 3-2-1 before a recording starts, and a red frame around a recorded area while it
// records (an accent one around an area a long screenshot films). The frame runs outside the area, so the video never shows it, and the countdown is gone
// before the recorder starts. A whole-screen recording shows only the countdown. Takes no input.
PanelWindow {
    id: root
    required property var services
    readonly property var desktopState: services.desktop ? services.desktop.state : null
    readonly property var value: !!desktopState && desktopState.kind === 'ready' ? desktopState.value : null
    readonly property int countdown: value ? value.recordCountdown || 0 : 0
    readonly property bool live: !!value && (value.recording === true || value.recordStarting === true)
    // Desktop clears recordTarget once the countdown ends; the frame keeps the last area while recording.
    property var target: null
    readonly property var liveTarget: value ? value.recordTarget || null : null
    onLiveTargetChanged: if (liveTarget)
        target = liveTarget
    onLiveChanged: if (!live && countdown === 0)
        target = null
    // A long screenshot being taken gets the same frame, in the accent colour, so the user sees what
    // to scroll (services/LongCapture.qml). It too runs outside the area and stays out of the frames.
    readonly property var longArea: services.longCapture && services.longCapture.capturing ? services.longCapture.area : null
    readonly property var placement: Capture.recordingPlacement(target || (longArea ? { area: longArea } : null), root.screen ? {
        name: root.screen.name,
        x: root.screen.x,
        y: root.screen.y,
        width: root.screen.width,
        height: root.screen.height
    } : null, Metrics.space1)
    readonly property bool showCountdown: countdown > 0 && !!placement && !!placement.center
    readonly property bool showFrame: !!placement && !!placement.frame && (countdown > 0 || live || !!longArea)

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: 'transparent'
    visible: root.showCountdown || root.showFrame
    onCountdownChanged: {
        if (root.countdown > 0 && !Motion.reducedMotion)
            pop.restart();
    }
    mask: Region {}
    WlrLayershell.namespace: 'pentad-record'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // The frame: accent while counting down, red and breathing once it records.
    Rectangle {
        id: frame
        objectName: 'record-frame'
        visible: root.showFrame
        x: root.placement && root.placement.frame ? root.placement.frame.x - border.width : 0
        y: root.placement && root.placement.frame ? root.placement.frame.y - border.width : 0
        width: root.placement && root.placement.frame ? root.placement.frame.width + 2 * border.width : 0
        height: root.placement && root.placement.frame ? root.placement.frame.height + 2 * border.width : 0
        color: 'transparent'
        radius: Metrics.focusRing
        border.width: Metrics.focusRing
        border.color: root.live ? Theme.tokens.error : Theme.tokens.accent
        SequentialAnimation on opacity {
            running: root.live && !Motion.reducedMotion
            loops: Animation.Infinite
            alwaysRunToEnd: false
            NumberAnimation {
                to: 0.45
                duration: Motion.longDuration * 3
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                to: 1
                duration: Motion.longDuration * 3
                easing.type: Easing.InOutSine
            }
        }
        onVisibleChanged: if (!visible)
            opacity = 1
    }

    // The number: a large disc in the middle of the area, each second popping in.
    ContinuousSurface {
        id: disc
        objectName: 'record-countdown'
        visible: root.showCountdown
        readonly property int size: 3 * Metrics.controlLarge
        width: size
        height: size
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        x: root.placement && root.placement.center ? root.placement.center.x - size / 2 : 0
        y: root.placement && root.placement.center ? root.placement.center.y - size / 2 : 0
        PentadText {
            id: number
            anchors.centerIn: parent
            role: 'display'
            textFormat: Text.PlainText
            font.pixelSize: disc.size / 2
            font.weight: Font.DemiBold
            font.features: {
                'tnum': 1
            }
            color: Theme.tokens.text
            text: String(root.countdown)
            Accessible.name: root.services.text('Recording starts in %1').arg(root.countdown)
        }
        NumberAnimation {
            id: pop
            target: number
            property: 'scale'
            from: 1.25
            to: 1
            duration: Motion.medium
            easing.type: Motion.easeEnter
        }
    }

    // Under the number: how to stop it.
    ContinuousSurface {
        objectName: 'record-cancel-hint'
        visible: disc.visible
        width: hint.implicitWidth + 2 * Metrics.space3
        height: Metrics.controlSmall
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        x: disc.x + (disc.width - width) / 2
        y: disc.y + disc.height + Metrics.space2
        PentadText {
            id: hint
            anchors.centerIn: parent
            role: 'caption'
            textFormat: Text.PlainText
            wrapMode: Text.NoWrap
            color: Theme.tokens.textMuted
            text: root.services.text('Press again to cancel')
        }
    }
}
