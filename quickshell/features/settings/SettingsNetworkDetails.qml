pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/network-settings.mjs" as Net

// The details of one saved connection, opened under its row on the Network page: the live
// addresses, then what can be changed (auto-connect, password, metered, IPv4, DNS, IPv6, MAC) and
// "Forget". Simple choices save at once; typed addresses wait for "Apply".
ContinuousSurface {
    id: root
    required property var services
    required property string uuid
    // ethernet, usb, wifi, hotspot, bluetooth, mobile or vpn.
    required property string kind
    // The live device of this connection from the status reply, or null when it is down.
    property var device: null
    readonly property var net: services.networkSettings
    readonly property var info: net && net.details ? net.details[uuid] || null : null
    readonly property bool loaded: !!info && info.ok === true
    readonly property bool canWrite: loaded && !services.safeMode && pendingRequest === ""
    // The Settings Wi-Fi and other connection types keep their own existing action flows.
    readonly property bool explicitForget: kind === "ethernet" || kind === "vpn"
    readonly property bool canConfirmForget: explicitForget && canWrite && !services.preview
    readonly property bool hasMac: kind === "ethernet" || kind === "usb" || kind === "wifi"
    readonly property bool hasIp: kind !== "hotspot"
    property string pendingRequest: ""
    property string pendingKey: ""
    property string failure: ""
    property string failureKey: ""
    property string secret: ""
    property string secretRequest: ""
    // "manual"/"custom" while the user fills in the fields, before anything is saved.
    property string ipv4Draft: ""
    property string ipv6Draft: ""
    property string dnsDraft: ""
    // The profile is gone; the row that opened these details should close them.
    signal forgotten()
    implicitHeight: column.implicitHeight
    fill: Theme.tokens.surfaceOverlay
    extent: Metrics.radiusSmall

    function t(source, args) { return services.text(source, args); }
    function askToForget() {
        if (!canConfirmForget || uuid === "" || forgetDialog.visible)
            return;
        forgetDialog.targetUuid = uuid;
        forgetDialog.keyboardAction = forgetTrigger.visualFocus;
        forgetDialog.open();
    }
    function confirmForget() {
        if (!canConfirmForget || !forgetDialog.opened || forgetDialog.targetUuid !== uuid)
            return;
        const target = forgetDialog.targetUuid;
        forgetDialog.targetUuid = "";
        forgetDialog.close();
        run("forget", net.forget(target));
    }
    function closeForgetDialog() {
        if (forgetDialog && forgetDialog.visible)
            forgetDialog.close();
    }

    onUuidChanged: closeForgetDialog()
    onKindChanged: closeForgetDialog()
    onCanConfirmForgetChanged: if (!canConfirmForget) closeForgetDialog()
    onVisibleChanged: if (!visible) closeForgetDialog()

    function run(key, requestId) {
        failure = "";
        failureKey = key;
        pendingKey = key;
        pendingRequest = requestId || "";
    }
    function fail(key, reason, value) {
        failureKey = key;
        failure = Net.errorText(reason, t) + (value ? " (" + value + ")" : "");
    }
    function save(key, settings) { run(key, net.update(uuid, settings)); }
    function savedMethod(family) { return loaded && info[family] ? info[family].method : "auto"; }
    function savedList(family, field) {
        return loaded && info[family] ? Net.listOf(info[family][field]) : [];
    }
    function optionIndex(options, value) {
        return options.findIndex(function(option) { return option.value === value; });
    }
    function chooseMethod(family, value) {
        if (value === "manual") {
            if (family === "ipv4") ipv4Draft = "manual"; else ipv6Draft = "manual";
            return;
        }
        if (family === "ipv4") ipv4Draft = ""; else ipv6Draft = "";
        const settings = {};
        settings[family] = Net.ipSettings(family, { method: value }).value;
        save(family, settings);
    }
    function applyAddresses(family, addresses, gateway) {
        const parsed = Net.ipSettings(family, { method: "manual", addresses: addresses, gateway: gateway });
        if (!parsed.ok) { fail(family, parsed.error, parsed.value); return; }
        const settings = {};
        settings[family] = parsed.value;
        save(family, settings);
    }
    function applyDns(choice, text) {
        const parsed = Net.dnsSettings(choice, text);
        if (!parsed.ok) { fail("dns", parsed.error, parsed.value); return; }
        save("dns", { ipv4: parsed.ipv4, ipv6: parsed.ipv6 });
    }

    Component.onCompleted: if (net) net.loadDetails(uuid)
    Connections {
        target: root.net
        function onCommandFinished(requestId, result) {
            if (requestId === root.secretRequest) {
                root.secretRequest = "";
                if (result.ok && result.secret) root.secret = String(result.secret);
                // An empty answer means a keyring holds the key, out of NetworkManager's reach.
                else root.fail("secret", result.ok ? "secret-keyring" : result.reason);
                return;
            }
            if (requestId !== root.pendingRequest) return;
            const key = root.pendingKey;
            root.pendingRequest = "";
            root.pendingKey = "";
            if (!result.ok) {
                root.fail(key, result.reason, result.message);
                // Unchanged hold-to-remove actions can be retried after a failure.
                if (key === "forget" && !root.explicitForget) forgetButton.reset();
                return;
            }
            if (key === "forget") root.forgotten();
            if (key === "ipv4") root.ipv4Draft = "";
            if (key === "ipv6") root.ipv6Draft = "";
            if (key === "dns") root.dnsDraft = "";
        }
    }

    component Fact: SettingsRow {
        id: fact
        property string value: ""
        visible: value !== ""
        width: parent ? parent.width : 320
        PentadText {
            width: parent ? parent.width : 160
            text: fact.value
            color: Theme.tokens.textMuted
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideMiddle
            wrapMode: Text.NoWrap
            font.features: { "tnum": 1 }
        }
    }

    // IPv4 and IPv6 share one shape: a method menu, then address and router fields for "Manual".
    component AddressRows: Column {
        id: addressRows
        required property string family
        readonly property string draft: family === "ipv4" ? root.ipv4Draft : root.ipv6Draft
        readonly property string method: draft !== "" ? draft : root.savedMethod(family)
        readonly property var options: family === "ipv4" ? Net.ipv4MethodOptions(root.t) : Net.ipv6MethodOptions(root.t)
        function seed() {
            const saved = root.savedList(family, "addresses");
            addressField.text = saved.length > 0 ? saved.join(", ") : liveAddresses;
            gatewayField.text = root.loaded && root.info[family] && root.info[family].gateway ? root.info[family].gateway
                : root.device ? root.device[family === "ipv4" ? "gateway4" : "gateway6"] || "" : "";
        }
        onMethodChanged: if (method === "manual") seed()
        Component.onCompleted: seed()
        Connections {
            target: root
            function onLoadedChanged() { if (root.loaded) addressRows.seed(); }
        }
        readonly property string liveAddresses: root.device ? Net.joinAddresses(root.device[family]) : ""
        visible: root.loaded && root.hasIp
        width: parent ? parent.width : 320
        // Its rows lie on the details card; the 1 px spacer keeps a separator above the first one.
        objectName: "settings-section-fields"
        Item { width: 1; height: 1 }
        SettingsRow {
            width: addressRows.width
            label: addressRows.family === "ipv4" ? root.t("Configure IPv4") : root.t("Configure IPv6")
            pending: root.pendingKey === addressRows.family
            error: root.failure !== "" && root.failureKey === addressRows.family
            errorText: error ? root.failure : ""
            PentadComboBox {
                objectName: "network-details-" + addressRows.family + "-method"
                width: parent ? parent.width : 220
                fill: Theme.tokens.surfaceRaised
                model: addressRows.options
                textRole: "label"
                valueRole: "value"
                currentIndex: root.optionIndex(addressRows.options, addressRows.method)
                accessibleName: addressRows.family.toUpperCase()
                enabled: root.canWrite
                onActivated: function(index) {
                    root.chooseMethod(addressRows.family, addressRows.options[index].value);
                    currentIndex = Qt.binding(function() { return root.optionIndex(addressRows.options, addressRows.method); });
                }
            }
        }
        SettingsRow {
            visible: addressRows.method === "manual"
            width: addressRows.width
            label: root.t("Address")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: addressField
                objectName: "network-details-" + addressRows.family + "-addresses"
                width: parent ? parent.width : 220
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceRaised
                placeholderText: addressRows.family === "ipv4" ? "192.168.1.20/24" : "2001:db8::20/64"
                accessibleName: root.t("Address")
                enabled: root.canWrite
                onAccepted: applyButton.clicked()
            }
        }
        SettingsRow {
            visible: addressRows.method === "manual"
            width: addressRows.width
            label: root.t("Router")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: gatewayField
                objectName: "network-details-" + addressRows.family + "-gateway"
                width: parent ? parent.width : 220
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceRaised
                placeholderText: addressRows.family === "ipv4" ? "192.168.1.1" : "fe80::1"
                accessibleName: root.t("Router")
                enabled: root.canWrite
                onAccepted: applyButton.clicked()
            }
        }
        SettingsRow {
            visible: addressRows.method === "manual"
            width: addressRows.width
            PentadButton {
                id: applyButton
                objectName: "network-details-" + addressRows.family + "-apply"
                anchors.right: parent ? parent.right : undefined
                variant: "primary"
                text: root.t("Apply")
                requestedEnabled: root.canWrite
                onClicked: root.applyAddresses(addressRows.family, addressField.text, gatewayField.text)
            }
        }
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width

        SettingsRow {
            visible: !root.loaded
            width: column.width
            label: !root.info ? root.t("Loading…") : Net.errorText(root.info.reason, root.t, root.info.message)
        }

        // What the link has right now, from the device that carries it.
        Fact {
            label: "IPv4"
            value: root.device ? Net.joinAddresses(root.device.ipv4) : ""
        }
        Fact {
            label: root.t("Router")
            value: root.device ? root.device.gateway4 || "" : ""
        }
        Fact {
            label: "DNS"
            value: root.device ? Net.joinAddresses(root.device.dns) : ""
        }
        Fact {
            label: "IPv6"
            value: root.device ? Net.joinAddresses(root.device.ipv6) : ""
        }
        Fact {
            label: root.t("MAC address")
            value: root.device && root.kind !== "vpn" ? root.device.hwaddr || "" : ""
        }

        SettingsRow {
            visible: root.loaded && root.kind !== "hotspot"
            width: column.width
            label: root.t("Connect automatically")
            pending: root.pendingKey === "autoconnect"
            error: root.failure !== "" && root.failureKey === "autoconnect"
            errorText: error ? root.failure : ""
            PentadToggle {
                objectName: "network-details-autoconnect"
                implicitHeight: Metrics.controlSmall
                accessibleName: root.t("Connect automatically")
                checked: root.loaded && root.info.autoconnect === true
                requestedEnabled: root.canWrite
                onToggled: {
                    root.save("autoconnect", { autoconnect: checked });
                    checked = Qt.binding(function() { return root.loaded && root.info.autoconnect === true; });
                }
            }
        }

        SettingsRow {
            visible: root.loaded && root.info.hasSecret === true
            width: column.width
            label: root.t("Password")
            error: root.failure !== "" && root.failureKey === "secret"
            errorText: error ? root.failure : ""
            Row {
                spacing: Metrics.space2
                layoutDirection: Qt.RightToLeft
                width: parent ? parent.width : 200
                PentadButton {
                    objectName: "network-details-reveal"
                    visible: root.info.secretInKeyring !== true
                    iconSource: Qt.resolvedUrl("../../assets/icons/" + (root.secret !== ""
                        ? "material/network/visibility-off-symbolic.svg" : "material/network/visibility-symbolic.svg"))
                    accessibleName: root.secret !== "" ? root.t("Hide password") : root.t("Show password")
                    controlHeight: Metrics.controlSmall
                    pending: root.secretRequest !== ""
                    requestedEnabled: root.secretRequest === ""
                    onClicked: {
                        if (root.secret !== "") { root.secret = ""; return; }
                        root.failure = "";
                        root.secretRequest = root.net.revealSecret(root.uuid);
                    }
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - Metrics.controlSmall - Metrics.space2)
                    horizontalAlignment: Text.AlignRight
                    text: root.secret !== "" ? root.secret
                        : root.info.secretInKeyring === true ? root.t("In your keyring") : "••••••••"
                    color: root.secret !== "" ? Theme.tokens.text : Theme.tokens.textMuted
                    elide: Text.ElideMiddle
                    wrapMode: Text.NoWrap
                }
            }
        }

        SettingsRow {
            visible: root.loaded && root.kind !== "vpn" && root.kind !== "hotspot"
            width: column.width
            label: root.t("Metered connection")
            helpText: root.t("On a metered connection apps save data: updates and sync wait for an unmetered network. Auto trusts what the network reports.")
            infoAccessibleName: root.t("About this setting")
            pending: root.pendingKey === "metered"
            error: root.failure !== "" && root.failureKey === "metered"
            errorText: error ? root.failure : ""
            PentadSegmented {
                objectName: "network-details-metered"
                width: parent ? parent.width : 200
                options: Net.meteredOptions(root.t)
                value: root.loaded ? root.info.metered : "unknown"
                accessibleName: root.t("Metered connection")
                enabled: root.canWrite
                onActivated: function(value) { root.save("metered", { metered: value }); }
            }
        }

        AddressRows { family: "ipv4" }

        Column {
            id: dnsRows
            readonly property var options: Net.dnsOptions(root.t)
            readonly property string choice: root.dnsDraft !== "" ? root.dnsDraft : root.loaded ? Net.dnsChoice(root.info) : "auto"
            visible: root.loaded && root.hasIp
            width: column.width
            objectName: "settings-section-fields"
            Item { width: 1; height: 1 }
            SettingsRow {
                width: dnsRows.width
                label: root.t("DNS servers")
                helpText: root.t("Automatic uses the servers your router or provider gives. Public servers can be faster or filter ads.")
                infoAccessibleName: root.t("About this setting")
                pending: root.pendingKey === "dns"
                error: root.failure !== "" && root.failureKey === "dns"
                errorText: error ? root.failure : ""
                PentadComboBox {
                    objectName: "network-details-dns"
                    width: parent ? parent.width : 220
                    fill: Theme.tokens.surfaceRaised
                    model: dnsRows.options
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: root.optionIndex(dnsRows.options, dnsRows.choice)
                    accessibleName: "DNS"
                    enabled: root.canWrite
                    onActivated: function(index) {
                        const value = dnsRows.options[index].value;
                        if (value === "custom") root.dnsDraft = "custom";
                        else { root.dnsDraft = ""; root.applyDns(value, ""); }
                        currentIndex = Qt.binding(function() { return root.optionIndex(dnsRows.options, dnsRows.choice); });
                    }
                }
            }
            SettingsRow {
                visible: dnsRows.choice === "custom"
                width: dnsRows.width
                label: root.t("Servers")
                Column {
                    width: parent ? parent.width : 220
                    spacing: Metrics.space2
                    PentadTextField {
                        capsule: Metrics.settingsFieldCapsule
                        id: dnsField
                        objectName: "network-details-dns-servers"
                        width: parent.width
                        implicitHeight: Metrics.controlSmall
                        fill: Theme.tokens.surfaceRaised
                        placeholderText: "192.168.1.2, 2001:db8::2"
                        function seed() { text = root.savedList("ipv4", "dns").concat(root.savedList("ipv6", "dns")).join(", "); }
                        Component.onCompleted: seed()
                        Connections {
                            target: root
                            function onLoadedChanged() { if (root.loaded) dnsField.seed(); }
                            function onDnsDraftChanged() { if (root.dnsDraft === "custom") dnsField.seed(); }
                        }
                        accessibleName: root.t("DNS servers")
                        enabled: root.canWrite
                        onAccepted: root.applyDns("custom", text)
                    }
                    PentadButton {
                        objectName: "network-details-dns-apply"
                        anchors.right: parent.right
                        variant: "primary"
                        text: root.t("Apply")
                        requestedEnabled: root.canWrite
                        onClicked: root.applyDns("custom", dnsField.text)
                    }
                }
            }
        }

        AddressRows { family: "ipv6" }

        SettingsRow {
            visible: root.loaded && root.hasMac
            width: column.width
            label: root.t("MAC address")
            helpText: root.t("A private address keeps networks from tracking this device. Use the hardware one if the router only lets in known devices.")
            infoAccessibleName: root.t("About this setting")
            pending: root.pendingKey === "mac"
            error: root.failure !== "" && root.failureKey === "mac"
            errorText: error ? root.failure : ""
            PentadComboBox {
                id: macBox
                readonly property var options: Net.macChoices(root.info, root.t)
                objectName: "network-details-mac"
                width: parent ? parent.width : 220
                fill: Theme.tokens.surfaceRaised
                model: options
                textRole: "label"
                valueRole: "value"
                currentIndex: root.optionIndex(options, root.loaded ? root.info.mac : "")
                accessibleName: root.t("MAC address")
                enabled: root.canWrite
                onActivated: function(index) {
                    root.save("mac", { mac: macBox.options[index].value });
                    currentIndex = Qt.binding(function() { return root.optionIndex(macBox.options, root.loaded ? root.info.mac : ""); });
                }
            }
        }

        SettingsRow {
            visible: root.loaded
            width: column.width
            pending: root.pendingKey === "forget"
            error: root.failure !== "" && root.failureKey === "forget"
            errorText: error ? root.failure : ""
            PentadHoldButton {
                id: forgetButton
                objectName: root.explicitForget ? "" : "network-details-forget"
                visible: !root.explicitForget
                width: parent ? parent.width : 200
                destructive: true
                text: root.kind === "wifi" ? root.t("Forget this network") : root.t("Remove connection")
                hintText: root.t("Press and hold")
                iconSource: Qt.resolvedUrl("../../assets/icons/material/network/delete-symbolic.svg")
                enabled: root.canWrite
                onConfirmed: root.run("forget", root.net.forget(root.uuid))
            }
            PentadButton {
                id: forgetTrigger
                objectName: "network-details-forget"
                visible: root.explicitForget
                width: parent ? parent.width : implicitWidth
                requestedEnabled: root.canConfirmForget
                variant: "danger"
                text: root.t("Remove connection")
                leadingIcon: Qt.resolvedUrl("../../assets/icons/material/network/delete-symbolic.svg")
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.askToForget(); }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.askToForget(); }
                onClicked: root.askToForget()
            }
        }
    }

    Popup {
        id: forgetDialog
        objectName: "network-details-forget-dialog"
        property string targetUuid: ""
        property bool keyboardAction: false
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(Metrics.lockCardWidth - Metrics.space6,
            Math.max(0, (parent ? parent.width : root.width) - 2 * Metrics.space4))
        padding: Metrics.space4
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onOpened: forgetCancel.forceActiveFocus(keyboardAction ? Qt.TabFocusReason : Qt.OtherFocusReason)
        onClosed: {
            const restore = targetUuid === root.uuid && root.visible && root.canConfirmForget
                && forgetTrigger.visible && forgetTrigger.enabled;
            targetUuid = "";
            if (restore)
                forgetTrigger.forceActiveFocus(keyboardAction ? Qt.TabFocusReason : Qt.OtherFocusReason);
        }

        Overlay.modal: Rectangle { color: Qt.alpha(Theme.tokens.surface, 0.72) }

        background: ContinuousSurface {
            extent: Metrics.radiusPopover
            fill: Theme.tokens.surfaceRaised
            castsShadow: true
        }

        contentItem: FocusScope {
            objectName: "network-details-forget-body"
            implicitHeight: dialogBody.implicitHeight
            Accessible.role: Accessible.Dialog
            Accessible.name: title.text
            Keys.onShortcutOverride: event => {
                if (event.key === Qt.Key_Escape)
                    event.accepted = true;
            }
            Keys.onEscapePressed: {
                forgetDialog.keyboardAction = true;
                forgetDialog.close();
            }
            Keys.onPressed: event => {
                if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                    return;
                event.accepted = true;
                if (event.isAutoRepeat)
                    return;
                if (forgetCancel.activeFocus) {
                    forgetDialog.keyboardAction = true;
                    forgetDialog.close();
                } else if (forgetConfirm.activeFocus) {
                    root.confirmForget();
                }
            }

            Column {
                id: dialogBody
                width: parent.width
                spacing: Metrics.space2
                PentadText {
                    id: title
                    width: parent.width
                    role: "section"
                    text: root.t("Remove saved connection?")
                    horizontalAlignment: Text.AlignHCenter
                    Accessible.ignored: true
                }
                PentadText {
                    width: parent.width
                    visible: text !== ""
                    text: root.loaded ? root.info.id || "" : ""
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: Theme.tokens.textMuted
                }

                Row {
                    width: parent.width
                    spacing: Metrics.space2
                    PentadButton {
                        id: forgetCancel
                        objectName: "network-details-forget-cancel"
                        width: (parent.width - Metrics.space2) / 2
                        focus: true
                        text: root.t("Cancel")
                        restFill: Theme.tokens.surfaceOverlay
                        KeyNavigation.tab: forgetConfirm
                        KeyNavigation.backtab: forgetConfirm
                        onClicked: {
                            forgetDialog.keyboardAction = visualFocus;
                            forgetDialog.close();
                        }
                    }
                    PentadButton {
                        id: forgetConfirm
                        objectName: "network-details-forget-confirm"
                        width: forgetCancel.width
                        text: root.t("Remove")
                        variant: "danger"
                        restFill: Theme.tokens.surfaceOverlay
                        requestedEnabled: root.canConfirmForget && forgetDialog.targetUuid === root.uuid
                        KeyNavigation.tab: forgetCancel
                        KeyNavigation.backtab: forgetCancel
                        onClicked: root.confirmForget()
                    }
                }
            }
        }
    }
}
