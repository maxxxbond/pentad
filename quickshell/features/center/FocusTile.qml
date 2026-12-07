pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/focus-session.mjs" as FocusLogic

// The focus widget. Its knob sits on a band of ticks, five minutes each: pull it to the right to pick
// a length and let go to start. A press starts the length set in Settings, or ends the session that
// runs; the band then stays lit as far as the time left reaches and runs down with it.
CenterCard {
    id: root
    // services.focusSessions, or null.
    required property var sessions
    required property var text
    readonly property string phase: sessions ? sessions.phase : "idle"
    readonly property bool running: phase !== "idle"
    readonly property int usualMinutes: sessions ? sessions.focusLength : 25
    // The minutes under the knob while it is pulled, 0 otherwise.
    readonly property int pulled: pull.active ? CenterLogic.pullMinutes(pull.distance, band.travel) : 0
    readonly property color stateColor: phase === "break" ? Theme.tokens.success : Theme.tokens.accent
    // How far the band is lit: under the knob while pulling, the time left while a session runs.
    readonly property real lit: pulled > 0 ? CenterLogic.pullShare(pulled) : running ? CenterLogic.pullShare(sessions.remaining / 60) : 0
    readonly property string shownTime: pulled > 0 ? FocusLogic.clock(pulled * 60) : running ? FocusLogic.clock(sessions.remaining) : FocusLogic.clock(usualMinutes * 60)
    pressable: !!sessions
    accessibleName: running ? text("End focus") : text("Start focus")
    onActivated: sessions.toggle()

    icon: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
    iconColor: running ? stateColor : Theme.tokens.textMuted
    title: text("Focus")
    trailing: phase === "break" ? text("Break") : ""
    lineValue: shownTime

    PentadText {
        objectName: "center-focus-time"
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        text: root.shownTime
        role: "title"
        font.weight: Font.DemiBold
        color: Theme.tokens.text
        font.features: {
            "tnum": 1
        }
        wrapMode: Text.NoWrap
        solid: true
        renderType: Text.NativeRendering
    }
    Item {
        id: band
        objectName: "center-focus-band"
        // The knob's road: from its resting place to the band's last tick.
        readonly property real travel: width - knob.width
        visible: !root.line
        x: root.padding
        y: root.height - Metrics.space3 - height
        width: root.width - 2 * root.padding
        height: Metrics.controlSmall

        Repeater {
            model: CenterLogic.PULL_TICKS
            Rectangle {
                required property int index
                readonly property real share: index / (CenterLogic.PULL_TICKS - 1)
                readonly property bool on: root.lit > 0 && share <= root.lit
                // Every third tick is a quarter of an hour and stands taller.
                readonly property bool tall: index % 3 === 2
                x: Math.round(knob.width / 2 + share * band.travel)
                width: 2
                height: tall ? Metrics.space3 : Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                radius: width / 2
                color: on ? root.stateColor : Theme.tokens.text
                opacity: on ? 1 : Metrics.trackRest
            }
        }
        Rectangle {
            id: knob
            objectName: "center-focus-knob"
            x: root.pulled > 0 ? Math.round(CenterLogic.pullShare(root.pulled) * band.travel) : 0
            width: Metrics.controlSmall
            height: Metrics.controlSmall
            radius: width / 2
            color: root.running || pull.active ? root.stateColor : Theme.tokens.layerWell
            Behavior on x {
                enabled: !Theme.tokens.reducedMotion && !pull.active
                NumberAnimation {
                    duration: Motion.stateDuration
                    easing.type: Easing.OutCubic
                }
            }
            PentadIcon {
                anchors.centerIn: parent
                source: Qt.resolvedUrl("../../assets/icons/material/media/" + (root.running ? "pause" : "play-arrow") + "-symbolic.svg")
                pixelSize: Metrics.exposedIcon
                color: root.running || pull.active ? Theme.tokens.onAccent : Theme.tokens.text
            }
        }
        DragHandler {
            id: pull
            readonly property real distance: active ? centroid.position.x - centroid.pressPosition.x : 0
            // The last length seen before the fingers let go: by then `active` is already false.
            property int last: 0
            enabled: !!root.sessions && !root.running
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onDistanceChanged: if (active)
                last = CenterLogic.pullMinutes(distance, band.travel)
            onActiveChanged: {
                if (active) {
                    last = 0;
                    return;
                }
                if (last > 0)
                    root.sessions.start(last);
                last = 0;
            }
        }
    }
}
