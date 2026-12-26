pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/welcome-apps.mjs" as Apps

// The recommended apps: a shell, terminal, browser, file manager and media player
// (logic/welcome-apps.mjs, tools/pentad_apps.py). In the welcome tour each kind has a box that starts
// on "Keep as it is". With `picksOnly` (Settings → Default apps, which has the full boxes below) each
// row offers the recommended app only, and what a PC needs for games follows. Either way the button
// says what would happen and asks once more before anything installs, with one password prompt.
Column {
    id: root
    required property var services
    property bool picksOnly: false
    readonly property var system: services.systemSettings || null
    readonly property var apps: Apps.survey(system ? system.recommendedApps : null)
    readonly property bool loading: !!system && system.recommendedApps === null
    readonly property var recommended: Apps.recommendedPicks(apps)
    readonly property bool canRecommend: Object.keys(recommended).length > 0
    property var picks: ({})
    readonly property var steps: Apps.plan(apps, picks)
    property bool confirming: false
    property string pendingRequest: ""
    property string result: ""
    property bool failed: false
    readonly property bool busy: pendingRequest !== ""
    // On a settings page the card lies flat on its section, so the lines below it keep the row inset.
    readonly property real inset: picksOnly ? Metrics.settingsRowInset : 0

    function t(source, args) {
        return root.services.text(source, args);
    }
    function pick(category, value) {
        root.picks = Object.assign({}, root.picks, {
            [category]: value
        });
        root.confirming = false;
        root.result = "";
    }
    // Fills the picks and goes straight to the sentence that says what would happen.
    function propose(picks) {
        root.picks = picks;
        root.result = "";
        root.confirming = true;
    }
    function cancel() {
        root.confirming = false;
        if (root.picksOnly)
            root.picks = ({});
    }
    function apply() {
        if (!root.system || root.steps.empty || root.busy)
            return;
        root.result = "";
        root.pendingRequest = root.system.installRecommendedApps(root.steps.picks);
    }

    spacing: Metrics.space4
    width: parent ? parent.width : 320
    Component.onCompleted: if (system)
        system.refreshRecommendedApps()

    Connections {
        target: root.system
        function onCommandFinished(requestId, reply) {
            if (requestId !== root.pendingRequest)
                return;
            root.pendingRequest = "";
            root.confirming = false;
            root.failed = reply.ok !== true;
            root.result = Apps.outcome(reply, root.t);
            if (reply.ok === true || root.picksOnly)
                root.picks = ({});
        }
    }

    SettingsRowCard {
        id: card
        objectName: "welcome-apps"
        width: root.width
        SettingsRow {
            visible: root.apps.rows.length === 0
            width: card.width
            label: root.t("Apps")
            PentadText {
                text: root.loading ? root.t("Loading…") : root.t("Could not read which apps are installed.")
                color: Theme.tokens.textMuted
            }
        }
        Repeater {
            model: root.apps.rows
            delegate: SettingsRow {
                id: appRow
                required property int index
                // Read from the JS array: a model role would turn nested lists into Qt lists.
                readonly property var row: root.apps.rows[index]
                readonly property var options: Apps.rowOptions(row, root.apps.canInstall, root.t)
                readonly property var choice: Apps.recommendedChoice(row, root.apps.canInstall)
                readonly property string picked: root.picks[row.category] || ""
                visible: !root.picksOnly || choice !== null
                width: card.width
                label: root.t(row.label)
                helpText: choice ? root.t("Recommended: {app}.", {
                    app: choice.name
                }) + " " + root.t(row.why) : ""
                PentadComboBox {
                    objectName: "welcome-app-" + appRow.row.category
                    visible: !root.picksOnly
                    width: parent ? parent.width : 320
                    implicitWidth: 320
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    model: appRow.options
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: Math.max(0, appRow.options.findIndex(option => option.value === appRow.picked))
                    accessibleName: appRow.label
                    enabled: !root.busy
                    onActivated: function (index) {
                        root.pick(appRow.row.category, appRow.options[index].value);
                        currentIndex = Qt.binding(function () {
                            return Math.max(0, appRow.options.findIndex(option => option.value === appRow.picked));
                        });
                    }
                }
                Row {
                    visible: root.picksOnly && appRow.choice !== null
                    anchors.right: parent ? parent.right : undefined
                    spacing: Metrics.space3
                    readonly property bool current: !!appRow.choice && appRow.choice.id === appRow.row.current
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: !appRow.choice ? "" : parent.current ? root.t("{name} (now)", {
                            name: appRow.choice.name
                        }) : appRow.choice.name
                        color: parent.current ? Theme.tokens.textMuted : Theme.tokens.text
                    }
                    PentadButton {
                        objectName: "recommended-app-" + appRow.row.category
                        visible: !parent.current
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        requestedEnabled: !root.busy && !root.services.safeMode
                        text: appRow.choice && appRow.choice.installed ? root.t("Set as default") : root.t("Install")
                        accessibleName: text + ": " + (appRow.choice ? appRow.choice.name : "")
                        onClicked: root.propose({
                            [appRow.row.category]: appRow.choice.id
                        })
                    }
                }
            }
        }
    }

    // What the picks would do, then the one button; a second press after the sentence installs.
    PentadText {
        objectName: "welcome-apps-plan"
        visible: root.confirming || root.busy
        x: root.inset
        width: root.width - 2 * root.inset
        color: Theme.tokens.textMuted
        lineHeight: 1.3
        text: Apps.confirmation(root.steps, root.t)
    }
    PentadText {
        objectName: "welcome-apps-result"
        visible: text !== "" && !root.busy
        x: root.inset
        width: root.width - 2 * root.inset
        color: root.failed ? Theme.tokens.error : Theme.tokens.textMuted
        text: root.result
    }
    Row {
        x: root.inset
        spacing: Metrics.space2
        visible: !root.steps.empty || root.busy || root.canRecommend
        PentadButton {
            objectName: "welcome-apps-recommended"
            visible: root.canRecommend && !root.confirming && !root.busy
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceOverlay
            text: root.t("Use all recommended")
            requestedEnabled: !root.services.safeMode
            onClicked: root.propose(root.recommended)
        }
        PentadButton {
            objectName: "welcome-apps-apply"
            visible: !root.steps.empty || root.busy
            controlHeight: Metrics.controlMedium
            variant: root.confirming ? "primary" : "secondary"
            pending: root.busy
            keepPendingLabel: true
            text: root.busy ? root.t("Installing…") : root.confirming ? (root.steps.install.length > 0 ? root.t("Install") : root.t("Set as default")) : root.t("Use these apps")
            requestedEnabled: !root.busy && !root.services.safeMode
            onClicked: root.confirming ? root.apply() : root.confirming = true
        }
        PentadButton {
            objectName: "welcome-apps-cancel"
            visible: root.confirming && !root.busy
            controlHeight: Metrics.controlMedium
            restFill: "transparent"
            ink: Theme.tokens.textMuted
            text: root.t("Cancel")
            onClicked: root.cancel()
        }
    }
    Loader {
        width: root.width
        active: root.picksOnly
        visible: active
        sourceComponent: SettingsRowCard {
            id: gamesCard
            SettingsGameStores {
                width: gamesCard.width
                services: root.services
                picksOnly: true
            }
        }
    }
}
