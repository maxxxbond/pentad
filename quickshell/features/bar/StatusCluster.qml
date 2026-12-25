pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.system
import qs.theme
import "../../logic/audio.mjs" as AudioLogic
import "../../logic/device-batteries.mjs" as DeviceBatteries
import "../../logic/network.mjs" as NetworkLogic

Grid {
    id: root
    required property var services
    // On a side bar the icons stand under each other, without their percentages.
    property bool vertical: false
    signal activated()
    spacing: Metrics.statusGap
    rows: vertical ? -1 : 1
    columns: vertical ? 1 : -1
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    // Muted audio and a broken connection read as a dim error, on top of the slashed glyph.
    // Opaque on purpose: PentadIcon does not apply colour alpha reliably through its layer effect.
    readonly property color problemColor: Qt.tint(Theme.tokens.error, Qt.alpha(Theme.tokens.surface, 0.3))

    function activate() { activated(); }
    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }
    readonly property Item barItem: {
        let item = parent;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }

    Item {
        id: networkIndicator
        readonly property var networkState: root.services.network.state
        readonly property var indicator: NetworkLogic.networkIndicator(networkState)
        implicitWidth: Metrics.statusIcon
        implicitHeight: Metrics.statusIcon
        visible: true
        PentadIcon {
            anchors.fill: parent
            pixelSize: Metrics.statusIcon
            accessibleName: root.text("Network")
            source: Qt.resolvedUrl("../../assets/icons/" + networkIndicator.indicator.icon)
            color: networkIndicator.indicator.problem ? root.problemColor : Theme.tokens.textStrong
        }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onPressed: root.activate() }
        PentadToolTip {
            objectName: "network-tooltip"
            visible: networkMouse.containsMouse
            text: {
                const reason = networkIndicator.indicator.reason;
                if (reason === "unavailable") return root.text("Network unavailable");
                if (reason === "disconnected") return root.text("Disconnected");
                return networkIndicator.networkState.value.label || root.text("Connected");
            }
            detail: networkIndicator.indicator.reason === "no-internet"
                ? root.text("No internet access")
                : networkIndicator.indicator.reason === "portal" ? root.text("Sign-in required") : ""
        }
        MouseArea { id: networkMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
    }

    Repeater {
        model: ["output", "input"]
        delegate: Item {
            id: audioIndicator
            required property string modelData
            property real wheelRemainder: 0
            property string commandId: ""
            property string feedbackError: ""
            readonly property var audioState: root.services.audio.state
            readonly property bool available: audioState.kind === "ready"
            readonly property var device: available ? audioState.value[modelData] : null
            readonly property var devices: available ? audioState.value[modelData === "input" ? "inputs" : "outputs"] || [] : []
            readonly property alias menu: deviceMenu
            function openMenu() { if (available) deviceMenu.toggle(); }
            function select(id) {
                feedbackError = "";
                root.services.audio.contextualFeedbackUntil = Date.now() + 5000;
                commandId = root.services.audio.setDefault(modelData, id);
            }
            readonly property var indicator: AudioLogic.audioIndicator(modelData, device)
            implicitWidth: 24
            implicitHeight: root.vertical ? Metrics.statusIcon : Metrics.panelControl
            visible: true
            PentadIcon {
                anchors.centerIn: parent
                width: Metrics.statusIcon
                height: Metrics.statusIcon
                pixelSize: Metrics.statusIcon
                accessibleName: (audioIndicator.modelData === "input" ? root.text("Microphone") : root.text("Sound"))
                    + (audioIndicator.device ? " · " + audioIndicator.device.label
                        + (audioIndicator.device.muted ? " · " + root.text("Muted") : "") : "")
                source: Qt.resolvedUrl("../../assets/icons/" + audioIndicator.indicator.icon)
                color: audioIndicator.indicator.problem ? root.problemColor : Theme.tokens.textStrong
            }
            MouseArea {
                id: audioMouse
                objectName: "audio-indicator-" + modelData
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                onClicked: function(mouse) {
                    if (mouse.button === Qt.RightButton) { audioIndicator.openMenu(); return; }
                    audioIndicator.feedbackError = "";
                    root.services.audio.contextualFeedbackUntil = Date.now() + 5000;
                    audioTooltip.reveal(1);
                    audioIndicator.commandId = root.services.audio.toggleMute(audioIndicator.modelData);
                }
                onWheel: function(wheel) {
                    const rawSteps = wheel.angleDelta.y !== 0
                        ? wheel.angleDelta.y / 120 : wheel.pixelDelta.y / 40;
                    if (Math.sign(rawSteps) !== Math.sign(wheelRemainder)) wheelRemainder = 0;
                    wheelRemainder += rawSteps;
                    const wholeSteps = Math.trunc(wheelRemainder);
                    wheelRemainder -= wholeSteps;
                    if (wholeSteps) {
                        audioIndicator.feedbackError = "";
                        root.services.audio.contextualFeedbackUntil = Date.now() + 5000;
                        audioTooltip.reveal(wholeSteps);
                        audioIndicator.commandId = root.services.audio.cycleDefault(audioIndicator.modelData, wholeSteps);
                    }
                    wheel.accepted = true;
                }
                onExited: wheelRemainder = 0
                onEntered: audioIndicator.feedbackError = ""
            }
            Connections {
                target: root.services.audio
                function onCommandFinished(requestId, result) {
                    if (requestId !== audioIndicator.commandId) return;
                    audioIndicator.commandId = "";
                    root.services.audio.contextualFeedbackUntil = Date.now() + 250;
                    if (!result.ok) {
                        audioIndicator.feedbackError = result.reason === "unavailable"
                            ? "No other device available" : "Could not change audio";
                        audioTooltip.reveal(audioTooltip.direction);
                    }
                }
            }
            PentadToolTip {
                id: audioTooltip
                objectName: "audio-tooltip-" + audioIndicator.modelData
                visible: audioMouse.containsMouse && !audioMouse.pressed && !deviceMenu.opened
                sizeMode: "status"
                animateContent: false
                text: audioIndicator.device ? audioIndicator.device.label
                    : (audioIndicator.modelData === "input" ? "Microphone unavailable" : "Audio unavailable")
                detail: audioIndicator.feedbackError || (audioIndicator.device
                    ? Math.round((audioIndicator.device.requestedVolume ?? audioIndicator.device.volume) * 100) + "%"
                    : "")
            }
            AttachedPopover {
                id: deviceMenu
                objectName: "audio-device-menu-" + audioIndicator.modelData
                anchorItem: audioIndicator
                barItem: root.barItem
                manager: root.services.popups || null
                contentItem: Item {
                    implicitHeight: menuContent.height
                    implicitWidth: Math.max(audioIndicator.modelData === "output" ? 340 : 300, menuTitle.implicitWidth)
                    width: implicitWidth
                    Column {
                        id: menuContent
                        width: parent.width
                        spacing: Metrics.space1
                        // The level of the default device, with its own mute on the icon; the whole popup is the
                        // place to hear less of one thing and more of another.
                        PentadScrubber {
                            id: masterLevel
                            objectName: "audio-level-" + audioIndicator.modelData
                            readonly property bool isInput: audioIndicator.modelData === "input"
                            readonly property real level: audioIndicator.device
                                ? (audioIndicator.device.requestedVolume ?? audioIndicator.device.volume) : 0
                            width: parent.width
                            height: Metrics.controlLarge
                            relativeDrag: true
                            ticks: 0
                            from: 0
                            to: 1
                            stepSize: 0.01
                            wheelStepSize: 0.02
                            iconButton: true
                            iconButtonObjectName: "audio-mute-" + audioIndicator.modelData
                            iconButtonName: isInput
                                ? (muted ? root.text("Unmute microphone") : root.text("Mute microphone"))
                                : (muted ? root.text("Unmute output") : root.text("Mute output"))
                            onIconPressed: root.services.audio.toggleMute(audioIndicator.modelData)
                            muted: !!audioIndicator.device && audioIndicator.device.muted
                            iconSource: isInput
                                ? Qt.resolvedUrl("../../assets/icons/material/media/" + (muted ? "mic-off-symbolic.svg" : "mic-symbolic.svg"))
                                : Qt.resolvedUrl("../../assets/icons/material/" + (muted ? "volume-off-symbolic.svg" : "volume-up-symbolic.svg"))
                            label: isInput ? root.text("Microphone") : root.text("Volume")
                            valueKnown: !!audioIndicator.device
                            unknownDescription: root.text("Unknown")
                            valueText: audioIndicator.device ? Math.round(level * 100) + "%" : "—"
                            confirmedValue: audioIndicator.device ? audioIndicator.device.volume : NaN
                            accessibleName: isInput ? root.text("Microphone level")
                                : root.text("Output volume")
                            enabled: !!audioIndicator.device
                            onMoved: function(next) { root.services.audio.setVolume(audioIndicator.modelData, next) }
                            Binding {
                                target: masterLevel
                                property: "value"
                                value: masterLevel.level
                                when: !masterLevel.held
                                restoreMode: Binding.RestoreNone
                            }
                        }
                        PentadText {
                            id: menuTitle
                            width: parent.width
                            topPadding: Metrics.space2
                            role: "caption"
                            solid: true
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            color: Theme.tokens.textMuted
                            text: audioIndicator.modelData === "input"
                                ? root.text("Microphone") : root.text("Sound output")
                        }
                        PentadText {
                            width: parent.width
                            role: "caption"
                            visible: audioIndicator.devices.length === 0
                            text: root.text("No devices")
                        }
                        Repeater {
                            model: audioIndicator.devices
                            delegate: PentadButton {
                                required property var modelData
                                objectName: "audio-device-option"
                                width: menuContent.width
                                controlHeight: 28
                                checked: !!audioIndicator.device && modelData.id === audioIndicator.device.id
                                text: modelData.label
                                onClicked: { deviceMenu.close(); audioIndicator.select(modelData.id); }
                            }
                        }
                        // What each application plays, one capsule per stream; only for the output.
                        PentadText {
                            width: parent.width
                            topPadding: Metrics.space2
                            visible: audioIndicator.modelData === "output"
                            role: "caption"
                            solid: true
                            color: Theme.tokens.textMuted
                            text: root.text("Apps")
                        }
                        ApplicationMixer {
                            objectName: "audio-applications"
                            visible: audioIndicator.modelData === "output"
                            width: parent.width
                            height: visible ? implicitHeight : 0
                            services: root.services
                            consumerId: "bar-sound-popup"
                            presented: deviceMenu.opened
                            showHeader: false
                        }
                    }
                }
            }
        }
    }

    // A connected gamepad or headset: its kind and charge, so a controller never dies mid-match unseen.
    Repeater {
        id: deviceBatteries
        readonly property var deviceState: root.services.deviceBatteries ? root.services.deviceBatteries.state : null
        model: DeviceBatteries.barDevices(deviceState && deviceState.kind === "ready" ? deviceState.value.devices : [],
            !root.services.config || root.services.config.documents.layout.showDeviceBattery !== false)
        delegate: Item {
            id: deviceBattery
            required property var modelData
            readonly property bool low: DeviceBatteries.isLow(modelData)
            readonly property color ink: low ? root.problemColor : Theme.tokens.textStrong
            objectName: "device-battery-" + modelData.kind
            implicitWidth: Metrics.statusIcon + (root.vertical ? 0 : 2 + Math.ceil(devicePercent.implicitWidth))
            implicitHeight: Metrics.statusIcon
            PentadIcon {
                id: deviceIcon
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.statusIcon
                height: Metrics.statusIcon
                pixelSize: Metrics.statusIcon
                accessibleName: DeviceBatteries.summary(deviceBattery.modelData, root.text)
                source: Qt.resolvedUrl("../../assets/icons/material/devices/" + DeviceBatteries.kindIcon(deviceBattery.modelData.kind, deviceBattery.modelData.label))
                color: deviceBattery.ink
            }
            PentadText {
                id: devicePercent
                objectName: "device-battery-percent"
                visible: !root.vertical
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: deviceBattery.modelData.percent + "%"
                font.features: { "tnum": 1 }
                wrapMode: Text.NoWrap
                color: deviceBattery.ink
            }
            MouseArea { id: deviceMouse; cursorShape: Qt.PointingHandCursor; anchors.fill: parent; hoverEnabled: true; onPressed: root.activate() }
            PentadToolTip {
                objectName: "device-battery-tooltip"
                visible: deviceMouse.containsMouse
                text: DeviceBatteries.displayName(deviceBattery.modelData, root.text)
                detail: deviceBattery.modelData.charging
                    ? root.text("{percent}, charging", { percent: deviceBattery.modelData.percent + "%" })
                    : deviceBattery.modelData.percent + "%"
            }
        }
    }

    Item {
        id: batteryIndicator
        readonly property var powerState: root.services.power.state
        readonly property var battery: powerState.kind === "ready" ? powerState.value.battery : null
        // layout.showBatteryPercent puts the charge next to the icon, as GNOME and macOS can.
        readonly property bool showPercent: !root.vertical && !!root.services.config && root.services.config.documents.layout.showBatteryPercent === true
            && !!batteryIndicator.battery && batteryIndicator.battery.percent !== null
        implicitWidth: powerState.kind !== "ready" || battery
            ? Metrics.statusIcon + (batteryIndicator.showPercent ? 2 + Math.ceil(batteryPercent.implicitWidth) : 0) : 0
        implicitHeight: Metrics.statusIcon
        visible: powerState.kind !== "ready" || !!battery
        PentadText {
            id: batteryPercent
            objectName: "battery-percent"
            visible: batteryIndicator.showPercent
            anchors.right: batteryIndicator.right
            anchors.verticalCenter: batteryIndicator.verticalCenter
            text: batteryIndicator.showPercent ? Math.round(batteryIndicator.battery.percent) + "%" : ""
            font.features: { "tnum": 1 }
            wrapMode: Text.NoWrap
            color: Theme.tokens.textStrong
        }
        PentadIcon {
            width: Metrics.statusIcon
            height: Metrics.statusIcon
            pixelSize: Metrics.statusIcon
            accessibleName: !parent.battery || parent.battery.percent === null
                ? root.text("Battery charge unknown") : root.text("Battery {percent}%", { percent: Math.round(parent.battery.percent) })
            source: {
                const b = parent.battery;
                if (!b) return Qt.resolvedUrl("../../assets/icons/material/battery-unknown-symbolic.svg");
                if (b.state === "charging") return Qt.resolvedUrl("../../assets/icons/material/battery-charging-full-symbolic.svg");
                if (b.percent === null) return Qt.resolvedUrl("../../assets/icons/material/battery-unknown-symbolic.svg");
                if (b.percent < 15) return Qt.resolvedUrl("../../assets/icons/material/battery-1-bar-symbolic.svg");
                if (b.percent < 40) return Qt.resolvedUrl("../../assets/icons/material/battery-2-bar-symbolic.svg");
                if (b.percent < 65) return Qt.resolvedUrl("../../assets/icons/material/battery-3-bar-symbolic.svg");
                return Qt.resolvedUrl("../../assets/icons/material/battery-full-symbolic.svg");
            }
        }
        MouseArea { id: batteryMouse; cursorShape: Qt.PointingHandCursor; anchors.fill: parent; hoverEnabled: true; onPressed: root.activate() }
        PentadToolTip {
            objectName: "battery-tooltip"
            visible: batteryMouse.containsMouse
            text: batteryIndicator.battery && batteryIndicator.battery.percent !== null
                ? Math.round(batteryIndicator.battery.percent) + "%" : root.text("Battery unavailable")
        }
    }
}
