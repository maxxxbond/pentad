pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.features.bar
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/island-activities.mjs" as IslandLogic

// One process shown big in the notch (logic/center-panel.mjs sceneView). The notch's card behind it
// takes its state colour (`toneColor`): red for a recording, the accent for work. Three
// layouts: a row (the disc or the game's cover with what it is, the number large, how far along, the
// live sound of a recording), a ring for a timer (the time inside a ring that empties) and the middle
// for a game (its name, the clock, the replay first). Up to three actions end every layout.
Item {
    id: root
    property var activity: null
    // Which actions the shell can carry out here: { replay, resume, stopRecording, timer, activity, notifications, steam }.
    property var can: ({})
    property var text: function (source) {
        return source;
    }
    property var plural: function (count, one, other) {
        return (count === 1 ? one : other).replace("{count}", count);
    }
    // services.visualizer for a recording's live sound; null leaves the wave out.
    property var visualizer: null
    // services.focusSessions, or null: the Focus item draws its band from it.
    property var sessions: null
    // services.activity, or null: the timer's band reads and drives the timer through it.
    property var timer: null
    // Which band a band scene draws: "focus" (a session, its break, its starter) or "timer".
    readonly property string bandKind: activity && (activity.kind === "timer" || activity.start === "timer") ? "timer" : "focus"
    // The timer as the band reads a focus session: its phase, its usual length, what is left.
    QtObject {
        id: timerSource
        readonly property var state: root.activity && root.activity.kind === "timer" ? root.activity : null
        readonly property string phase: state && (state.status === "running" || state.status === "paused") ? "focus" : "idle"
        readonly property bool paused: !!state && state.status === "paused"
        readonly property int focusLength: Math.max(1, Math.round((root.timer && root.timer.timerSeconds > 0 ? root.timer.timerSeconds : 1500) / 60))
        readonly property real remaining: state ? Math.max(0, Number(state.remainingSeconds) || 0) : 0
        readonly property var session: state && state.totalSeconds > 0 ? {
            startedAt: 0,
            endsAt: state.totalSeconds * 1000
        } : null
        function toggle() {
            root.actionRequested(phase === "idle" ? "start-timer" : paused ? "timer-resume" : "timer-pause");
        }
        function start(minutes) {
            root.actionRequested("start-timer:" + minutes * 60);
        }
    }
    signal actionRequested(string id)

    readonly property var view: IslandLogic.activityPresentation(activity, text, plural)
    readonly property var scene: CenterLogic.sceneView(activity, can, text)
    readonly property string layout: scene ? scene.layout : "row"
    readonly property string tone: view ? view.tone || "text" : "text"
    readonly property color toneColor: tone === "error" ? Theme.tokens.error : tone === "warning" ? Theme.tokens.warning : tone === "success" ? Theme.tokens.success : Theme.tokens.accent
    readonly property color heroColor: tone === "text" ? Theme.tokens.textStrong : toneColor
    readonly property string heroText: scene ? scene.hero : ""
    readonly property string titleText: scene && scene.title ? scene.title : view ? view.title || "" : ""
    // The detail without what the title and the big number already say.
    readonly property string detailText: {
        if (scene && scene.detail)
            return scene.detail;
        let detail = view && view.detail ? view.detail : "";
        if (scene && scene.title && detail.indexOf(scene.title + " · ") === 0)
            detail = detail.slice(scene.title.length + 3);
        if (heroText)
            detail = detail.replace(" · " + heroText, "").replace(heroText, "");
        return detail === heroText ? "" : detail;
    }
    readonly property bool hasProgress: !!scene && scene.progress !== null

    objectName: "center-process-scene"
    implicitWidth: CenterLogic.PLAYER_WIDTH
    implicitHeight: card.height
    visible: !!scene

    ContinuousSurface {
        id: card
        objectName: "center-process-card"
        width: parent.width
        height: root.layout === "band" ? CenterLogic.SMALL_HEIGHT : (root.layout === "centre" ? centreBody.implicitHeight : rowBody.implicitHeight) + 2 * Metrics.space4
        extent: Metrics.radiusBlock
        // No fill of its own: the notch is the card.
        fill: "transparent"
        clipContent: true
        // ---- a row: recording, downloads, jobs ----
        Column {
            id: rowBody
            visible: root.layout === "row"
            x: Metrics.space4
            y: Metrics.space4
            width: parent.width - 2 * Metrics.space4
            spacing: Metrics.space2
            Row {
                width: parent.width
                spacing: Metrics.space3
                Item {
                    id: lead
                    readonly property bool cover: !!root.scene && !!root.scene.art
                    // Nothing runs yet (a starter): no badge, the title starts the line.
                    visible: cover || !!root.view
                    width: visible ? (cover ? Metrics.controlLarge + Metrics.space1 : Metrics.controlSmall) : 0
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    IslandBadge {
                        anchors.centerIn: parent
                        visible: !lead.cover
                        size: Metrics.controlSmall
                        presentation: root.view
                        progressAccessibleName: root.text("In progress")
                    }
                    // A game's cover, a rounded square like the player's.
                    Rectangle {
                        id: artMask
                        anchors.fill: parent
                        radius: Metrics.radiusMedium
                        visible: false
                        layer.enabled: true
                    }
                    Image {
                        id: art
                        anchors.fill: parent
                        visible: false
                        source: lead.cover ? "file://" + root.scene.art : ""
                        sourceSize: Qt.size(96, 96)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    MultiEffect {
                        anchors.fill: art
                        source: art
                        visible: lead.cover && art.status === Image.Ready
                        maskEnabled: true
                        maskSource: artMask
                    }
                }
                Column {
                    width: parent.width - (lead.visible ? lead.width + parent.spacing : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        width: parent.width
                        text: root.titleText
                        role: "section"
                        font.weight: Font.DemiBold
                        color: Theme.tokens.textStrong
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    PentadText {
                        width: parent.width
                        visible: text !== ""
                        text: root.detailText
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
            }
            PentadText {
                objectName: "center-process-hero"
                visible: text !== ""
                width: parent.width
                text: root.heroText
                font.pixelSize: Metrics.textHero
                font.weight: Font.DemiBold
                font.features: ({
                        "tnum": 1
                    })
                color: root.heroColor
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            // Small print under the row: the line of a game's log that explains a crash.
            PentadText {
                objectName: "center-process-note"
                visible: text !== ""
                width: parent.width
                text: root.scene && root.scene.note ? root.scene.note : ""
                role: "caption"
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            // The sound going into a recording, as a strip of level bars that runs from right to left.
            Item {
                id: wave
                objectName: "center-process-wave"
                readonly property bool live: root.visible && root.layout === "row" && !!root.scene && root.scene.wave && !!root.visualizer
                // Never below zero: the row can be narrower than nothing while it is laid out.
                readonly property int count: Math.max(0, Math.floor(width / (Metrics.space1 * 1.5)))
                // Keep the live lease so the analyzer can start, but sample only real frames.
                readonly property bool sampling: live && count > 0 && !Theme.tokens.reducedMotion
                    && root.visualizer.state?.kind === "ready"
                property var levels: []
                onSamplingChanged: if (!sampling && levels.length) levels = []
                property string consumer: ""
                visible: live
                width: parent.width
                height: Metrics.controlSmall
                function sync() {
                    if (live && !consumer && root.visualizer && typeof root.visualizer.acquire === "function") {
                        consumer = "center-process-wave";
                        root.visualizer.acquire(consumer);
                    } else if (!live && consumer) {
                        root.visualizer.release(consumer);
                        consumer = "";
                    }
                }
                onLiveChanged: sync()
                Component.onCompleted: sync()
                Component.onDestruction: if (consumer && root.visualizer)
                    root.visualizer.release(consumer)
                function level() {
                    const state = root.visualizer ? root.visualizer.state : null;
                    const values = state && state.kind === "ready" && state.value ? state.value.values || [] : [];
                    let sum = 0;
                    for (let i = 0; i < values.length; i++)
                        sum += Number(values[i] || 0) * Number(values[i] || 0);
                    return values.length ? Math.min(1, Math.sqrt(sum / values.length) * 1.6) : 0;
                }
                Timer {
                    interval: 90
                    repeat: true
                    running: wave.sampling
                    onTriggered: {
                        const next = wave.levels.slice(Math.max(0, wave.levels.length - wave.count + 1));
                        next.push(wave.level());
                        wave.levels = next;
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1 / 2
                    Repeater {
                        model: wave.count
                        delegate: Rectangle {
                            required property int index
                            readonly property real value: {
                                const at = wave.levels.length - wave.count + index;
                                return at >= 0 ? wave.levels[at] : 0;
                            }
                            width: Metrics.space1
                            height: Math.max(Metrics.space1, value * wave.height)
                            radius: width / 2
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            color: Qt.alpha(root.toneColor, 0.35 + 0.65 * value)
                        }
                    }
                }
            }
            ProgressTrack {
                visible: root.hasProgress
                width: parent.width
            }
            Item {
                width: 1
                height: Metrics.space1
                visible: rowActions.count > 0
            }
            ActionRow {
                id: rowActions
            }
        }

        // ---- a band: focus or the timer, the band the sheet's Focus widget had ----
        FocusTile {
            objectName: "center-process-band"
            visible: root.layout === "band"
            box: visible ? {
                x: 0,
                y: 0,
                width: card.width,
                height: card.height
            } : null
            pressAnywhere: false
            readonly property bool timer: root.bandKind === "timer"
            sessions: timer ? (root.timer ? timerSource : null) : root.sessions
            text: root.text
            icon: Qt.resolvedUrl("../../assets/icons/material/activity/timer-symbolic.svg")
            title: timer ? root.text("Timer") : root.text("Focus")
            accessibleName: timer ? (running ? root.text("Pause") : root.text("Start")) : running ? root.text("End focus") : root.text("Start focus")
            stoppable: timer
            onStopRequested: root.actionRequested("timer-reset")
        }

        // ---- the middle: a game ----
        Column {
            id: centreBody
            visible: root.layout === "centre"
            x: Metrics.space4
            y: Metrics.space4
            width: parent.width - 2 * Metrics.space4
            spacing: Metrics.space1
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.titleText
                role: "section"
                font.weight: Font.DemiBold
                color: Theme.tokens.textStrong
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.text("Playing")
                role: "caption"
                color: Theme.tokens.textMuted
            }
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.heroText
                font.pixelSize: Metrics.textHero
                font.weight: Font.DemiBold
                font.features: ({
                        "tnum": 1
                    })
                color: root.heroColor
            }
            Item {
                width: 1
                height: Metrics.space2
            }
            ActionRow {
                id: centreActions
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    component ProgressTrack: Rectangle {
        objectName: "center-process-progress"
        height: Metrics.space2 - 2
        radius: height / 2
        color: Theme.tokens.layerTrack
        Rectangle {
            width: root.hasProgress ? parent.width * root.scene.progress : 0
            height: parent.height
            radius: parent.radius
            color: root.toneColor
            Behavior on width {
                PentadSpatialAnimation {}
            }
        }
    }

    component ActionRow: Row {
        readonly property int count: actionRepeater.count
        visible: count > 0
        spacing: Metrics.space2
        Repeater {
            id: actionRepeater
            model: root.scene ? root.scene.actions : []
            delegate: PentadButton {
                required property var modelData
                objectName: "center-process-action"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                text: root.text(modelData.label)
                variant: modelData.tone === "primary" ? "primary" : modelData.tone === "danger" ? "danger" : "secondary"
                leadingIcon: Qt.resolvedUrl("../../assets/icons/material/" + modelData.icon + "-symbolic.svg")
                onClicked: root.actionRequested(modelData.id)
            }
        }
    }
}
