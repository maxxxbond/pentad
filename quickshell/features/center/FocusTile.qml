import QtQuick
import qs.components
import qs.theme
import "../../logic/focus-session.mjs" as FocusLogic

// The focus widget: a press starts a focus session of the length set in Settings, or ends the one
// that runs. The time left is its value, the line under it fills as the session goes.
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

    icon: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
    iconColor: running ? (phase === "break" ? Theme.tokens.success : Theme.tokens.accent) : Theme.tokens.textMuted
    title: text("Focus")
    lineValue: running ? FocusLogic.clock(sessions.remaining) : FocusLogic.clock((sessions ? sessions.focusLength : 25) * 60)

    Column {
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        spacing: Metrics.space1
        PentadText {
            objectName: "center-focus-time"
            width: parent.width
            text: root.running ? FocusLogic.clock(root.sessions.remaining) : FocusLogic.clock((root.sessions ? root.sessions.focusLength : 25) * 60)
            role: "title"
            font.weight: Font.DemiBold
            color: root.running ? Theme.tokens.textStrong : Theme.tokens.text
            font.features: {
                "tnum": 1
            }
            wrapMode: Text.NoWrap
            solid: true
            renderType: Text.NativeRendering
        }
        PentadText {
            width: parent.width
            text: root.phase === "focus" ? root.text("Press to end") : root.phase === "break" ? root.text("Break") : root.text("Press to start")
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            solid: true
            renderType: Text.NativeRendering
        }
    }
    // The session's progress, a thin line under the words.
    Rectangle {
        x: root.padding
        y: root.height - Metrics.space4 - height
        width: root.width - 2 * root.padding
        height: 3
        radius: height / 2
        visible: root.running && !root.line
        color: Theme.tokens.text
        opacity: Metrics.trackRest
    }
    Rectangle {
        x: root.padding
        y: root.height - Metrics.space4 - height
        width: (root.width - 2 * root.padding) * Math.max(0, Math.min(1, root.progress))
        height: 3
        radius: height / 2
        visible: root.running && !root.line
        color: root.phase === "break" ? Theme.tokens.success : Theme.tokens.accent
    }
}
