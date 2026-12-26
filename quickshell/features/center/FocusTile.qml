pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/focus-session.mjs" as FocusLogic
import "../../logic/ratchet.mjs" as Dial

// The same physical control serves two independent owners. On the sheet its header still identifies
// the widget. In the island the active tab already names it: keep only the time and the mechanism.
CenterCard {
    id: root
    required property var sessions
    required property var text
    property var sounds: null
    property bool island: false
    property bool pressAnywhere: true
    property bool stoppable: false
    property int usualSeconds: sessions ? sessions.focusLength * 60 : FocusLogic.DEFAULT_FOCUS * 60
    readonly property string phase: sessions ? sessions.phase : "idle"
    readonly property bool running: phase !== "idle"
    readonly property bool paused: running && !!sessions && sessions.paused === true
    readonly property color stateColor: phase === "break" ? Theme.tokens.success : Theme.tokens.accent
    readonly property int safeSeconds: Number.isFinite(usualSeconds) && usualSeconds > 0 ? usualSeconds : 1500
    readonly property int leftSeconds: running && sessions && Number.isFinite(sessions.remaining) ? Math.max(0, sessions.remaining) : 0
    readonly property real sessionSeconds: running && sessions && sessions.session
        ? Math.max(0, (sessions.session.endsAt - sessions.session.startedAt) / 1000) : 0
    readonly property int displaySeconds: running ? leftSeconds : band.chosen > 0 ? band.chosen * 60 : safeSeconds
    readonly property bool showUnit: !running && displaySeconds % 60 === 0
    readonly property string digits: showUnit ? String(displaySeconds / 60) : FocusLogic.clock(displaySeconds)
    readonly property string shownTime: showUnit ? text("{count} min", {count: displaySeconds / 60}) : digits
    signal stopRequested()

    pressable: !!sessions && pressAnywhere
    // Clicks in the mechanism are handled once by the mechanism, never by the sheet underneath.
    tapOwner: band
    activeFocusOnTab: pressable && line && visible
    accessibleName: stoppable ? (running ? (paused ? text("Resume") : text("Pause")) : text("Start"))
        : running ? text("End focus") : text("Start focus")
    onActivated: if (sessions && enabled) sessions.toggle()
    onSessionsChanged: if (band) band.cancel()
    icon: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
    iconColor: running ? stateColor : Theme.tokens.textMuted
    title: island && !line ? "" : stoppable ? text("Timer") : text("Focus")
    lineValue: shownTime

    Row {
        id: readout
        x: root.padding
        y: root.island ? root.topPadding : root.contentY
        height: root.island ? 43 : root.valueLine
        width: Math.max(0, (stopButton.visible ? stopButton.x - Metrics.space2 : root.width - root.padding) - x)
        spacing: Metrics.space2 - 2
        visible: !root.line
        PentadText {
            id: timeText
            objectName: "center-focus-time"
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, readout.width - (unit.visible ? unit.implicitWidth + readout.spacing : 0)))
            text: root.digits
            role: "title"
            font.pixelSize: root.island && root.width >= 225 ? Metrics.textDisplay : Metrics.textTitle
            font.weight: Font.Medium
            font.letterSpacing: root.island ? -0.8 : 0
            font.features: ({ "tnum": 1 })
            wrapMode: Text.NoWrap; elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
        PentadText {
            id: unit
            anchors.baseline: timeText.baseline
            visible: root.showUnit && readout.width >= 66
            text: root.text("min")
            role: root.island ? "body" : "caption"
            color: Theme.tokens.textMuted
            renderType: Text.NativeRendering
        }
    }
    PentadButton {
        id: stopButton
        objectName: "center-focus-stop"
        visible: root.stoppable && root.running && !root.line
        anchors.right: parent.right; anchors.rightMargin: root.padding
        y: root.topPadding + Math.round((readout.height - height) / 2)
        controlHeight: Metrics.controlSmall; variant: "quiet"
        text: root.text("Stop")
        requestedEnabled: !!root.sessions
        onClicked: root.stopRequested()
    }
    DurationRatchet {
        id: band
        visible: !root.line
        x: root.padding
        width: Math.max(0, root.width - 2 * x)
        height: Math.max(0, Math.min(44, root.height - readout.y - readout.height))
        y: Math.max(readout.y + readout.height, root.height - height - (root.island ? Metrics.space3 : Metrics.space1))
        enabled: !!root.sessions && root.enabled
        running: root.running; paused: root.paused; timer: root.stoppable
        accent: root.stateColor
        actionName: root.accessibleName
        valueName: root.shownTime + (root.paused ? " · " + root.text("paused")
            : root.phase === "break" ? " · " + root.text("Break") : "")
        tapAnywhere: root.pressAnywhere
        sounds: root.sounds
        usualSeconds: root.safeSeconds
        remainingSeconds: root.leftSeconds
        totalSeconds: root.sessionSeconds
        onToggleRequested: if (root.sessions && root.enabled) root.sessions.toggle()
        onDurationRequested: minutes => {
            if (root.sessions && root.enabled && !root.running && Dial.dialMinutes(minutes)) root.sessions.start(minutes);
        }
    }
}
