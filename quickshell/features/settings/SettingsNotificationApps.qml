pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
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

    // What each rule does, in a few words under the app's name.
    function statusText(rule) {
        return rule === "through" ? t("Always shows") : rule === "quiet" ? t("Center only") : rule === "off" ? t("Off") : t("Shows popups");
    }
    function statusIcon(rule) {
        const path = rule === "through" ? "material/activity/notifications-active" : rule === "quiet" ? "material/visibility-off"
            : rule === "off" ? "material/notifications-off" : "material/notifications/notifications";
        return Qt.resolvedUrl("../../assets/icons/" + path + "-symbolic.svg");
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
        // One face per app: its icon, its name and what its notifications do. Press a face to change it.
        Item {
            visible: root.apps.length > 0
            width: rows.width
            height: faces.implicitHeight + 2 * Metrics.space3
            Flow {
                id: faces
                readonly property int columns: Math.max(1, Math.floor((width + spacing) / (Metrics.space6 * 6 + spacing)))
                readonly property real faceWidth: (width - spacing * (columns - 1)) / columns
                x: Metrics.space5
                y: Metrics.space3
                width: parent.width - 2 * Metrics.space5
                spacing: Metrics.space2
                layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                Repeater {
                    model: root.apps
                    delegate: Control {
                        id: face
                        required property var modelData
                        readonly property string rule: modelData.rule
                        readonly property real disc: Metrics.space6 + Metrics.space2
                        objectName: "settings-notification-rule-" + modelData.key
                        width: faces.faceWidth
                        height: disc + 2 * Metrics.space2
                        activeFocusOnTab: true
                        enabled: !!root.services.settings && !root.services.safeMode
                        Accessible.role: Accessible.ButtonMenu
                        Accessible.name: root.t("Notifications from {app}", { app: modelData.name })
                        Accessible.description: root.statusText(rule)
                        Accessible.onPressAction: openMenu()
                        function openMenu() { menu.openFor(face); }
                        function click() { openMenu(); }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                face.openMenu();
                                event.accepted = true;
                            }
                        }
                        ContinuousSurface {
                            anchors.fill: parent
                            // Concentric with the icon disc: its radius plus the padding round it.
                            extent: face.disc / 2 + Metrics.space2
                            fill: faceHover.hovered || menu.visible ? Theme.tokens.layerHover : Theme.tokens.layerWash
                            edge: face.visualFocus ? Theme.tokens.accent : "transparent"
                            edgeWidth: Metrics.focusRing
                        }
                        Rectangle {
                            id: well
                            x: LayoutMirroring.enabled ? parent.width - width - Metrics.space2 : Metrics.space2
                            y: Metrics.space2
                            width: face.disc
                            height: width
                            radius: width / 2
                            color: Theme.tokens.surfaceOverlay
                            opacity: face.rule === "off" ? 0.5 : 1
                            PentadText {
                                anchors.centerIn: parent
                                visible: !appIcon.visible
                                text: String(face.modelData.name || "?").charAt(0).toUpperCase()
                                textFormat: Text.PlainText
                                role: "section"
                                font.weight: Font.Medium
                                color: Theme.tokens.textMuted
                            }
                            SettingsAppIcon {
                                id: appIcon
                                anchors.centerIn: parent
                                width: Math.round(parent.width * 0.62)
                                height: width
                                icon: face.modelData.icon
                            }
                        }
                        Column {
                            x: LayoutMirroring.enabled ? 0 : well.x + well.width + Metrics.space2
                            width: parent.width - well.width - 3 * Metrics.space2 - chevron.width
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0
                            PentadText {
                                width: parent.width
                                text: face.modelData.name
                                textFormat: Text.PlainText
                                color: face.rule === "off" ? Theme.tokens.textMuted : Theme.tokens.text
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignLeft
                            }
                            Row {
                                spacing: Metrics.space1
                                PentadIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: root.statusIcon(face.rule)
                                    pixelSize: Metrics.panelIcon - Metrics.space1
                                    color: face.rule === "through" ? Theme.tokens.accent : Theme.tokens.textMuted
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.statusText(face.rule)
                                    textFormat: Text.PlainText
                                    role: "caption"
                                    color: Theme.tokens.textMuted
                                }
                            }
                        }
                        PentadChevron {
                            id: chevron
                            anchors.right: parent.right
                            anchors.rightMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        HoverHandler { id: faceHover; enabled: face.enabled; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: face.enabled; onTapped: { face.forceActiveFocus(); face.openMenu(); } }
                        PentadMenu {
                            id: menu
                            entries: root.choices.map(function(choice) {
                                return { text: choice.label, value: choice.value, checkable: true, checked: choice.value === face.rule };
                            })
                            onActivated: function(entry) { root.choose(face.modelData.key, entry.value); }
                        }
                    }
                }
            }
        }
    }
}
