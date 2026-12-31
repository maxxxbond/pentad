pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/settings-system.mjs" as SystemText

// System panels on a settings page (`control: 'panel'`): date and time, default applications and
// about. They ask services.systemSettings for fresh data when created and do nothing afterwards.
Item {
    id: root
    required property var services
    required property string panel
    readonly property var system: services.systemSettings || null
    property string pendingRequest: ""
    property string pendingKey: ""
    property string failure: ""
    property string failureKey: ""
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    function t(source, args) { return services.text(source, args); }
    // Runs one write and remembers which row asked, so that row shows its progress and error.
    function run(key, requestId) {
        failure = "";
        failureKey = key;
        pendingKey = key;
        pendingRequest = requestId || "";
    }
    Connections {
        target: root.system
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingRequest) return;
            root.pendingRequest = "";
            root.pendingKey = "";
            root.failure = result.ok ? "" : SystemText.systemError(result.reason, root.t);
        }
    }

    Loader {
        id: loader
        width: root.width
        sourceComponent: root.panel === "datetime" ? datetimePanel
            : root.panel === "default-apps" ? appsPanel
            : root.panel === "about" ? aboutPanel : null
    }

    component ValueRow: SettingsRow {
        id: valueRow
        property string value: ""
        width: parent ? parent.width : 320
        PentadText {
            width: parent ? parent.width : 160
            text: valueRow.value !== "" ? valueRow.value : root.t("Unknown")
            color: valueRow.value !== "" ? Theme.tokens.text : Theme.tokens.textMuted
            wrapMode: Text.Wrap
        }
    }

    Component {
        id: datetimePanel
        SettingsRowCard {
            id: timeCard
            objectName: "settings-panel-datetime"
            readonly property var time: root.system ? root.system.time : null
            readonly property bool canSet: !!time && time.canSet === true && !root.services.safeMode
            readonly property var zones: SystemText.timezoneOptions(root.system ? root.system.timezones : [], time ? time.timezone : "")
            readonly property int zoneIndex: zones.findIndex(function(zone) { return !!time && zone.value === time.timezone; })
            Component.onCompleted: if (root.system) { root.system.refreshTime(); root.system.loadTimezones(); }

            SettingsRow {
                width: timeCard.width
                label: root.t("Time zone")
                pending: root.pendingKey === "timezone"
                error: root.failure !== "" && root.failureKey === "timezone"
                errorText: error ? root.failure : ""
                PentadComboBox {
                    objectName: "settings-timezone"
                    width: parent ? parent.width : 240
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: timeCard.zones
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: timeCard.zoneIndex
                    displayText: currentIndex >= 0 ? currentText : root.t("Unknown")
                    accessibleName: root.t("Time zone")
                    enabled: timeCard.canSet && root.pendingRequest === "" && timeCard.zones.length > 0
                    onActivated: function(index) {
                        root.run("timezone", root.system.setTimezone(timeCard.zones[index].value));
                        // The box shows the confirmed zone until the system reports the change.
                        currentIndex = Qt.binding(function() { return timeCard.zoneIndex; });
                    }
                }
            }
            SettingsRow {
                width: timeCard.width
                label: root.t("Automatic time")
                helpText: root.t("Keeps the clock in sync with network time servers (NTP). Changing it may ask for a password.")
                infoAccessibleName: root.t("About this setting")
                pending: root.pendingKey === "ntp"
                error: root.failure !== "" && root.failureKey === "ntp"
                errorText: error ? root.failure : ""
                PentadToggle {
                    objectName: "settings-ntp"
                    anchors.right: parent ? parent.right : undefined
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t("Automatic time")
                    checked: !!timeCard.time && timeCard.time.ntp === true
                    pending: root.pendingKey === "ntp"
                    pendingDescription: root.t("In progress")
                    requestedEnabled: timeCard.canSet && !!timeCard.time && timeCard.time.canNtp === true && root.pendingRequest === ""
                    onToggled: {
                        root.run("ntp", root.system.setNtp(checked));
                        checked = Qt.binding(function() { return !!timeCard.time && timeCard.time.ntp === true; });
                    }
                }
            }
        }
    }

    Component {
        id: appsPanel
        SettingsRowCard {
            id: appsCard
            objectName: "settings-panel-default-apps"
            readonly property var reply: root.system ? root.system.defaultApps : null
            readonly property var categories: reply && reply.ok && Array.isArray(reply.categories) ? reply.categories : []
            Component.onCompleted: if (root.system) root.system.refreshDefaultApps()
            // Every box on this card takes one width, the one its longest app name needs, so the
            // boxes line up on the trailing edge and each list opens exactly under its box. The
            // list's rows need more room than the box (row padding and the check mark), and 180
            // is the narrowest list PentadComboBox opens.
            readonly property real boxWidth: {
                let widest = Math.max(appMetrics.advanceWidth(root.t("No apps")), appMetrics.advanceWidth(root.t("Not set")));
                for (let i = 0; i < categories.length; i++) {
                    const options = SystemText.appOptions(categories[i]);
                    for (let j = 0; j < options.length; j++)
                        widest = Math.max(widest, appMetrics.advanceWidth(options[j].label));
                }
                // List padding, row padding, the gap before the check, the 24 px check, some spare.
                const rowChrome = 2 * Metrics.space1 + 2 * Metrics.space3 + Metrics.space2 + 24 + Metrics.space2;
                return Math.max(180, Math.ceil(widest) + rowChrome);
            }
            FontMetrics {
                id: appMetrics
                font.family: Theme.tokens.fontFamily
                font.pixelSize: Metrics.textBody
                font.weight: Font.Medium
            }

            ValueRow {
                visible: appsCard.categories.length === 0
                label: root.t("Apps")
                value: !appsCard.reply ? root.t("Loading…") : SystemText.systemError(appsCard.reply.reason, root.t)
            }
            Repeater {
                model: appsCard.categories
                delegate: SettingsRow {
                    id: appRow
                    required property int index
                    // Read from the JS array: a model role would turn nested lists into Qt lists.
                    readonly property var modelData: appsCard.categories[index]
                    readonly property var options: SystemText.appOptions(modelData)
                    readonly property int selected: options.findIndex(function(option) { return option.value === modelData.current; })
                    width: appsCard.width
                    label: SystemText.categoryLabel(modelData.category, root.t)
                    pending: root.pendingKey === modelData.category
                    error: root.failure !== "" && root.failureKey === modelData.category
                    errorText: error ? root.failure : ""
                    PentadComboBox {
                        objectName: "settings-default-app-" + appRow.modelData.category
                        width: parent ? parent.width : 240
                        implicitWidth: appsCard.boxWidth
                        implicitHeight: Metrics.controlSmall
                        fill: Theme.tokens.surfaceOverlay
                        model: appRow.options
                        textRole: "label"
                        valueRole: "value"
                        currentIndex: appRow.selected
                        displayText: appRow.options.length === 0 ? root.t("No apps")
                            : currentIndex >= 0 ? currentText : root.t("Not set")
                        accessibleName: appRow.label
                        enabled: appRow.options.length > 0 && root.pendingRequest === "" && !root.services.safeMode
                        onActivated: function(index) {
                            root.run(appRow.modelData.category,
                                root.system.setDefaultApp(appRow.modelData.category, appRow.options[index].value));
                        currentIndex = Qt.binding(function() { return appRow.selected; });
                    }
                    }
                }
            }
        }
    }

    Component {
        id: aboutPanel
        SettingsRowCard {
            id: aboutCard
            objectName: "settings-panel-about"
            readonly property var info: root.system ? root.system.about : null
            property bool previewOpen: false
            Component.onCompleted: if (root.system) root.system.refreshAbout()
            ValueRow {
                objectName: "settings-about-version"
                label: root.t("Pentad")
                value: aboutCard.info?.pentadVersion || ""
            }
            ValueRow {
                objectName: "settings-about-hostname"
                label: root.t("Device name")
                value: aboutCard.info ? aboutCard.info.hostname : ""
            }
            ValueRow {
                label: root.t("System")
                value: aboutCard.info ? aboutCard.info.os : ""
            }
            ValueRow {
                label: root.t("Kernel")
                value: aboutCard.info ? aboutCard.info.kernel : ""
            }
            ValueRow {
                label: root.t("Processor")
                value: aboutCard.info ? aboutCard.info.cpu : ""
            }
            ValueRow {
                label: root.t("Memory")
                value: aboutCard.info && aboutCard.info.memory ? SystemText.formatMemory(aboutCard.info.memory, root.t) : ""
            }
            ValueRow {
                label: root.t("Session")
                value: aboutCard.info ? aboutCard.info.desktop : ""
            }
            ValueRow {
                label: root.t("Uptime")
                value: aboutCard.info && aboutCard.info.uptime !== null ? SystemText.formatUptime(aboutCard.info.uptime, root.t) : ""
            }
            SettingsRow {
                width: aboutCard.width
                label: root.t("Share system details")
                PentadButton {
                    controlHeight: Metrics.controlSmall
                    text: aboutCard.previewOpen ? root.t("Hide details") : root.t("Preview")
                    requestedEnabled: !!aboutCard.info
                    onClicked: aboutCard.previewOpen = !aboutCard.previewOpen
                }
            }
            SettingsRow {
                width: aboutCard.width
                visible: aboutCard.previewOpen && !!aboutCard.info
                wideControl: true
                Column {
                    width: parent ? parent.width : 0
                    spacing: Metrics.space2
                    TextEdit {
                        id: report
                        objectName: "settings-about-preview"
                        width: parent.width
                        color: Theme.tokens.text
                        font.family: Theme.tokens.fontFamily
                        font.pixelSize: Metrics.textBody
                        readOnly: true
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        text: visible ? SystemText.aboutSummary(aboutCard.info, root.t) : ""
                    }
                    PentadButton {
                        text: root.t("Copy")
                        controlHeight: Metrics.controlSmall
                        requestedEnabled: !root.services.preview && !root.services.safeMode && report.length > 0
                        onClicked: {
                            report.selectAll();
                            report.copy();
                            report.deselect();
                        }
                    }
                }
            }
        }
    }
}
