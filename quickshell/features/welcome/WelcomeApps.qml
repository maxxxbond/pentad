pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import qs.features.settings
import "../../logic/welcome-apps.mjs" as Apps

// The welcome tour's apps step: one box per kind of app, each starting on "Keep as it is". The
// button below says what would happen and asks once more before anything installs; Next or Skip
// leave every app as it was. tools/pentad_apps.py installs what is missing with one password prompt
// and makes the picks the defaults.
Column {
    id: root
    required property var services
    readonly property var system: services.systemSettings || null
    readonly property var apps: Apps.survey(system ? system.recommendedApps : null)
    readonly property bool loading: !!system && system.recommendedApps === null
    property var picks: ({})
    readonly property var steps: Apps.plan(apps, picks)
    property bool confirming: false
    property string pendingRequest: ""
    property string result: ""
    property bool failed: false
    readonly property bool busy: pendingRequest !== ""

    function t(source, args) {
        return root.services.text(source, args);
    }
    function pick(category, value) {
        root.picks = Object.assign({}, root.picks, { [category]: value });
        root.confirming = false;
        root.result = "";
    }
    function apply() {
        if (!root.system || root.steps.empty || root.busy) return;
        root.result = "";
        root.pendingRequest = root.system.installRecommendedApps(root.steps.picks);
    }

    spacing: Metrics.space4
    width: parent ? parent.width : 320
    Component.onCompleted: if (system) system.refreshRecommendedApps()

    Connections {
        target: root.system
        function onCommandFinished(requestId, reply) {
            if (requestId !== root.pendingRequest) return;
            root.pendingRequest = "";
            root.confirming = false;
            root.failed = reply.ok !== true;
            root.result = Apps.outcome(reply, root.t);
            if (reply.ok === true) root.picks = ({});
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
                readonly property string picked: root.picks[row.category] || ""
                width: card.width
                label: root.t(row.label)
                PentadComboBox {
                    objectName: "welcome-app-" + appRow.row.category
                    width: parent ? parent.width : 240
                    implicitWidth: 220
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    model: appRow.options
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: Math.max(0, appRow.options.findIndex(option => option.value === appRow.picked))
                    accessibleName: appRow.label
                    enabled: !root.busy
                    onActivated: function(index) {
                        root.pick(appRow.row.category, appRow.options[index].value);
                        currentIndex = Qt.binding(function() { return Math.max(0, appRow.options.findIndex(option => option.value === appRow.picked)); });
                    }
                }
            }
        }
    }

    // What the picks would do, then the one button; a second press after the sentence installs.
    PentadText {
        objectName: "welcome-apps-plan"
        visible: root.confirming || root.busy
        width: root.width
        color: Theme.tokens.textMuted
        lineHeight: 1.3
        text: Apps.confirmation(root.steps, root.t)
    }
    PentadText {
        objectName: "welcome-apps-result"
        visible: text !== "" && !root.busy
        width: root.width
        color: root.failed ? Theme.tokens.error : Theme.tokens.textMuted
        text: root.result
    }
    Row {
        spacing: Metrics.space2
        visible: !root.steps.empty || root.busy
        PentadButton {
            objectName: "welcome-apps-apply"
            controlHeight: Metrics.controlMedium
            variant: root.confirming ? "primary" : "secondary"
            pending: root.busy
            keepPendingLabel: true
            text: root.busy ? root.t("Installing…") : root.confirming
                ? (root.steps.install.length > 0 ? root.t("Install") : root.t("Set as default"))
                : root.t("Use these apps")
            requestedEnabled: !root.busy && !root.services.safeMode
            onClicked: root.confirming ? root.apply() : root.confirming = true
        }
        PentadButton {
            objectName: "welcome-apps-cancel"
            visible: root.confirming && !root.busy
            controlHeight: Metrics.controlMedium
            restFill: "transparent"; ink: Theme.tokens.textMuted
            text: root.t("Cancel")
            onClicked: root.confirming = false
        }
    }
}
