pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/settings-devices.mjs" as Devices

Item {
    id: root
    required property var services
    property string section: "network"
    property string headerRequestId: ""
    property string headerError: ""
    property string profileRequestId: ""
    property string profileError: ""
    readonly property var profileState: services.power.profileState
    readonly property var profileValue: profileState.kind === "ready" ? profileState.value : ({ profiles: [], actual: "", pending: false })
    readonly property var networkState: services.network.state
    readonly property var quickState: services.quickSettings.state
    readonly property var audioState: services.audio.state
    readonly property var quickValue: quickState.kind === "ready" ? quickState.value : ({})
    readonly property var audioValue: audioState.kind === "ready" ? audioState.value : ({})
    readonly property var vpnProfiles: quickValue.vpns || []
    readonly property var activeVpn: vpnProfiles.find(function(item) { return item.active; }) || vpnProfiles[0]
    readonly property string audioKind: section === "audio-input" ? "input" : "output"
    readonly property var audioDevice: audioValue[audioKind] || null
    readonly property bool actionOn: section === "network"
        ? networkState.kind === "ready" && networkState.value.wifiEnabled === true
            && (networkState.value.devices || []).some(function(device) { return device.type === "wifi"; })
        : section === "bluetooth" ? quickValue.bluetooth === true
        : section === "vpn" ? !!activeVpn && activeVpn.active === true
        : !!audioDevice && audioDevice.muted !== true
    readonly property bool actionAvailable: section === "network"
        ? networkState.kind === "ready" && !services.network.safeMode
            && (networkState.value.devices || []).some(function(device) { return device.type === "wifi"; })
            && networkState.value.wifiHardwareEnabled && typeof networkState.value.wifiEnabled === "boolean"
        : section === "bluetooth" ? quickValue.bluetoothAvailable === true && !services.quickSettings.safeMode
        : section === "vpn" ? !!activeVpn && !services.quickSettings.safeMode
        : !!audioDevice && services.audio.active && !services.audio.safeMode
    readonly property bool actionPending: !!headerRequestId
        || (section === "network" && !!services.network.operation)
        || ((section === "bluetooth" || section === "vpn") && !!services.quickSettings.operation)
    signal backRequested()
    signal trayscaleRequested()

    implicitHeight: 360

    function toggleCurrent() {
        if (!actionAvailable || actionPending) return;
        let id = "";
        if (section === "network") id = services.network.setWifiEnabled(!actionOn);
        else if (section === "bluetooth") id = services.quickSettings.toggleBluetooth();
        else if (section === "vpn") id = services.quickSettings.toggleVpn(activeVpn.uuid);
        else id = services.audio.toggleMute(audioKind);
        headerRequestId = id || "";
        headerError = "";
    }
    function finishRequest(id, result) {
        if (!headerRequestId || id !== headerRequestId) return;
        headerRequestId = "";
        headerError = result.ok ? "" : result.reason || "failed";
    }
    function profileLabel(profile) {
        if (profile === "balanced") return services.text("Balanced");
        if (profile === "performance") return services.text("Performance");
        if (profile === "power-saver" || profile === "powersave") return services.text("Power saver");
        return profile;
    }
    function profileIcon(profile) {
        if (profile === "power-saver" || profile === "powersave") return "controls/eco-symbolic.svg";
        if (profile === "performance") return "controls/speed-symbolic.svg";
        return "balance-symbolic.svg";
    }
    function selectProfile(profile) {
        if (!services.power.active || services.power.safeMode || profileState.kind !== "ready"
            || profileValue.pending || profileRequestId || profile === profileValue.actual) return;
        profileError = "";
        profileRequestId = services.power.setProfile(profile) || "";
    }
    // Bluetooth discovery runs only while this view shows it, and only if the view started it.
    readonly property bool bluetoothOn: quickValue.bluetooth === true
    readonly property bool bluetoothScanning: quickValue.bluetoothDiscovering === true
    property bool bluetoothScanStarted: false
    property bool bluetoothAutoTried: false
    function startBluetoothScan() {
        if (!services.quickSettings.setBluetoothDiscovering(true)) return;
        bluetoothScanStarted = true;
        bluetoothScanTimer.restart();
    }
    function stopBluetoothScan() {
        bluetoothScanTimer.stop();
        if (!bluetoothScanStarted) return;
        bluetoothScanStarted = false;
        services.quickSettings.setBluetoothDiscovering(false);
    }
    function toggleBluetoothScan() {
        if (bluetoothScanning) stopBluetoothScan();
        else startBluetoothScan();
    }
    function syncBluetoothScan() {
        if (section !== "bluetooth") return;
        if (!bluetoothOn) { bluetoothScanStarted = false; return; }
        if (bluetoothAutoTried) return;
        bluetoothAutoTried = true;
        if (!bluetoothScanning) startBluetoothScan();
    }
    onBluetoothOnChanged: Qt.callLater(syncBluetoothScan)
    onSectionChanged: {
        headerRequestId = ""; headerError = "";
        if (section !== "bluetooth") { stopBluetoothScan(); bluetoothAutoTried = false; }
        else Qt.callLater(syncBluetoothScan);
    }
    Component.onCompleted: Qt.callLater(syncBluetoothScan)
    Component.onDestruction: stopBluetoothScan()
    Timer {
        id: bluetoothScanTimer
        interval: 10000
        onTriggered: root.stopBluetoothScan()
    }

    Connections {
        target: root.services.network
        ignoreUnknownSignals: true
        function onCommandFinished(id, result) { root.finishRequest(id, result); }
    }
    Connections {
        target: root.services.quickSettings
        ignoreUnknownSignals: true
        function onCommandFinished(id, result) { root.finishRequest(id, result); }
    }
    Connections {
        target: root.services.audio
        ignoreUnknownSignals: true
        function onCommandFinished(id, result) { root.finishRequest(id, result); }
    }
    Connections {
        target: root.services.power
        ignoreUnknownSignals: true
        function onCommandFinished(id, result) {
            if (id !== root.profileRequestId) return;
            root.profileRequestId = "";
            root.profileError = result.ok ? "" : root.services.text("Could not change profile.");
        }
    }

    Column {
        anchors.fill: parent
        spacing: Metrics.space2
        Row {
            id: header
            width: parent.width
            height: 40
            spacing: Metrics.space2
            PentadButton {
                objectName: "control-center-details-back"
                chevron: "left"
                iconSize: Metrics.menuActionIcon
                width: 36
                controlHeight: 36
                accessibleName: root.services.text("Back to quick settings")
                requestedEnabled: root.section !== "session" || !root.services.session.pending
                onPressed: root.backRequested()
            }
            PentadText {
                width: Math.max(0, header.width - 36 - headerAction.width - 16
                    - (scanAction.visible ? scanAction.width + 8 : 0))
                text: root.section === "network" ? "Wi-Fi"
                    : root.section === "bluetooth" ? "Bluetooth"
                    : root.section === "vpn" ? "VPN"
                    : root.section === "energy" ? root.services.text("Power profile")
                    : root.section === "session" ? root.services.text("Session and power")
                    : root.section === "audio-input" ? root.services.text("Microphone")
                    : root.services.text("Audio output")
                role: "section"
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
            }
            PentadButton {
                id: scanAction
                objectName: "control-center-details-scan"
                visible: root.section === "network" || root.section === "bluetooth"
                iconSource: Qt.resolvedUrl("../../assets/icons/fluent/fluent-arrow-clockwise-symbolic.svg")
                iconSize: Metrics.menuActionIcon
                width: 36
                controlHeight: 36
                readonly property var controls: networkLoader.item
                readonly property bool bluetooth: root.section === "bluetooth"
                readonly property bool scanning: bluetooth ? root.bluetoothScanning : !!controls && controls.scanning
                ink: scanning ? Theme.tokens.accent : Theme.tokens.text
                accessibleName: bluetooth
                    ? (scanning ? root.services.text("Stop search") : root.services.text("Search for devices"))
                    : (scanning ? root.services.text("Stop scan") : root.services.text("Scan networks"))
                requestedEnabled: bluetooth ? root.bluetoothOn && !root.services.quickSettings.safeMode
                    : !!controls && controls.scanAvailable
                PentadHint {
                    text: scanAction.accessibleName
                    shown: scanAction.hovered || scanAction.activeFocus
                }
                onPressed: {
                    if (bluetooth) root.toggleBluetoothScan();
                    else if (controls) controls.toggleScan();
                }
            }
            PentadToggle {
                id: headerAction
                objectName: "control-center-details-toggle"
                visible: root.section !== "energy" && root.section !== "session"
                width: visible ? implicitWidth : 0
                height: 36
                text: ""
                accessibleName: root.section === "audio-output" || root.section === "audio-input"
                    ? (root.actionOn ? root.services.text("Mute") : root.services.text("Unmute"))
                    : (root.actionOn ? root.services.text("Turn off") : root.services.text("Turn on"))
                PentadHint {
                    text: headerAction.accessibleName
                    shown: headerAction.hovered || headerAction.activeFocus
                }
                Binding on checked {
                    value: root.actionOn
                    when: !headerAction.down && !root.actionPending
                    restoreMode: Binding.RestoreNone
                }
                requestedEnabled: root.actionAvailable && !root.actionPending
                pending: root.actionPending
                onClicked: root.toggleCurrent()
            }
        }
        Flickable {
            id: scroller
            width: parent.width
            height: Math.max(0, root.height - header.height - 8)
            clip: true
            contentWidth: width
            contentHeight: details.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: details
                width: scroller.width
                spacing: Metrics.space2
                // Only the shown section exists; the others are built when they are opened.
                Loader {
                    id: networkLoader
                    width: details.width
                    active: root.section === "network"
                    visible: active
                    sourceComponent: Component {
                        NetworkControls {
                            services: root.services
                            selectorMode: true
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "session"
                    visible: active
                    sourceComponent: Component {
                        SessionConfirmation {
                            services: root.services
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "audio-output" || root.section === "audio-input"
                    visible: active
                    sourceComponent: Component {
                        AudioControls {
                            services: root.services
                            compact: true
                            detailsExpanded: true
                            deviceSection: root.section
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "energy"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            spacing: Metrics.space2
                            Repeater {
                                model: root.profileValue.profiles
                                delegate: SelectorOption {
                                    required property string modelData
                                    objectName: "control-center-profile-" + modelData
                                    width: details.width
                                    text: root.profileLabel(modelData)
                                    iconSource: Qt.resolvedUrl("../../assets/icons/material/" + root.profileIcon(modelData))
                                    selected: modelData === root.profileValue.actual
                                    subtitle: selected ? root.services.text("Current profile") : ""
                                    enabled: root.services.power.active && !root.services.power.safeMode
                                        && !root.profileValue.pending && !root.profileRequestId
                                    onPressed: root.selectProfile(modelData)
                                }
                            }
                            PentadText {
                                width: parent.width
                                visible: root.profileState.kind !== "ready"
                                text: root.services.text("Power profile service unavailable")
                                color: Theme.tokens.textMuted
                                role: "caption"
                            }
                            PentadText {
                                width: parent.width
                                visible: root.profileError !== ""
                                text: root.profileError
                                color: Theme.tokens.error
                                role: "caption"
                            }
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "bluetooth"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            spacing: Metrics.space2
                            PentadText {
                                width: parent.width
                                text: root.quickValue.bluetoothAvailable
                                    ? (root.quickValue.bluetooth ? root.services.text("Paired devices")
                                        : root.services.text("Bluetooth is off"))
                                    : root.services.text("Bluetooth adapter unavailable")
                                role: "caption"
                                color: Theme.tokens.textMuted
                            }
                            Repeater {
                                model: root.quickValue.bluetoothDevices || []
                                delegate: SelectorOption {
                                    required property var modelData
                                    width: details.width
                                    text: modelData.label
                                    iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/" + Devices.bluetoothKindIcon(modelData.kind, modelData.label))
                                    subtitle: [modelData.connected ? root.services.text("Connected") : "",
                                        modelData.battery !== null && modelData.battery !== undefined ? modelData.battery + " %" : ""]
                                        .filter(function(part) { return part !== ""; }).join(" · ")
                                    selected: modelData.connected
                                    accessibleName: modelData.label + (modelData.connected
                                        ? root.services.text(" · connected") : "")
                                    enabled: root.quickValue.bluetooth === true && !root.quickValue.busy
                                    onPressed: root.services.quickSettings.toggleBluetoothDevice(modelData.id)
                                }
                            }
                            PentadText {
                                width: parent.width
                                topPadding: Metrics.space2
                                visible: root.bluetoothOn && ((root.quickValue.bluetoothNearby || []).length > 0 || root.bluetoothScanning)
                                text: (root.quickValue.bluetoothNearby || []).length > 0
                                    ? root.services.text("Nearby")
                                    : root.services.text("Searching for devices…")
                                role: "caption"
                                color: Theme.tokens.textMuted
                            }
                            Repeater {
                                model: root.bluetoothOn ? (root.quickValue.bluetoothNearby || []) : []
                                delegate: SelectorOption {
                                    required property var modelData
                                    width: details.width
                                    text: modelData.label
                                    iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/" + Devices.bluetoothKindIcon(modelData.kind, modelData.label))
                                    subtitle: modelData.pairing ? root.services.text("Pairing…") : ""
                                    accessibleName: root.services.text("Pair ") + modelData.label
                                    enabled: !root.quickValue.busy && !modelData.pairing && !root.headerRequestId
                                    onPressed: {
                                        root.headerError = "";
                                        root.headerRequestId = root.services.quickSettings.pairBluetoothDevice(modelData.id) || "";
                                    }
                                }
                            }
                            PentadText {
                                width: parent.width
                                visible: (root.quickValue.bluetoothDevices || []).length === 0
                                text: root.services.text("No paired devices")
                                role: "caption"
                                color: Theme.tokens.textMuted
                            }
                            PentadText {
                                width: parent.width
                                visible: root.services.quickSettings.errorSetting === "bluetooth-device"
                                    && root.services.quickSettings.error !== ""
                                text: root.services.quickSettings.error
                                role: "caption"
                                color: Theme.tokens.error
                            }
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "vpn"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            spacing: Metrics.space2
                            Repeater {
                                model: root.vpnProfiles
                                delegate: SelectorOption {
                                    required property var modelData
                                    width: details.width
                                    text: modelData.name
                                    iconSource: Qt.resolvedUrl("../../assets/icons/material/network/vpn-lock-symbolic.svg")
                                    subtitle: modelData.active ? root.services.text("Connected") : modelData.detail || ""
                                    selected: modelData.active
                                    accessibleName: root.services.text("Toggle VPN ") + modelData.name
                                    enabled: !root.quickValue.busy
                                    onPressed: root.services.quickSettings.toggleVpn(modelData.uuid)
                                }
                            }
                            PentadButton {
                                objectName: "control-center-open-trayscale"
                                width: parent.width
                                visible: !!root.services.desktop && root.services.desktop.tailscaleAvailable === true
                                text: root.services.text("Open Trayscale")
                                onPressed: root.trayscaleRequested()
                            }
                            PentadText {
                                width: parent.width
                                visible: root.vpnProfiles.length === 0
                                text: root.services.text("No saved VPN profiles")
                                role: "caption"
                                color: Theme.tokens.textMuted
                            }
                            PentadText {
                                width: parent.width
                                visible: root.services.quickSettings.errorSetting === "vpn"
                                    && root.services.quickSettings.error !== ""
                                text: root.services.quickSettings.error
                                role: "caption"
                                color: Theme.tokens.error
                            }
                        }
                    }
                }
                PentadText {
                    width: details.width
                    visible: root.headerError !== ""
                    text: root.headerError
                    role: "caption"
                    color: Theme.tokens.error
                }
            }
        }
    }
}
