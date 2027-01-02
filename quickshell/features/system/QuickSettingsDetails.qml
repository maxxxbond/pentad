pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/settings-devices.mjs" as Devices
import "../../logic/network.mjs" as NetworkLogic

Item {
    id: root
    required property var services
    property string section: "network"
    // A prebuilt drawer is not presented; never scan or retain a credential editor behind it.
    property bool presented: true
    property bool syncPage: false
    readonly property var links: section === "links" ? services.networkSettings.links : null
    onSyncPageChanged: {
        scroller.cancelFlick();
        scroller.contentY = 0;
    }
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
    readonly property var wifi: NetworkLogic.wifiControlState(networkState, services.network.operation)
    readonly property bool actionOn: section === "network" ? wifi.active
        : section === "bluetooth" ? quickValue.bluetooth === true
        : section === "vpn" ? !!activeVpn && activeVpn.active === true
        : !!audioDevice && audioDevice.muted !== true
    readonly property bool actionAvailable: section === "network" ? wifi.available && !services.network.safeMode
        : section === "bluetooth" ? quickValue.bluetoothAvailable === true && !services.quickSettings.safeMode
        : section === "vpn" ? !!activeVpn && !services.quickSettings.safeMode
        : !!audioDevice && services.audio.active && !services.audio.safeMode
    readonly property var headerOperation: section === "network" ? services.network.operation
        : section === "bluetooth" || section === "vpn" ? services.quickSettings.operation : null
    readonly property NetworkControls wifiControls: networkLoader.item as NetworkControls
    readonly property bool wifiPasswordPage: section === "network" && !!wifiControls && wifiControls.passwordPage
    property real wifiListScroll: 0
    property bool restoreWifiScrollPending: false
    readonly property string headerKind: section === "network" ? "wifi" : section
    readonly property bool actionPending: section === "network" ? wifi.pending
        : !!headerRequestId || (!!headerOperation && headerOperation.kind === headerKind)
    readonly property bool actionBlocked: !!headerOperation && headerOperation.kind !== headerKind
    signal backRequested()
    signal trayscaleRequested()
    // A page opened from inside this one (the network page's VPN and details).
    signal pageRequested(string section)

    implicitHeight: 360

    onWifiPasswordPageChanged: {
        if (wifiPasswordPage) {
            restoreWifiScrollPending = false;
            wifiListScroll = Math.max(0, Math.min(scroller.contentY, scroller.contentHeight - scroller.height));
            scroller.cancelFlick();
            scroller.contentY = 0;
        } else if (section === "network" && presented && wifiListScroll > 0) {
            restoreWifiScrollPending = true;
            Qt.callLater(restoreWifiListScroll);
        }
    }
    function restoreWifiListScroll() {
        if (!restoreWifiScrollPending || wifiPasswordPage || section !== "network" || !presented) return;
        // The list relayout can arrive a frame after the password view collapses.
        if (scroller.contentHeight <= scroller.height) return;
        restoreWifiScrollPending = false;
        scroller.contentY = Math.min(wifiListScroll, scroller.contentHeight - scroller.height);
    }
    function goBack() {
        if (wifiPasswordPage) wifiControls.cancelForm();
        else backRequested();
    }
    Keys.onEscapePressed: event => {
        if (root.wifiPasswordPage) {
            root.goBack();
            event.accepted = true;
        }
    }

    function toggleCurrent() {
        if (!actionAvailable || actionPending || actionBlocked || headerRequestId) return;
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
        restoreWifiScrollPending = false;
        scroller.contentY = 0;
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
            Item {
                id: backSlot
                width: root.section === "network" ? Metrics.networkListLabelX - header.spacing : backAction.width
                height: backAction.height
                PentadButton {
                    id: backAction
                    objectName: "control-center-details-back"
                    x: root.section === "network" ? Metrics.networkListGlyphX - width / 2 : 0
                    chevron: "left"
                    iconSize: Metrics.menuActionIcon
                    width: 36
                    controlHeight: 36
                    accessibleName: root.wifiPasswordPage ? root.services.text("Back to networks")
                        : root.services.text("Back to quick settings")
                    requestedEnabled: root.wifiPasswordPage ? root.wifiControls.canLeaveForm
                        : root.section !== "session" || !root.services.session.pending
                    onPressed: root.goBack()
                }
            }
            PentadText {
                visible: root.section !== "links"
                objectName: "control-center-details-title"
                width: Math.max(0, header.width - backSlot.width - headerAction.width - header.spacing * 2
                    - (lightingOptions.visible ? lightingOptions.width + header.spacing : 0)
                    - (scanAction.visible ? scanAction.width + header.spacing : 0)
                    - (root.section === "network" ? Metrics.networkListInset : 0))
                text: root.section === "network" ? (root.wifiPasswordPage ? root.services.text("Join Wi-Fi") : root.services.text("Wi-Fi"))
                    : root.section === "network-details" ? root.services.text("Network details")
                    : root.section === "bluetooth" ? "Bluetooth"
                    : root.section === "vpn" ? "VPN"
                    : root.section === "lighting" ? root.services.text("Lighting")
                    : root.section === "modes" ? root.services.text("Modes")
                    : root.section === "energy" ? root.services.text("Power profile")
                    : root.section === "session" ? root.services.text("Session and power")
                    : root.section === "audio-input" ? root.services.text("Microphone")
                    : root.services.text("Audio output")
                role: "section"
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
            }
            PentadSegmented {
                visible: root.section === "links"
                width: Math.max(0, header.width - backSlot.width - refreshLinks.width - 2 * header.spacing)
                height: backSlot.height
                tabList: true
                accessibleName: "Tailscale · Syncthing"
                options: [{ value: "tail", label: "Tailscale" }, { value: "sync", label: "Syncthing" }]
                value: root.syncPage ? "sync" : "tail"
                onActivated: value => root.syncPage = value === "sync"
            }
            PentadButton {
                id: refreshLinks
                visible: root.section === "links"
                width: backSlot.width
                controlHeight: backSlot.height
                iconSource: scanAction.iconSource
                iconSize: Metrics.menuActionIcon
                accessibleName: root.services.text("Refresh")
                pending: visible && !!root.links?.busy
                requestedEnabled: !!root.links?.writable
                onClicked: root.links.refresh()
                PentadHint {
                    text: refreshLinks.accessibleName
                    shown: refreshLinks.hovered || refreshLinks.activeFocus
                }
            }
            PentadButton {
                id: lightingOptions
                objectName: "lighting-options"
                visible: root.section === "lighting" && !!lightingLoader.item && !!root.services.lighting && root.services.lighting.connected
                accessibleName: root.services.text("Lighting options")
                iconSource: Qt.resolvedUrl("../../assets/icons/material/stash/more-horiz-symbolic.svg")
                width: 36; controlHeight: 36
                onPressed: if (lightingLoader.item) lightingLoader.item.options = !lightingLoader.item.options
            }
            PentadButton {
                id: scanAction
                objectName: "control-center-details-scan"
                visible: (root.section === "network" && !root.wifiPasswordPage) || root.section === "bluetooth"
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
                    : root.services.text("Scan networks")
                pending: !bluetooth && scanning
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
                // The VPN page switches each connection on its own row.
                visible: root.section !== "links" && root.section !== "lighting" && root.section !== "modes" && root.section !== "energy" && root.section !== "session" && root.section !== "vpn"
                    && root.section !== "network-details" && !root.wifiPasswordPage
                width: visible ? implicitWidth : 0
                height: 36
                text: ""
                accessibleName: root.section === "network"
                    ? (root.wifi.state === "unavailable" ? root.services.text("Wi-Fi state unavailable") : root.actionOn ? root.services.text("Turn off Wi-Fi") : root.services.text("Turn on Wi-Fi"))
                    : root.section === "audio-output" || root.section === "audio-input"
                    ? (root.actionOn ? root.services.text("Mute") : root.services.text("Unmute"))
                    : (root.actionOn ? root.services.text("Turn off") : root.services.text("Turn on"))
                PentadHint {
                    text: headerAction.accessibleName
                    shown: headerAction.hovered || headerAction.activeFocus
                }
                Binding on checked {
                    value: root.actionOn
                    when: !headerAction.down && (root.section === "network" || !root.actionPending)
                    restoreMode: Binding.RestoreNone
                }
                requestedEnabled: root.actionAvailable && !root.actionPending && !root.actionBlocked && !root.headerRequestId
                checkable: root.section !== "network"
                pending: root.actionPending
                pendingDescription: root.services.text("In progress")
                onClicked: root.toggleCurrent()
            }
        }
        Flickable {
            id: scroller
            function reveal(item, anchorRow) {
                if (!item || scroller.height <= 0) return;
                const top = item.mapToItem(details, 0, 0).y;
                const bottom = top + item.height;
                const anchorTop = anchorRow ? anchorRow.mapToItem(details, 0, 0).y : top;
                const showTop = bottom - anchorTop <= scroller.height ? anchorTop : top;
                if (showTop >= scroller.contentY && bottom <= scroller.contentY + scroller.height) return;
                scroller.cancelFlick();
                // Keep the SSID and the action together when they fit; otherwise show
                // the whole editor, rather than scrolling the selected row to the top.
                const requested = Math.min(showTop, Math.max(scroller.contentY, bottom - scroller.height));
                scroller.contentY = Math.max(0, Math.min(requested, scroller.contentHeight - scroller.height));
            }
            objectName: "control-center-details-scroll"
            width: parent.width
            height: Math.max(0, root.height - header.height - 8)
            clip: true
            contentWidth: width
            contentHeight: details.implicitHeight
            onContentHeightChanged: if (root.restoreWifiScrollPending) Qt.callLater(root.restoreWifiListScroll)
            onMovementStarted: root.restoreWifiScrollPending = false
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: details
                width: scroller.width
                spacing: Metrics.space2
                // Only the shown section exists; the others are built when they are opened.
                Loader {
                    id: lightingLoader
                    width: details.width
                    active: root.presented && root.section === "lighting"
                    visible: active
                    sourceComponent: LightingControls { services: root.services }
                }
                Loader {
                    width: details.width
                    active: root.presented && root.section === "links"
                    visible: active
                    sourceComponent: NetworkLinksView {
                        services: root.services
                        syncPage: root.syncPage
                        viewportHeight: scroller.height
                        onRevealRequested: item => scroller.reveal(item, null)
                    }
                }
                Loader {
                    id: networkLoader
                    width: details.width
                    active: root.presented && root.section === "network"
                    visible: active
                    sourceComponent: Component {
                        NetworkControls {
                            services: root.services
                            selectorMode: true
                            instrument: true
                            onRevealRequested: (item, anchorRow) => scroller.reveal(item, anchorRow)
                            onFocusHeaderRequested: {
                                if (scanAction.enabled) scanAction.forceActiveFocus(Qt.TabFocusReason);
                                else backAction.forceActiveFocus(Qt.TabFocusReason);
                            }
                            onPageRequested: function(page) { root.pageRequested(page); }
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
                        Column {
                            spacing: Metrics.space5
                            AudioControls {
                                width: parent.width
                                services: root.services
                                compact: true
                                detailsExpanded: true
                                deviceSection: root.section
                            }
                            SignalPath {
                                width: parent.width
                                services: root.services
                                live: root.presented && root.section === "audio-output"
                            }
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.section === "modes"
                    visible: active
                    sourceComponent: Component {
                        ModeChoices { services: root.services }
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
                            // Rows are kept by device, so a search that finds more devices does not
                            // rebuild the ones on screen (components/KeyedRows.qml).
                            KeyedRows {
                                id: pairedRows
                                items: root.quickValue.bluetoothDevices || []
                            }
                            Repeater {
                                model: pairedRows.model
                                delegate: SelectorOption {
                                    required property string key
                                    readonly property var modelData: pairedRows.item(key) || ({ id: key, label: "" })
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
                            KeyedRows {
                                id: nearbyRows
                                items: root.bluetoothOn ? (root.quickValue.bluetoothNearby || []) : []
                            }
                            Repeater {
                                model: nearbyRows.model
                                delegate: SelectorOption {
                                    required property string key
                                    readonly property var modelData: nearbyRows.item(key) || ({ id: key, label: "" })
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
                        PrivateNetworkPage {
                            services: root.services
                            onTrayscaleRequested: root.trayscaleRequested()
                        }
                    }
                }
                Loader {
                    width: details.width
                    active: root.presented && root.section === "network-details"
                    visible: active
                    sourceComponent: Component {
                        NetworkDetailsPage {
                            services: root.services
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
