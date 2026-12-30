pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/firewall.mjs" as Rules

// Settings → Network → Firewall (services/Firewall.qml): the switch, which kind of network the current
// connection is (firewalld's home or public zone), the apps let in on it, rules opened by hand and a
// form for one more port. Every change asks for the administrator password in Pentad's own dialog.
// The panel holds the service while it exists, so firewalld is read only with the page open.
Item {
    id: root
    required property var services
    readonly property var firewall: services.firewall || null
    readonly property var status: firewall ? firewall.state : ({
            kind: "unavailable",
            reason: "unavailable"
        })
    readonly property bool running: status.kind === "running"
    // Running, and the rules are readable without a password (see tools/pentad_firewall.py).
    readonly property bool known: running && status.rules !== false
    readonly property bool canWrite: !!firewall && !services.safeMode && pendingRequest === ""
    readonly property var apps: Rules.apps(status)
    readonly property var others: Rules.otherRules(status)
    readonly property int columns: width >= 2 * 360 ? 2 : 1
    property string pendingRequest: ""
    property string pendingKey: ""
    property string failure: ""
    property bool adding: false
    property string protocol: "both"
    objectName: "settings-panel-firewall"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/" + path);
    }
    function run(key, requestId) {
        failure = "";
        pendingKey = key;
        pendingRequest = requestId || "";
    }
    function summary() {
        if (status.kind === "stopped")
            return t("Off");
        if (!running)
            return "";
        if (!known)
            return t("On");
        const count = Rules.allowedCount(status);
        return count === 0 ? t("On · nothing let in") : services.plural(count, "On · {count} app or port let in", "On · {count} apps or ports let in", {
            count: count
        });
    }
    function networkLine() {
        const parts = [status.connection || status.interface || t("No connection")];
        if (Rules.zoneChoice(status) === "" && status.zone)
            parts.push(t("Zone {name}", {
                name: status.zone
            }));
        return parts.join(" · ");
    }

    property var held: null
    Component.onCompleted: {
        held = firewall;
        if (held)
            held.acquire("settings-firewall");
    }
    Component.onDestruction: if (held)
        held.release("settings-firewall")
    Connections {
        target: root.firewall
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingRequest)
                return;
            const key = root.pendingKey;
            root.pendingRequest = "";
            root.pendingKey = "";
            if (!result.ok)
                root.failure = root.t(Rules.errorText(result.reason));
            else if (key === "port-add") {
                root.adding = false;
                portField.text = "";
            }
        }
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    // A row in the card's rhythm: a separator above every row but the first of its column.
    component Line: Item {
        id: line
        property bool first: false
        default property alias content: holder.data
        width: parent ? parent.width : 320
        implicitHeight: holder.childrenRect.height + Metrics.space2
        Rectangle {
            visible: !line.first
            x: Metrics.space4
            width: parent.width - 2 * Metrics.space4
            height: 1
            color: Theme.tokens.outline
        }
        Item {
            id: holder
            x: Metrics.space1
            y: Metrics.space1
            width: parent.width - 2 * Metrics.space1
        }
    }

    Column {
        id: rows
        width: parent.width
        topPadding: Metrics.space1
        bottomPadding: Metrics.space2

        // The switch, or why there is none.
        Line {
            first: true
            PentadListRow {
                objectName: "firewall-protection"
                width: parent.width
                iconSource: root.icon("material/shield-symbolic.svg")
                iconWell: root.running ? Qt.alpha(Theme.tokens.accent, 0.16) : Theme.tokens.surfaceOverlay
                iconColor: root.running ? Theme.tokens.accent : Theme.tokens.textMuted
                title: root.status.kind === "missing" ? root.t("No firewall installed") : root.status.kind === "unavailable" ? root.t("The firewall cannot be read") : root.t("Protection from incoming connections")
                subtitle: root.status.kind === "missing" ? root.t("Install firewalld to choose what may reach this computer") : root.summary()
                onActivated: if (toggle.visible && toggle.requestedEnabled)
                    toggle.toggle()
                PentadToggle {
                    id: toggle
                    objectName: "firewall-running"
                    visible: root.running || root.status.kind === "stopped"
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t("Firewall")
                    checked: root.running
                    pending: root.pendingKey === "running"
                    pendingDescription: root.t("In progress")
                    requestedEnabled: root.canWrite
                    onToggled: {
                        root.run("running", root.firewall.setRunning(checked));
                        checked = Qt.binding(() => root.running);
                    }
                }
            }
        }
        // The kind of network the current connection is.
        Line {
            visible: root.running
            PentadListRow {
                objectName: "firewall-network"
                width: parent.width
                iconSource: root.icon("material/network/lan-symbolic.svg")
                iconWell: Theme.tokens.surfaceOverlay
                title: root.t("This network")
                subtitle: root.networkLine()
                PentadSegmented {
                    objectName: "firewall-zone"
                    implicitHeight: Metrics.controlSmall
                    segmentMinimumWidth: Metrics.space6 * 2
                    accessibleName: root.t("This network")
                    options: [
                        {
                            value: "home",
                            label: root.t("Home")
                        },
                        {
                            value: "public",
                            label: root.t("Public")
                        }
                    ]
                    value: Rules.zoneChoice(root.status)
                    enabled: root.canWrite && root.status.interface !== ""
                    onActivated: value => {
                        if (value !== Rules.zoneChoice(root.status))
                            root.run("zone", root.firewall.setZone(value));
                    }
                }
            }
        }

        // The rules can't be read without a password yet: one password installs a rule that lets
        // this user read them from now on.
        Line {
            visible: root.running && !root.known
            PentadListRow {
                objectName: "firewall-reveal"
                width: parent.width
                iconSource: root.icon("material/tools/key-symbolic.svg")
                iconWell: Theme.tokens.surfaceOverlay
                title: root.t("What is let in")
                subtitle: root.t("Reading the rules needs your password once")
                PentadButton {
                    objectName: "firewall-reveal-button"
                    restFill: Theme.tokens.surfaceOverlay
                    controlHeight: Metrics.controlSmall
                    text: root.t("Show rules")
                    pending: root.pendingKey === "reveal"
                    requestedEnabled: root.canWrite
                    onClicked: root.run("reveal", root.firewall.reveal())
                }
            }
        }

        PentadText {
            visible: root.known && root.apps.length > 0
            x: Metrics.space4
            topPadding: Metrics.space3
            bottomPadding: Metrics.space1
            text: root.t("Let in")
            role: "caption"
            color: Theme.tokens.textMuted
        }
        // Apps, in two columns when the card is wide enough.
        Grid {
            id: appGrid
            visible: root.known
            width: parent.width
            columns: root.columns
            readonly property real cellWidth: width / columns
            Repeater {
                model: root.apps
                delegate: Line {
                    id: appLine
                    required property var modelData
                    required property int index
                    readonly property bool on: Rules.allowed(modelData, root.status)
                    width: appGrid.cellWidth
                    first: index < root.columns
                    PentadListRow {
                        objectName: "firewall-app-" + appLine.modelData.id
                        width: parent.width
                        iconSource: root.icon(appLine.modelData.icon)
                        iconWell: appLine.on ? Qt.alpha(Theme.tokens.accent, 0.16) : Theme.tokens.surfaceOverlay
                        iconColor: appLine.on ? Theme.tokens.accent : Theme.tokens.textMuted
                        title: appLine.modelData.label
                        subtitle: root.t(appLine.modelData.help)
                        onActivated: if (appToggle.requestedEnabled)
                            appToggle.toggle()
                        PentadToggle {
                            id: appToggle
                            objectName: "firewall-app-toggle-" + appLine.modelData.id
                            implicitHeight: Metrics.controlSmall
                            accessibleName: appLine.modelData.label
                            checked: appLine.on
                            pending: root.pendingKey === "app:" + appLine.modelData.id
                            pendingDescription: root.t("In progress")
                            requestedEnabled: root.canWrite
                            onToggled: {
                                root.run("app:" + appLine.modelData.id, root.firewall.setApp(appLine.modelData.id, checked));
                                checked = Qt.binding(() => appLine.on);
                            }
                        }
                    }
                }
            }
        }
        // Rules someone opened by hand: services Pentad has no row for, and ports.
        Repeater {
            model: root.known ? root.others : []
            delegate: Line {
                id: ruleLine
                required property var modelData
                PentadListRow {
                    objectName: "firewall-rule-" + ruleLine.modelData.value
                    width: parent.width
                    iconSource: root.icon(ruleLine.modelData.kind === "port" ? "material/tools/tag-symbolic.svg" : "material/network/lan-symbolic.svg")
                    iconWell: Theme.tokens.surfaceOverlay
                    title: ruleLine.modelData.kind === "port" ? root.t("Port {port}", {
                        port: ruleLine.modelData.value.replace("/", " · ").toUpperCase()
                    }) : ruleLine.modelData.value
                    subtitle: ruleLine.modelData.kind === "port" ? root.t("Opened by hand") : root.t("Service opened by hand")
                    PentadButton {
                        objectName: "firewall-rule-remove-" + ruleLine.modelData.value
                        variant: "quiet"
                        text: root.t("Remove")
                        controlHeight: Metrics.controlSmall
                        pending: root.pendingKey === "rule:" + ruleLine.modelData.value
                        requestedEnabled: root.canWrite
                        onClicked: root.run("rule:" + ruleLine.modelData.value, ruleLine.modelData.kind === "port" ? root.firewall.setPorts([ruleLine.modelData.value], false) : root.firewall.setService(ruleLine.modelData.value, false))
                    }
                }
            }
        }
        // One more port.
        Item {
            visible: root.known
            width: parent.width
            implicitHeight: addRow.height + 2 * Metrics.space3
            Flow {
                id: addRow
                // Keep the action pair together. A long protocol label gets its own line.
                readonly property real portWidth: 160
                readonly property bool splitInputs: portWidth + spacing + protocols.implicitWidth > width
                width: Math.max(0, parent.width - 2 * x)
                x: Metrics.space4
                y: Metrics.space3
                spacing: Metrics.space2
                PentadButton {
                    objectName: "firewall-add-port"
                    visible: !root.adding
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    leadingIcon: root.icon("material/controls/add-symbolic.svg")
                    text: root.t("Let in a port")
                    requestedEnabled: root.canWrite
                    onClicked: {
                        root.adding = true;
                        root.failure = "";
                        portField.forceActiveFocus();
                    }
                }
                PentadTextField {
                    id: portField
                    objectName: "firewall-port-field"
                    visible: root.adding
                    capsule: Metrics.settingsFieldCapsule
                    width: addRow.splitInputs ? addRow.width : addRow.portWidth
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    placeholderText: root.t("Port or range")
                    accessibleName: root.t("Port or range")
                    inputMethodHints: Qt.ImhPreferNumbers
                    onAccepted: addButton.clicked()
                    Keys.onEscapePressed: root.adding = false
                }
                PentadSegmented {
                    id: protocols
                    objectName: "firewall-port-protocol"
                    width: addRow.splitInputs ? addRow.width : implicitWidth
                    visible: root.adding
                    implicitHeight: Metrics.controlSmall
                    segmentMinimumWidth: Metrics.space6 * 2
                    accessibleName: root.t("Protocol")
                    options: [
                        {
                            value: "both",
                            label: root.t("TCP and UDP")
                        },
                        {
                            value: "tcp",
                            label: "TCP"
                        },
                        {
                            value: "udp",
                            label: "UDP"
                        }
                    ]
                    value: root.protocol
                    onActivated: value => root.protocol = value
                }
                Flow {
                    visible: root.adding
                    width: Math.min(addRow.width, addButton.implicitWidth + spacing + cancelButton.implicitWidth)
                    spacing: Metrics.space2
                    PentadButton {
                        id: addButton
                        objectName: "firewall-port-confirm"
                        variant: "primary"
                        width: Math.min(implicitWidth, addRow.width)
                        controlHeight: Metrics.controlSmall
                        text: root.t("Let in")
                        pending: root.pendingKey === "port-add"
                        requestedEnabled: root.canWrite && Rules.parsePort(portField.text, root.protocol) !== null
                        onClicked: {
                            const ports = Rules.parsePort(portField.text, root.protocol);
                            if (ports)
                                root.run("port-add", root.firewall.setPorts(ports, true));
                            else
                                root.failure = root.t(Rules.errorText("invalid-port"));
                        }
                    }
                    PentadButton {
                        id: cancelButton
                        objectName: "firewall-port-cancel"
                        variant: "quiet"
                        width: Math.min(implicitWidth, addRow.width)
                        controlHeight: Metrics.controlSmall
                        text: root.t("Cancel")
                        onClicked: root.adding = false
                    }
                }
            }
        }
        PentadText {
            objectName: "firewall-error"
            visible: root.failure !== ""
            x: Metrics.space4
            width: parent.width - 2 * Metrics.space4
            bottomPadding: Metrics.space2
            text: root.failure
            role: "caption"
            color: Theme.tokens.error
        }
    }
}
