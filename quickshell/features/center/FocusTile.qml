import QtQuick
import qs.components
import qs.theme
import "../../logic/focus-session.mjs" as FocusLogic

// The focus card (S, one cell): a press starts a focus session of the length set in Settings, or ends
// the one that runs. The time left is the card's big number, the ring fills as the session goes.
CenterCard {
    id: root
    // services.focusSessions, or null.
    required property var sessions
    required property var text
    readonly property string phase: sessions ? sessions.phase : "idle"
    readonly property bool running: phase !== "idle"
    readonly property real progress: {
        if (!running || !sessions.session)
            return 0;
        const length = sessions.session.endsAt - sessions.session.startedAt;
        return length > 0 ? 1 - sessions.remaining * 1000 / length : 0;
    }
    pressable: !!sessions
    accessibleName: running ? text("End focus") : text("Start focus")
    onActivated: sessions.toggle()

    Item {
        id: badge
        // The icon lines up with the other cards' icons; the ring sits just around it.
        width: Metrics.controlSmall
        height: width
        x: root.padding - (width - Metrics.statusIcon) / 2
        y: x
        PentadProgressRing {
            anchors.fill: parent
            visible: root.running
            progress: root.progress
            lineWidth: 2
            color: root.phase === "break" ? Theme.tokens.success : Theme.tokens.accent
        }
        PentadIcon {
            anchors.centerIn: parent
            source: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
            pixelSize: Metrics.statusIcon
            color: root.running ? Theme.tokens.textStrong : Theme.tokens.textMuted
        }
    }
    Column {
        x: root.padding
        width: root.width - 2 * root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        spacing: Metrics.space1
        PentadText {
            objectName: "center-focus-time"
            width: parent.width
            text: root.running ? FocusLogic.clock(root.sessions.remaining) : FocusLogic.clock((root.sessions ? root.sessions.focusLength : 25) * 60)
            role: "display"
            color: root.running ? Theme.tokens.textStrong : Theme.tokens.textMuted
            font.features: {
                "tnum": 1
            }
            wrapMode: Text.NoWrap
            solid: true
            renderType: Text.NativeRendering
        }
        PentadText {
            width: parent.width
            text: root.phase === "focus" ? root.text("Focus") : root.phase === "break" ? root.text("Break") : root.text("Start focus")
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            solid: true
            renderType: Text.NativeRendering
        }
    }
}
