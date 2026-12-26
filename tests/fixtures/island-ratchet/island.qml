pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.components
import qs.features.center
import qs.theme
import "../../../quickshell/logic/center-panel.mjs" as Center
import "../../../quickshell/logic/continuous-corners.mjs" as Corners
import "../../../quickshell/logic/focus-session.mjs" as Focus

// A real ProcessScene, FocusTile, notch tab row and production notch geometry. Only the
// physical shell host and services are replaced: this fixture cannot play sound or start a timer.
Rectangle {
    id: demo
    width: 574; height: 194
    color: Theme.tokens.surface
    property string mode: "focus"
    property bool safe: false
    property bool allowSound: true
    property int focusDefault: 25
    property int timerDefault: 75
    property int focusStarts: 0
    property int focusStops: 0
    property int timerStarts: 0
    property int timerPauses: 0
    property int timerResumes: 0
    property int timerResets: 0
    property int timerInitial: 0
    property int timerLeft: 0
    property string timerStatus: "idle"
    property int focusInitial: 0
    property int clicks: 0
    property bool sheet: false
    function tr(s, args) { return args && args.count !== undefined ? s.replace("{count}", args.count) : s; }
    function setTheme(reduced) {
        Theme.resolve({appearance: "dark", accent: "#a8bf90", fontFamily: "Geist", reducedMotion: reduced});
    }
    function setFocusLeft(sec) { focus.now = focus.session.endsAt - sec * 1000; }
    function clear() { focus.session = Focus.idleSession(); timerStatus = "idle"; }
    QtObject {
        id: focus
        readonly property int focusLength: demo.focusDefault
        property var session: Focus.idleSession()
        property real now: 0
        readonly property string phase: session.phase
        readonly property int remaining: Focus.remainingSeconds(session, now)
        function start(minutes) {
            session = Focus.startFocus(minutes === undefined ? focusLength : minutes, 5, now);
            demo.focusInitial = session.focusMinutes; ++demo.focusStarts;
        }
        function toggle() {
            if (phase === "idle") start();
            else { session = Focus.idleSession(); ++demo.focusStops; }
        }
    }
    QtObject {
        id: timerService
        readonly property int timerSeconds: demo.timerDefault
    }
    QtObject {
        id: soundCounter
        readonly property bool ratchetEnabled: demo.allowSound
        function playRatchet() { ++demo.clicks; }
    }
    readonly property var activities: {
        const a = [];
        if (focus.phase !== "idle") a.push({kind:focus.phase, remainingSeconds:focus.remaining,
            totalSeconds:(focus.session.endsAt-focus.session.startedAt)/1000});
        if (timerStatus !== "idle") a.push({kind:"timer", status:timerStatus,
            remainingSeconds:timerLeft,totalSeconds:timerInitial});
        return a;
    }
    readonly property var tabs: Center.withStarters(Center.notchTabs(activities, true, null),
        {focus:true,timer:true,recording:true}, {})
    readonly property var rowData: demo.tabs.find(t => t.key === mode || t.key === "start-" + mode)
    Item {
        id: host
        x: 16; y: 8; width: Math.max(0, demo.width-32); height: Center.TAB_HEIGHT+Center.NOTCH_GAP+124
        readonly property var geometry: Corners.notchGeometry(width, height, Metrics.radiusBlock,
            tabs.litX, Math.max(0,tabs.litWidth), Center.TAB_HEIGHT, Center.NOTCH_GAP)
        Shape {
            anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0; y1: host.geometry.cardTop; x2: 0; y2: host.height
                    GradientStop { position: 0; color: tabs.tabFill }
                    GradientStop { position: 1; color: Theme.tokens.surfaceRaised }
                }
                PathSvg { path: host.geometry.path || "M 0 0" }
            }
        }
        NotchTabs {
            id: tabs
            width: parent.width; height: Center.TAB_HEIGHT
            tabs: demo.tabs; current: demo.rowData ? demo.rowData.key : ""
            musicTitle: "Music"; drawTab: false
            tabFill: Qt.tint(Theme.tokens.surfaceRaised,Qt.alpha(card.toneColor,0.24))
            onPicked: key => { if (key.endsWith("timer")) demo.mode="timer"; else if (key.endsWith("focus")) demo.mode="focus"; }
        }
        ProcessScene {
            id: card
            y: Center.TAB_HEIGHT + Center.NOTCH_GAP; width: parent.width; height: implicitHeight
            visible: !demo.sheet
            can: ({focus:true,timer:true})
            activity: demo.rowData ? demo.rowData.activity : null
            text: demo.tr
            sessions: demo.safe ? null : focus
            timer: demo.safe ? null : timerService
            sounds: demo.safe ? null : soundCounter
            onActionRequested: function(id) {
                if (id === "start-timer" || id.indexOf("start-timer:") === 0) {
                    demo.timerInitial = id === "start-timer" ? demo.timerDefault : Number(id.split(":")[1]);
                    demo.timerLeft = demo.timerInitial; demo.timerStatus = "running"; ++demo.timerStarts;
                } else if (id === "timer-pause") { demo.timerStatus = "paused"; ++demo.timerPauses; }
                else if (id === "timer-resume") { demo.timerStatus = "running"; ++demo.timerResumes; }
                else if (id === "timer-reset") { demo.timerStatus = "idle"; ++demo.timerResets; }
            }
        }
        FocusTile {
            objectName: "sheet-fixture"
            visible: demo.sheet
            box: ({x:0,y:Center.TAB_HEIGHT+Center.NOTCH_GAP,width:host.width,height:124})
            sessions: demo.safe ? null : focus; sounds: soundCounter; text: demo.tr
        }
    }
    Component.onCompleted: setTheme(false)
}
