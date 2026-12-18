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
    // A timer can stand still part way; a focus session never does.
    readonly property bool paused: running && !!sessions && sessions.paused === true
    // The way out of a running timer: the knob only pauses it, so a quiet Stop stands in the header.
    property bool stoppable: false
    signal stopRequested
    readonly property int usualMinutes: sessions ? sessions.focusLength : 25
    // The minutes under the knob while it is pulled, 0 otherwise.
    readonly property int pulled: pull.active ? CenterLogic.pullMinutes(pull.distance, band.travel) : 0
    readonly property color stateColor: phase === "break" ? Theme.tokens.success : Theme.tokens.accent
    // How far the band is lit: under the knob while pulling, the time left while a session runs.
    readonly property real lit: pulled > 0 ? CenterLogic.pullShare(pulled) : running ? CenterLogic.pullShare(sessions.remaining / 60) : 0
    readonly property int sessionMinutes: running && sessions.session ? Math.round((sessions.session.endsAt - sessions.session.startedAt) / 60000) : 0
    readonly property string shownTime: running ? FocusLogic.clock(sessions.remaining) : text("{count} min", {
        count: pulled > 0 ? pulled : usualMinutes
    })
    readonly property string hint: phase === "break" ? text("Break") : paused ? text("paused") : running ? (sessionMinutes > 0 ? text("left of {count}", {
            count: sessionMinutes
        }) : "") : pulled > 0 ? text("release to start") : text("pull to set")
    // On the sheet the whole cell is the button; as the notch's Focus item only the knob is, so a press
    // that only looks around the scene starts nothing.
    property bool pressAnywhere: true
    pressable: !!sessions && pressAnywhere
    accessibleName: running ? text("End focus") : text("Start focus")
    onActivated: sessions.toggle()

    icon: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
    iconColor: running ? stateColor : Theme.tokens.textMuted
    title: text("Focus")
    lineValue: shownTime

    PentadButton {
        objectName: "center-focus-stop"
        visible: root.stoppable && root.running && !root.line
        anchors.right: parent.right
        anchors.rightMargin: root.padding - Metrics.space2
        y: root.topPadding + Math.round((root.headerHeight - height) / 2)
        controlHeight: Metrics.controlSmall
        variant: "quiet"
        text: root.text("Stop")
        leadingIcon: Qt.resolvedUrl("../../assets/icons/material/activity/stop-circle-symbolic.svg")
        onClicked: root.stopRequested()
    }
    Row {
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        height: root.valueLine
        spacing: Metrics.space2 - 2
        PentadText {
            id: timeText
            anchors.verticalCenter: parent.verticalCenter
            objectName: "center-focus-time"
            text: root.shownTime
            role: "title"
            font.weight: Font.DemiBold
            font.features: {
                "tnum": 1
            }
            wrapMode: Text.NoWrap
            renderType: Text.NativeRendering
        }
        PentadText {
            anchors.baseline: timeText.baseline
            width: parent.width - timeText.width - parent.spacing
            text: root.hint
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
    }
    Item {
        id: band
        objectName: "center-focus-band"
        // The knob's road: from its resting place, just off the anchor, to the band's end.
        readonly property real rest: Metrics.space2
        readonly property real travel: width - knob.width - rest
        readonly property real dotPitch: travel / (CenterLogic.PULL_TICKS - 1)
        visible: !root.line
        x: root.padding
        y: root.contentY + root.valueLine + 9
        width: root.width - 2 * root.padding
        height: 36

        // A dot for every ten minutes along the road.
        Repeater {
            model: CenterLogic.PULL_TICKS
            Rectangle {
                required property int index
                x: Math.round(band.rest + knob.width / 2 + index * band.dotPitch) - 1
                width: 2
                height: 2
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.tokens.text
                opacity: Metrics.trackRest
                visible: index % 2 === 1 && x > knob.x + knob.width
            }
        }
        // Where the band is fastened, and the band itself, stretched from there to the knob.
        Rectangle {
            width: Metrics.space3
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.lit > 0 ? root.stateColor : Theme.tokens.surfaceOverlay
        }
        Rectangle {
            x: 10
            width: Math.max(0, knob.x + knob.width / 2 - x)
            height: Metrics.space1
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            visible: root.lit > 0
            color: root.stateColor
        }
        Rectangle {
            anchors.centerIn: knob
            width: knob.width + 2 * Metrics.space2
            height: width
            radius: width / 2
            visible: pull.active
            color: root.stateColor
            opacity: Metrics.stateSelected
        }
        Rectangle {
            id: knob
            objectName: "center-focus-knob"
            x: Math.round(band.rest + root.lit * band.travel)
            width: band.height
            height: width
            radius: width / 2
            color: pull.active ? root.stateColor : Theme.tokens.surfaceOverlay
            Behavior on x {
                enabled: !Theme.tokens.reducedMotion && !pull.active
                NumberAnimation {
                    duration: Motion.stateDuration
                }
            }
            HoverHandler {
                enabled: !root.pressAnywhere && !!root.sessions
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                enabled: !root.pressAnywhere && !!root.sessions
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: root.sessions.toggle()
            }
            PentadIcon {
                anchors.centerIn: parent
                source: Qt.resolvedUrl("../../assets/icons/material/media/" + (root.running && !root.paused ? "pause" : "play-arrow") + "-symbolic.svg")
                pixelSize: Metrics.statusIcon
                color: pull.active ? Theme.tokens.onAccent : Theme.tokens.text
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
