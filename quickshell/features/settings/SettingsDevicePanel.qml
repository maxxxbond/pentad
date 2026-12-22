pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import qs.features.system
import "../../logic/settings-devices.mjs" as Devices
import "../../logic/battery-care.mjs" as BatteryCare

// A live device panel on a settings page (`control: 'panel'`). Wi-Fi and sound reuse the control
// center's components; power and brightness lie as rows on one section card. Everything here is
// destroyed with the page, so scans and the mixer stop as soon as the page is left.
Item {
    id: root
    required property var services
    required property string panel
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    function t(source, args) { return services.text(source, args); }

    Loader {
        id: loader
        width: root.width
        sourceComponent: root.panel === "wifi" ? wifiPanel
            : root.panel === "sound" ? soundPanel
            : root.panel === "sound-input" ? soundInputPanel
            : root.panel === "sound-outputs" ? soundOutputsPanel
            : root.panel === "mixer" ? mixerPanel
            : root.panel === "power" ? powerPanel
            : root.panel === "brightness" ? brightnessPanel
            : root.panel === "bluetooth" ? bluetoothPanel
            : root.panel === "bluetooth-devices" ? bluetoothDevicesPanel
            : root.panel === "bluetooth-nearby" ? bluetoothNearbyPanel : null
    }

    // A "Wi-Fi" row with its switch, then the control center's network list on the same card.
    Component {
        id: wifiPanel
        SettingsRowCard {
            id: wifiCard
            objectName: "settings-panel-wifi"
            readonly property var network: root.services.network
            readonly property var adapter: network ? network.state : ({ kind: "unavailable" })
            readonly property bool wifiOn: adapter.kind === "ready" && adapter.value.wifiEnabled === true
            property string pendingRequest: ""
            property string toggleError: ""

            Connections {
                target: wifiCard.network
                function onCommandFinished(requestId, result) {
                    if (requestId !== wifiCard.pendingRequest) return;
                    wifiCard.pendingRequest = "";
                    wifiCard.toggleError = result.ok ? ""
                        : root.t("Could not switch Wi-Fi.") + " (" + (result.reason || "failed") + ")";
                }
            }

            SettingsRow {
                width: wifiCard.width
                label: "Wi-Fi"
                pending: wifiCard.pendingRequest !== ""
                error: wifiCard.toggleError !== ""
                errorText: wifiCard.toggleError
                PentadToggle {
                    objectName: "settings-wifi-toggle"
                    anchors.right: parent ? parent.right : undefined
                    implicitHeight: Metrics.controlSmall
                    accessibleName: "Wi-Fi"
                    checked: wifiCard.wifiOn
                    pending: wifiCard.pendingRequest !== ""
                    pendingDescription: root.t("In progress")
                    requestedEnabled: wifiCard.adapter.kind === "ready" && wifiCard.adapter.value.wifiHardwareEnabled
                        && !root.services.safeMode && wifiCard.pendingRequest === ""
                    onToggled: {
                        wifiCard.toggleError = "";
                        wifiCard.pendingRequest = wifiCard.network.setWifiEnabled(checked);
                        checked = Qt.binding(function() { return wifiCard.wifiOn; });
                    }
                }
            }
            // The list sits on the card under a separator line, between the rows' two lines.
            Item {
                width: wifiCard.width
                implicitHeight: networkList.implicitHeight + 2 * Metrics.space3
                Rectangle {
                    x: Metrics.settingsRowInset
                    width: parent.width - 2 * Metrics.settingsRowInset
                    height: 1
                    color: Theme.tokens.outline
                }
                NetworkControls {
                    id: networkList
                    objectName: "settings-wifi-list"
                    x: Metrics.settingsRowInset
                    y: Metrics.space3
                    width: parent.width - 2 * Metrics.settingsRowInset
                    services: root.services
                    selectorMode: true
                }
            }
        }
    }

    Component {
        id: soundPanel
        AudioControls {
            objectName: "settings-panel-sound"
            width: root.width
            services: root.services
        }
    }

    // The microphone on a section card: its level, how loud it hears right now and mute. The
    // output itself is on the page's hero card.
    Component {
        id: soundInputPanel
        SettingsRowCard {
            id: micCard
            objectName: "settings-panel-sound-input"
            readonly property var audio: root.services.audio || null
            readonly property var audioState: audio ? audio.state : ({ kind: "unavailable" })
            readonly property var device: audioState.kind === "ready" ? audioState.value.input : null
            SettingsRow {
                width: micCard.width
                label: micCard.device ? micCard.device.shortLabel : root.t("No input devices")
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/mic-symbolic.svg")
                wideControl: true
                Row {
                    width: parent ? parent.width : 240
                    spacing: Metrics.space3
                    PentadSlider {
                        objectName: "settings-mic-volume"
                        width: parent.width - micValue.width - parent.spacing
                        implicitHeight: Metrics.controlSmall
                        from: 0
                        to: 1
                        value: micCard.device ? micCard.device.volume : 0
                        valueKnown: !!micCard.device
                        unknownDescription: root.t("Unknown")
                        muted: !!micCard.device && micCard.device.muted
                        enabled: !!micCard.device
                        accessibleName: root.t("Microphone volume")
                        onMoved: micCard.audio.setVolume("input", value)
                    }
                    PentadText {
                        id: micValue
                        anchors.verticalCenter: parent.verticalCenter
                        width: Metrics.space6 + Metrics.space2
                        horizontalAlignment: Text.AlignRight
                        text: micCard.device ? Math.round(micCard.device.volume * 100) + "%" : ""
                        color: Theme.tokens.text
                        font.features: { "tnum": 1 }
                    }
                }
            }
            SettingsRow {
                width: micCard.width
                label: root.t("Mute microphone")
                PentadToggle {
                    objectName: "settings-mic-mute"
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t("Mute microphone")
                    checked: !!micCard.device && micCard.device.muted
                    requestedEnabled: !!micCard.device
                    onToggled: {
                        micCard.audio.setMuted("input", checked);
                        checked = Qt.binding(function() { return !!micCard.device && micCard.device.muted; });
                    }
                }
            }
        }
    }

    // Every output, one row each; choosing a row makes it the default. The current one shows the
    // filled accent disc used by the control center's lists.
    Component {
        id: soundOutputsPanel
        SettingsRowCard {
            id: outputsCard
            objectName: "settings-panel-sound-outputs"
            readonly property var audio: root.services.audio || null
            readonly property var audioState: audio ? audio.state : ({ kind: "unavailable" })
            readonly property var outputs: audioState.kind === "ready" && Array.isArray(audioState.value.outputs) ? audioState.value.outputs : []
            readonly property string currentId: audioState.kind === "ready" && audioState.value.output ? audioState.value.output.id : ""
            SettingsRow {
                visible: outputsCard.outputs.length === 0
                width: outputsCard.width
                label: root.t("No output devices")
            }
            // Kept by device: a volume change elsewhere does not rebuild the rows (components/KeyedRows.qml).
            KeyedRows {
                id: outputRows
                items: outputsCard.outputs
            }
            Repeater {
                model: outputRows.model
                delegate: SettingsRow {
                    id: outputRow
                    required property string key
                    readonly property var modelData: outputRows.item(key) || ({ id: key, label: "", icon: "" })
                    readonly property bool current: modelData.id === outputsCard.currentId
                    width: outputsCard.width
                    label: modelData.shortLabel || modelData.label
                    iconSource: Qt.resolvedUrl("../../assets/icons/" + modelData.icon)
                    iconColor: current ? Theme.tokens.accent : Theme.tokens.textMuted
                    MouseArea {
                        implicitWidth: Metrics.controlSmall
                        implicitHeight: Metrics.controlSmall
                        width: implicitWidth
                        height: implicitHeight
                        id: outputChoice
                        function choose() {
                            if (!outputRow.current)
                                outputsCard.audio.setDefault("output", outputRow.modelData.id);
                        }
                        objectName: "settings-sound-output-" + outputRow.modelData.id
                        cursorShape: Qt.PointingHandCursor
                        // A press does not focus a MouseArea, so focus here always came from the keyboard.
                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: outputRow.label
                        Accessible.checkable: true
                        Accessible.checked: outputRow.current
                        Accessible.focusable: true
                        Accessible.onPressAction: choose()
                        Keys.onSpacePressed: choose()
                        Keys.onReturnPressed: choose()
                        Keys.onEnterPressed: choose()
                        onClicked: choose()
                        Rectangle {
                            anchors.centerIn: parent
                            width: Metrics.space5 + 2 * (Metrics.focusRing + 2)
                            height: width
                            radius: width / 2
                            color: "transparent"
                            border.width: outputChoice.activeFocus ? Metrics.focusRing : 0
                            border.color: Theme.tokens.accent
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: Metrics.space5
                            height: width
                            radius: width / 2
                            color: "transparent"
                            border.width: outputRow.current ? 0 : 2
                            border.color: Theme.tokens.outline
                            Rectangle {
                                visible: outputRow.current
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.tokens.accent
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Metrics.space2
                                    height: width
                                    radius: width / 2
                                    color: Theme.tokens.onAccent
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: mixerPanel
        ContinuousSurface {
            objectName: "settings-panel-mixer"
            width: root.width
            implicitHeight: mixer.implicitHeight + 24
            fill: Theme.tokens.surfaceRaised
            extent: Metrics.radiusCard
            ApplicationMixer {
                id: mixer
                x: 12
                y: 12
                width: parent.width - 24
                height: implicitHeight
                services: root.services
                consumerId: "settings-mixer"
                presented: true
            }
        }
    }

    Component {
        id: powerPanel
        SettingsRowCard {
            id: powerCard
            objectName: "settings-panel-power"
            readonly property var power: root.services.power
            readonly property var batteryState: power ? power.batteryState : ({ kind: "unavailable" })
            readonly property var profileState: power ? power.profileState : ({ kind: "unavailable" })
            readonly property string summary: batteryState.kind === "ready"
                ? Devices.batterySummary(batteryState.value.battery, root.t) || "" : ""
            property string pendingRequest: ""
            property string profileError: ""

            Connections {
                target: powerCard.power
                function onCommandFinished(requestId, result) {
                    if (requestId !== powerCard.pendingRequest) return;
                    powerCard.pendingRequest = "";
                    powerCard.profileError = result.ok ? ""
                        : root.t("Could not change the mode.") + " (" + (result.reason || "failed") + ")";
                }
            }

            SettingsRow {
                width: powerCard.width
                label: root.t("Battery")
                PentadText {
                    objectName: "settings-power-battery"
                    text: powerCard.summary !== "" ? powerCard.summary : root.t("No battery")
                    color: powerCard.summary !== "" ? Theme.tokens.text : Theme.tokens.textMuted
                    font.features: { "tnum": 1 }
                }
            }
            SettingsRow {
                width: powerCard.width
                label: root.t("Power mode")
                helpText: root.t("Profiles from power-profiles-daemon. Without it the mode cannot change.")
                infoAccessibleName: root.t("About this setting")
                pending: powerCard.pendingRequest !== ""
                error: powerCard.profileError !== ""
                errorText: powerCard.profileError
                PentadSegmented {
                    objectName: "settings-power-profile"
                    implicitHeight: Metrics.controlSmall
                    segmentMinimumWidth: Metrics.space6 * 2
                    visible: powerCard.profileState.kind === "ready"
                    options: powerCard.profileState.kind === "ready"
                        ? Devices.profileOptions(powerCard.profileState.value.profiles, root.t) : []
                    value: powerCard.profileState.kind === "ready"
                        ? (powerCard.profileState.value.desired || powerCard.profileState.value.actual) : ""
                    accessibleName: root.t("Power mode")
                    enabled: powerCard.pendingRequest === "" && !root.services.safeMode
                    onActivated: function(value) {
                        powerCard.profileError = "";
                        powerCard.pendingRequest = powerCard.power.setProfile(value);
                    }
                }
                PentadText {
                    visible: powerCard.profileState.kind !== "ready"
                    text: root.t("Unavailable")
                    color: Theme.tokens.textMuted
                }
            }
            // UPower's charge limit; the row shows only when the battery supports thresholds.
            SettingsRow {
                id: limitRow
                readonly property var care: root.services.batteryCare || null
                readonly property var limit: care ? care.limit : null
                property string limitError: ""
                width: powerCard.width
                visible: !!limit && limit.supported
                label: BatteryCare.limitLabel(limit, root.t)
                helpText: root.t("Keeps the battery from charging to full, which slows its wear when the laptop stays plugged in. The range comes from UPower.")
                infoAccessibleName: root.t("About this setting")
                pending: !!care && care.limitBusy
                error: limitError !== ""
                errorText: limitError
                Component.onCompleted: if (care) care.refreshLimit()
                PentadToggle {
                    objectName: "settings-power-charge-limit"
                    anchors.right: parent ? parent.right : undefined
                    implicitHeight: Metrics.controlSmall
                    accessibleName: limitRow.label
                    checked: !!limitRow.limit && limitRow.limit.enabled
                    pending: !!limitRow.care && limitRow.care.limitBusy
                    pendingDescription: root.t("In progress")
                    requestedEnabled: !!limitRow.care && !limitRow.care.limitBusy && !root.services.safeMode
                    onToggled: {
                        limitRow.limitError = "";
                        limitRow.care.setLimit(checked, function(result) {
                            if (!result.ok) limitRow.limitError = root.t("Could not change the charge limit.") + " (" + (result.reason || "failed") + ")";
                        });
                        checked = Qt.binding(function() { return !!limitRow.limit && limitRow.limit.enabled; });
                    }
                }
            }
        }
    }

    Component {
        id: brightnessPanel
        SettingsRowCard {
            id: brightnessCard
            objectName: "settings-panel-brightness"
            readonly property var outputs: Devices.brightnessOutputs(root.services.hyprland.state)
            SettingsRow {
                visible: brightnessCard.outputs.length === 0
                width: brightnessCard.width
                label: root.t("No displays found")
            }
            Repeater {
                model: brightnessCard.outputs
                delegate: SettingsRow {
                    id: outputRow
                    required property string modelData
                    width: brightnessCard.width
                    label: modelData
                    // The brightness scrubber only fills its parent, so the row names its width.
                    controlWidth: Metrics.settingsFieldWidth
                    // The bar window of each output owns its adapter; the page only borrows it. It is
                    // fetched once, because brightnessFor() may add an adapter and would loop a binding.
                    BrightnessControls {
                        id: outputBrightness
                        objectName: "settings-brightness-" + outputRow.modelData
                        width: parent ? parent.width : 240
                        brightness: null
                        services: root.services
                        compact: true
                        Component.onCompleted: outputBrightness.brightness = root.services.brightnessFor(outputRow.modelData)
                    }
                }
            }
        }
    }

    // Bluetooth reuses the control center's adapter service (services.quickSettings), so both places
    // switch, connect and pair through one queue of operations.
    readonly property var quick: services.quickSettings || null
    readonly property var quickValue: quick && quick.state && quick.state.value ? quick.state.value : ({})
    readonly property bool bluetoothOn: quickValue.bluetooth === true
    property string bluetoothRequest: ""
    property string bluetoothError: ""
    // The device a failed action belongs to, so its row shows the message ("" = the adapter row).
    property string bluetoothTarget: ""
    function runBluetooth(requestId, deviceId) {
        root.bluetoothError = "";
        root.bluetoothTarget = deviceId || "";
        root.bluetoothRequest = requestId || "";
    }
    Connections {
        target: root.quick
        function onCommandFinished(requestId, result) {
            if (requestId !== root.bluetoothRequest) return;
            root.bluetoothRequest = "";
            root.bluetoothError = result.ok ? "" : Devices.bluetoothError(result.reason, root.t);
        }
    }

    Component {
        id: bluetoothPanel
        SettingsRowCard {
            id: bluetoothCard
            objectName: "settings-panel-bluetooth"
            SettingsRow {
                width: bluetoothCard.width
                label: "Bluetooth"
                pending: root.bluetoothRequest !== ""
                error: root.bluetoothError !== "" && root.bluetoothTarget === ""
                errorText: error ? root.bluetoothError : ""
                PentadToggle {
                    objectName: "settings-bluetooth-toggle"
                    anchors.right: parent ? parent.right : undefined
                    implicitHeight: Metrics.controlSmall
                    accessibleName: "Bluetooth"
                    checked: root.bluetoothOn
                    pending: root.bluetoothRequest !== ""
                    pendingDescription: root.t("In progress")
                    requestedEnabled: root.quickValue.bluetoothAvailable === true && root.bluetoothRequest === ""
                    onToggled: {
                        root.runBluetooth(root.quick.toggleBluetooth());
                        checked = Qt.binding(function() { return root.bluetoothOn; });
                    }
                }
            }
            SettingsRow {
                visible: root.quickValue.bluetoothAvailable !== true
                width: bluetoothCard.width
                label: root.t("No Bluetooth adapter")
            }
        }
    }

    // A round icon-only action of a device row; its name shows as a hint and is read by screen readers.
    component DeviceAction: PentadButton {
        id: deviceAction
        property string hint: ""
        property string glyphFile: ""
        controlHeight: Metrics.controlSmall
        implicitWidth: Metrics.controlSmall
        iconSize: Metrics.panelIcon
        // One elevation step above the card, so the circle reads on it.
        restFill: Theme.tokens.surfaceOverlay
        iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/" + glyphFile)
        accessibleName: hint
        PentadHint {
            text: deviceAction.hint
            shown: deviceAction.hovered || deviceAction.visualFocus
        }
    }

    // One device row: its kind's icon and name, the battery when known, and icon actions that fit
    // its state (pair, connect or disconnect; forget for a paired device).
    component DeviceRow: SettingsRow {
        id: deviceRow
        // Set by the list from the row's key (components/KeyedRows.qml).
        property var modelData: ({ id: "", label: "" })
        readonly property var device: modelData
        readonly property var action: Devices.bluetoothAction(device)
        width: parent ? parent.width : 320
        label: device.label
        iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/" + Devices.bluetoothKindIcon(device.kind, device.label))
        iconColor: device.connected ? Theme.tokens.accent : Theme.tokens.textMuted
        pending: root.bluetoothRequest !== "" && root.bluetoothTarget === device.id
        error: root.bluetoothError !== "" && root.bluetoothTarget === device.id
        errorText: error ? root.bluetoothError : ""
        Row {
            spacing: Metrics.space2
            layoutDirection: Qt.RightToLeft
            width: parent ? parent.width : 160
            DeviceAction {
                objectName: "settings-bluetooth-action-" + deviceRow.device.id
                glyphFile: deviceRow.action.icon
                hint: deviceRow.action.label(root.t)
                pending: deviceRow.device.pairing
                requestedEnabled: root.bluetoothOn && root.bluetoothRequest === "" && !deviceRow.device.pairing
                onPressed: root.runBluetooth(deviceRow.device.paired
                    ? root.quick.toggleBluetoothDevice(deviceRow.device.id)
                    : root.quick.pairBluetoothDevice(deviceRow.device.id), deviceRow.device.id)
            }
            DeviceAction {
                visible: deviceRow.device.paired
                objectName: "settings-bluetooth-forget-" + deviceRow.device.id
                glyphFile: "delete-symbolic.svg"
                hint: root.t("Forget")
                requestedEnabled: root.bluetoothRequest === ""
                onPressed: root.runBluetooth(root.quick.forgetBluetoothDevice(deviceRow.device.id), deviceRow.device.id)
            }
            PentadText {
                visible: deviceRow.device.battery !== null
                anchors.verticalCenter: parent.verticalCenter
                text: deviceRow.device.battery + " %"
                color: Theme.tokens.textMuted
                font.features: { "tnum": 1 }
            }
        }
    }

    Component {
        id: bluetoothDevicesPanel
        SettingsRowCard {
            id: pairedCard
            objectName: "settings-panel-bluetooth-devices"
            readonly property var devices: Array.isArray(root.quickValue.bluetoothDevices) ? root.quickValue.bluetoothDevices : []
            SettingsRow {
                visible: pairedCard.devices.length === 0
                width: pairedCard.width
                label: root.t("No paired devices")
            }
            // Rows are kept by device, so a running search does not rebuild the rows on screen.
            KeyedRows {
                id: pairedRows
                items: pairedCard.devices
            }
            Repeater {
                model: pairedRows.model
                delegate: DeviceRow {
                    required property string key
                    modelData: pairedRows.item(key) || ({ id: key, label: "" })
                }
            }
        }
    }

    Component {
        id: bluetoothNearbyPanel
        SettingsRowCard {
            id: nearbyCard
            objectName: "settings-panel-bluetooth-nearby"
            readonly property var devices: Array.isArray(root.quickValue.bluetoothNearby) ? root.quickValue.bluetoothNearby : []
            // Scans only while this card exists, and only if it started the scan itself.
            property bool startedScan: false
            function syncScan() {
                if (root.bluetoothOn && !startedScan) startedScan = root.quick.setBluetoothDiscovering(true);
                else if (!root.bluetoothOn) startedScan = false;
            }
            // Deferred: starting a scan changes the adapter state this card is reading right now.
            Connections {
                target: root
                function onBluetoothOnChanged() { Qt.callLater(nearbyCard.syncScan); }
            }
            Component.onCompleted: Qt.callLater(syncScan)
            Component.onDestruction: if (startedScan) root.quick.setBluetoothDiscovering(false)
            SettingsRow {
                visible: nearbyCard.devices.length === 0
                width: nearbyCard.width
                label: !root.bluetoothOn ? root.t("Turn on Bluetooth to search")
                    : root.quickValue.bluetoothDiscovering === true ? root.t("Searching for devices…")
                    : root.t("No devices nearby")
            }
            // Rows are kept by device, so a running search does not rebuild the rows on screen.
            KeyedRows {
                id: nearbyRows
                items: nearbyCard.devices
            }
            Repeater {
                model: nearbyRows.model
                delegate: DeviceRow {
                    required property string key
                    modelData: nearbyRows.item(key) || ({ id: key, label: "" })
                }
            }
        }
    }
}
