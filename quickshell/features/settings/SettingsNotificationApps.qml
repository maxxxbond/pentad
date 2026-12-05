pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/notification-focus.mjs" as Focus

// Settings → Notifications → Applications: one row per app that has sent a notification (or has a
// rule), each with Show, Always show (also during games and automatic Do not disturb), Quiet (center
// only, no popup) or Off (dropped). A choice is stored in
// interface.notificationRules through the settings controller, so it is validated and can be undone
// like any other setting.
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var rules: documents.interface && documents.interface.notificationRules ? documents.interface.notificationRules : ({})
    readonly property var history: services.notifications && services.notifications.state ? services.notifications.state.history || [] : []
    readonly property var apps: Focus.knownApps(history, rules)
    readonly property var choices: [
        {
            value: "show",
            label: t("Show")
        },
        {
            value: "through",
            label: t("Always show")
        },
        {
            value: "quiet",
            label: t("Quiet")
        },
        {
            value: "off",
            label: t("Off")
        }
    ]
    readonly property var item: ({
            key: "notificationRules",
            kind: "select",
            document: "interface",
            path: "notificationRules"
        })
    objectName: "settings-panel-notification-apps"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function choose(key, rule) {
        if (!services.settings)
            return;
        services.settings.commit(root.item, Focus.withRule(root.rules, key, rule));
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            visible: root.apps.length === 0
            width: rows.width
            label: root.t("No apps yet")
            helpText: root.t("Apps appear here after they send a notification.")
        }
        Repeater {
            model: root.apps
            delegate: SettingsRow {
                id: appRow
                required property var modelData
                width: rows.width
                label: modelData.name
                helpText: modelData.rule === "quiet" ? root.t("Kept in the notification center without a popup.") : modelData.rule === "off" ? root.t("Notifications from this app are dropped.") : modelData.rule === "through" ? root.t("Shows its popups also during games and other automatic Do not disturb.") : ""
                modified: modelData.rule !== "show"
                PentadComboBox {
                    id: ruleBox
                    objectName: "settings-notification-rule-" + appRow.modelData.key
                    width: ruleBox.parent ? ruleBox.parent.width : 160
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: root.choices
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: Math.max(0, root.choices.findIndex(choice => choice.value === appRow.modelData.rule))
                    accessibleName: root.t("Notifications from {app}", {
                        app: appRow.modelData.name
                    })
                    enabled: !!root.services.settings && !root.services.safeMode
                    onActivated: function (index) {
                        root.choose(appRow.modelData.key, root.choices[index].value);
                        ruleBox.currentIndex = Qt.binding(() => Math.max(0, root.choices.findIndex(choice => choice.value === appRow.modelData.rule)));
                    }
                }
            }
        }
    }
}
