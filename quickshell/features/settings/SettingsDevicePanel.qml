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
    // The heading slot of the section around this panel (SettingsSection.accessorySlot). A power
    // switch goes there; without one it falls back to a row of its own.
    property Item headerSlot: null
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

    // The Wi-Fi switch sits on the section heading, and the control center's network list fills the
    // card. Off by the user's choice the switch says it all, so the card keeps only its heading.
    Component {
        id: wifiPanel
        SettingsRowCard {
            id: wifiCard
            objectName: "settings-panel-wifi"
            readonly property var network: root.services.network
            readonly property var adapter: network ? network.state : ({ kind: "unavailable" })
            readonly property bool wifiOn: adapter.kind === "ready" && adapter.value.wifiEnabled === true
            readonly property bool wifiPresent: adapter.kind === "ready"
                && (adapter.value.devices || []).some(function(device) { return device.type === "wifi"; })
            readonly property bool switchedOff: wifiPresent && adapter.value.wifiHardwareEnabled === true
                && adapter.value.wifiEnabled === false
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

            PentadToggle {
                objectName: "settings-wifi-toggle"
                parent: root.headerSlot ? root.headerSlot : wifiFallback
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
            // Outside a section (no heading to hold it) the switch keeps a row of its own.
            SettingsRow {
                visible: !root.headerSlot
                width: wifiCard.width
                label: "Wi-Fi"
                Row { id: wifiFallback }
            }
            PentadText {
                objectName: "settings-wifi-error"
                visible: wifiCard.toggleError !== ""
                x: Metrics.settingsRowInset
                width: wifiCard.width - 2 * Metrics.settingsRowInset
                bottomPadding: Metrics.space2
                text: wifiCard.toggleError
                role: "caption"
                color: Theme.tokens.error
            }
            // Switched off, the card is its heading: this keeps the card drawn, with the same air
            // under the heading as above it.
            Item {
                objectName: "settings-wifi-off"
                visible: wifiCard.switchedOff && !!root.headerSlot && wifiCard.toggleError === ""
                width: wifiCard.width
                implicitHeight: Metrics.space2
            }
            Item {
                visible: !wifiCard.switchedOff
                width: wifiCard.width
                implicitHeight: visible ? networkList.implicitHeight + Metrics.space2 + Metrics.space3 : 0
                NetworkControls {
                    id: networkList
                    objectName: "settings-wifi-list"
                    x: Metrics.settingsRowInset
                    y: Metrics.space2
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

    function deviceIcon(file) { return Qt.resolvedUrl("../../assets/icons/material/devices/" + file); }

    // The Bluetooth status card. Its switch sits on the section heading; the card shows the adapter's
    // state and who is connected, the way the Network page's status card does.
    Component {
        id: bluetoothPanel
        SettingsRowCard {
            id: bluetoothCard
            objectName: "settings-panel-bluetooth"
            readonly property var view: Devices.bluetoothOverview(root.quickValue, root.t)
            readonly property bool adapterError: root.bluetoothError !== "" && root.bluetoothTarget === ""

            PentadToggle {
                objectName: "settings-bluetooth-toggle"
                parent: root.headerSlot ? root.headerSlot : bluetoothFallback
                visible: root.quickValue.bluetoothAvailable === true
                implicitHeight: Metrics.controlSmall
                accessibleName: "Bluetooth"
                checked: root.bluetoothOn
                pending: root.bluetoothRequest !== "" && root.bluetoothTarget === ""
                pendingDescription: root.t("In progress")
                requestedEnabled: root.quickValue.bluetoothAvailable === true && root.bluetoothRequest === ""
                onToggled: {
                    root.runBluetooth(root.quick.toggleBluetooth());
                    checked = Qt.binding(function() { return root.bluetoothOn; });
                }
            }
            // Outside a section (no heading to hold it) the switch keeps a row of its own.
            SettingsRow {
                visible: !root.headerSlot
                width: bluetoothCard.width
                label: "Bluetooth"
                Row { id: bluetoothFallback }
            }
            Item {
                width: bluetoothCard.width
                implicitHeight: 72
                Accessible.role: Accessible.StaticText
                Accessible.name: bluetoothCard.view.title + ": " + bluetoothCard.view.subtitle
                Rectangle {
                    id: badge
                    x: Metrics.space4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    radius: Metrics.radiusPill
                    color: Theme.tokens.surfaceOverlay
                    PentadIcon {
                        anchors.centerIn: parent
                        source: root.deviceIcon(bluetoothCard.view.icon)
                        pixelSize: Metrics.menuActionIcon
                        color: bluetoothCard.view.tone === "on" ? Theme.tokens.accent : Theme.tokens.textMuted
                    }
                }
                Column {
                    anchors.left: badge.right
                    anchors.leftMargin: Metrics.space3
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space4
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        objectName: "bluetooth-overview-title"
                        width: parent.width
                        text: bluetoothCard.view.title
                        role: "section"
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        solid: true
                    }
                    PentadText {
                        objectName: "bluetooth-overview-subtitle"
                        width: parent.width
                        text: bluetoothCard.view.subtitle
                        role: "caption"
                        color: Theme.tokens.textMuted
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        solid: true
                    }
                }
            }
            PentadText {
                objectName: "settings-bluetooth-error"
                visible: bluetoothCard.adapterError
                x: Metrics.settingsRowInset
                width: bluetoothCard.width - 2 * Metrics.settingsRowInset
                bottomPadding: Metrics.space3
                text: root.bluetoothError
                role: "caption"
                color: Theme.tokens.error
            }
        }
    }

    // One line of a device list: icon, name over state, trailing actions and an error under it. The
    // row itself does nothing, so it takes no hover or focus; its buttons do. Empty lists use the
    // same line, so an empty card keeps the rhythm of a full one.
    component DeviceLine: Item {
        id: line
        property url iconSource: ""
        property color iconColor: Theme.tokens.textMuted
        property string title: ""
        property string subtitle: ""
        property string errorText: ""
        default property alias trailing: lineTrailing.data
        width: parent ? parent.width : 320
        implicitHeight: lineRow.height + Metrics.space2 + (lineError.visible ? lineError.height + Metrics.space2 : 0)
        Accessible.role: Accessible.Grouping
        Accessible.name: title

        // A hairline above every line but the first, on the rows' inset.
        Rectangle {
            visible: line.y >= 1
            x: Metrics.settingsRowInset
            width: parent.width - 2 * Metrics.settingsRowInset
            height: 1
            color: Theme.tokens.outline
        }
        PentadListRow {
            id: lineRow
            x: Metrics.space1
            y: Metrics.space1
            width: parent.width - 2 * Metrics.space1
            hoverEnabled: false
            focusPolicy: Qt.NoFocus
            Accessible.role: Accessible.StaticText
            iconSource: line.iconSource
            iconColor: line.iconColor
            title: line.title
            subtitle: line.subtitle
            Row {
                id: lineTrailing
                spacing: Metrics.space2
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            }
        }
        PentadText {
            id: lineError
            visible: line.errorText !== ""
            x: Metrics.space4 + Metrics.statusIcon + Metrics.space3
            y: lineRow.y + lineRow.height
            width: parent.width - x - Metrics.space4
            text: line.errorText
            role: "caption"
            color: Theme.tokens.error
        }
    }

    // A device: its kind's icon (accent while connected), name over state, and text actions that fit
    // its state: Pair for a found device; Connect or Disconnect and Forget for a paired one.
    component DeviceRow: DeviceLine {
        id: deviceRow
        // Set by the list from the row's key (components/KeyedRows.qml).
        property var modelData: ({ id: "", label: "" })
        readonly property var device: modelData
        readonly property var action: Devices.bluetoothAction(device)
        readonly property bool busy: root.bluetoothRequest !== "" && root.bluetoothTarget === device.id
        objectName: "settings-bluetooth-device-" + device.id
        title: device.label
        subtitle: Devices.bluetoothDeviceSubtitle(device, root.t)
        iconSource: root.deviceIcon(Devices.bluetoothKindIcon(device.kind, device.label))
        iconColor: device.connected ? Theme.tokens.accent : Theme.tokens.textMuted
        errorText: root.bluetoothError !== "" && root.bluetoothTarget === device.id ? root.bluetoothError : ""
        PentadButton {
            visible: deviceRow.device.paired === true
            objectName: "settings-bluetooth-forget-" + deviceRow.device.id
            variant: "quiet"
            text: root.t("Forget")
            controlHeight: Metrics.controlSmall
            accessibleName: root.t("Forget {name}", { name: deviceRow.device.label })
            requestedEnabled: root.bluetoothRequest === ""
            onClicked: root.runBluetooth(root.quick.forgetBluetoothDevice(deviceRow.device.id), deviceRow.device.id)
        }
        PentadButton {
            objectName: "settings-bluetooth-action-" + deviceRow.device.id
            text: deviceRow.action.label(root.t)
            controlHeight: Metrics.controlSmall
            pending: deviceRow.device.pairing === true || (deviceRow.busy && deviceRow.device.paired === true)
            requestedEnabled: root.bluetoothOn && root.bluetoothRequest === "" && deviceRow.device.pairing !== true
            onClicked: root.runBluetooth(deviceRow.device.paired
                ? root.quick.toggleBluetoothDevice(deviceRow.device.id)
                : root.quick.pairBluetoothDevice(deviceRow.device.id), deviceRow.device.id)
        }
    }

    Component {
        id: bluetoothDevicesPanel
        SettingsRowCard {
            id: pairedCard
            objectName: "settings-panel-bluetooth-devices"
            readonly property var devices: Array.isArray(root.quickValue.bluetoothDevices) ? root.quickValue.bluetoothDevices : []
            DeviceLine {
                objectName: "settings-bluetooth-paired-empty"
                visible: pairedCard.devices.length === 0
                iconSource: root.deviceIcon("bluetooth-symbolic.svg")
                title: root.t("No paired devices yet")
                subtitle: root.t("Pair headphones, a mouse or a phone from Nearby devices.")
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
            readonly property bool searching: root.bluetoothOn && root.quickValue.bluetoothDiscovering === true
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

            // A running search is a quiet ring and a word on the heading, so the list below stays still.
            Row {
                objectName: "settings-bluetooth-searching"
                parent: root.headerSlot ? root.headerSlot : nearbyCard
                visible: nearbyCard.searching && !!root.headerSlot
                spacing: Metrics.space2
                PentadProgressRing {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.panelIcon
                    height: Metrics.panelIcon
                    running: parent.visible
                    accessibleName: root.t("Searching for devices…")
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.t("Searching…")
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
            }
            DeviceLine {
                objectName: "settings-bluetooth-nearby-empty"
                visible: nearbyCard.devices.length === 0
                iconSource: root.deviceIcon("bluetooth-symbolic.svg")
                title: !root.bluetoothOn ? root.t("Bluetooth is off")
                    : nearbyCard.searching ? root.t("Searching for devices…")
                    : root.t("No devices nearby")
                subtitle: !root.bluetoothOn ? root.t("Turn it on to search for devices.")
                    : root.t("Put the device in pairing mode to see it here.")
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
