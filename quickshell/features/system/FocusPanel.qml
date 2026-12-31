pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/focus-session.mjs" as FocusLogic

// The organizer's Focus tab: start or stop a focus session, and today's screen time by app.
Item {
    id: root
    required property var services
    readonly property var focusService: services.focusSessions || null
    readonly property string phase: focusService ? focusService.phase : "idle"
    property int chosen: focusService ? focusService.focusLength : FocusLogic.DEFAULT_FOCUS
    // Screen time is read when the tab shows and refreshed every minute while it does.
    property var apps: []
    property real total: 0
    objectName: "organizer-focus"

    function t(source, args) { return services.text(source, args); }
    function refresh() {
        if (!focusService || !focusService.countScreenTime) { apps = []; total = 0; return; }
        apps = focusService.topApps(4);
        total = focusService.todayTotal();
    }
    onVisibleChanged: if (visible) refresh()
    Timer { interval: 60000; repeat: true; running: root.visible; onTriggered: root.refresh() }

    Column {
        width: parent.width
        spacing: Metrics.space2
        Item {
            width: parent.width
            height: Metrics.controlLarge
            Column {
                anchors.left: parent.left
                anchors.leftMargin: Metrics.space1
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - action.width - settingsButton.width - Metrics.space4)
                PentadText {
                    objectName: "focus-time"
                    width: parent.width
                    role: "title"
                    solid: true
                    font.features: { "tnum": 1 }
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: root.phase === "idle" ? root.t("Focus session")
                        : FocusLogic.clock(root.focusService ? root.focusService.remaining : 0)
                }
                PentadText {
                    width: parent.width
                    role: "caption"
                    solid: true
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: root.phase === "focus" ? root.t("Do not disturb is on until it ends")
                        : root.phase === "break" ? root.t("Break")
                        : root.t("Silences notifications while you work")
                }
            }
            PentadButton {
                id: settingsButton
                objectName: "focus-settings"
                anchors.right: action.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                controlHeight: Metrics.controlMedium
                variant: "quiet"
                iconSource: Qt.resolvedUrl("../../assets/icons/material/activity/target-symbolic.svg")
                accessibleName: root.t("Focus settings")
                visible: !!root.services.settings
                onClicked: root.services.settings.openPage("focus")
            }
            PentadButton {
                id: action
                objectName: "focus-toggle"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                controlHeight: Metrics.controlMedium
                // The panel is the raised surface; the button sits a step lower, like the length picker.
                restFill: Theme.tokens.surface
                text: root.phase === "idle" ? root.t("Start") : root.t("Stop")
                requestedEnabled: !!root.focusService && !root.services.preview && !root.services.safeMode
                onClicked: root.phase === "idle" ? root.focusService.start(root.chosen) : root.focusService.stop()
            }
        }
        PentadSegmented {
            objectName: "focus-length"
            width: parent.width
            visible: root.phase === "idle"
            implicitHeight: Metrics.controlSmall
            segmentMinimumWidth: Metrics.space6 * 2
            accessibleName: root.t("Session length")
            options: FocusLogic.FOCUS_CHOICES.map(function(minutes) {
                return { value: minutes, label: root.t("{minutes} min", { minutes: minutes }) };
            })
            value: root.chosen
            onActivated: function(value) { root.chosen = value; }
        }
        PentadText {
            width: parent.width
            topPadding: Metrics.space2
            role: "caption"
            solid: true
            color: Theme.tokens.textMuted
            text: !root.focusService || !root.focusService.countScreenTime ? root.t("Screen time is off")
                : root.t("Screen time today · {time}", { time: FocusLogic.duration(root.total, root.t) })
        }
        Repeater {
            model: root.apps
            delegate: Item {
                id: appRow
                required property var modelData
                width: root.width
                height: Metrics.controlSmall
                PentadText {
                    id: appName
                    anchors.left: parent.left
                    anchors.leftMargin: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width * 0.32
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: appRow.modelData.app
                }
                Rectangle {
                    id: track
                    anchors.left: appName.right
                    anchors.leftMargin: Metrics.space2
                    anchors.right: appTime.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    height: Metrics.space1
                    radius: height / 2
                    color: Theme.tokens.layerWell
                    Rectangle {
                        width: Math.max(height, parent.width * appRow.modelData.share)
                        height: parent.height
                        radius: parent.radius
                        color: Theme.tokens.accent
                    }
                }
                PentadText {
                    id: appTime
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.space6 * 2
                    horizontalAlignment: Text.AlignRight
                    role: "caption"
                    color: Theme.tokens.textMuted
                    font.features: { "tnum": 1 }
                    wrapMode: Text.NoWrap
                    text: FocusLogic.duration(appRow.modelData.seconds, root.t)
                }
            }
        }
    }
}
