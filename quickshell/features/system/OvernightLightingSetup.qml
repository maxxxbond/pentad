pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/overnight.mjs" as Night

// The notice opens the same optional setup as the Lighting panel, rather than a list
// of manufacturer packages. Only one lighting adapter can own the next night.
Column {
    id: root
    required property var services
    readonly property var night: services.overnight
    readonly property var lighting: services.lighting
    readonly property bool available: !!night && !!lighting && typeof night.selectLightingProvider === "function"
    readonly property string provider: available ? night.lightingProvider : "auto"
    readonly property bool genericPresent: available && (night.lightingInventory?.openrgb === true || lighting.installedProviders?.openrgb === true)
    readonly property bool genericMissing: available && !genericPresent && (night.lightingInventory?.openrgb === false
        || night.lightingProblems?.openrgb === "OpenRGB not installed")
    readonly property bool hasDevices: available && lighting.connected && lighting.devices.length > 0
    readonly property bool hasRazerEvidence: available && night.razerEvidence === "present"
    readonly property bool razerMissing: available && night.lightingProblems?.razer === "OpenRazer not installed"
        && !lighting.installedProviders?.razer
    readonly property bool enabledNext: provider !== "none"
    readonly property bool configuredNext: available && (provider === "openrgb" || provider === "razer"
        || (provider === "auto" && (Night.chooseLightingAdapter(night.settings, night.lightingInventory).required
            || night.current?.applied?.razer === true)))
    property string connectionError: ""
    property bool expanded: false
    property bool advanced: false
    property string vendorSelection: "detected"
    readonly property var vendorChoices: [{label:t("Detected manufacturers"), value:"detected"}]
        .concat(Night.lightingVendors.map(v=>({label:v.label,value:v.id})))
    readonly property var vendorSuggestions: Night.lightingVendorSuggestions(night?.lightingInventory,vendorSelection)
    visible: available
    spacing: Metrics.space2
    objectName: "overnight-lighting-setup"
    function t(source, args) { return services.text(source, args); }

    function glyph(name) { return Qt.resolvedUrl("../../assets/icons/material/" + name + ".svg"); }

    component GroupCard: Rectangle {
        width: root.width
        height: contentColumn.implicitHeight + 2 * Metrics.space4
        radius: Metrics.radiusLarge
        color: Theme.tokens.surfaceRaised
        default property alias content: contentColumn.data
        Column {
            id: contentColumn
            x: Metrics.space4
            y: Metrics.space4
            width: Math.max(1,parent.width-2*x)
            spacing: Metrics.space2
        }
    }

    // One concise entry; the setup and advanced guides are separate surfaces, never nested.
    GroupCard {
        objectName: "overnight-rgb-card"
        Row {
            id: rgbHeader
            width: parent.width
            spacing: Metrics.space3
            Rectangle {
                width: 40; height: 40; radius: Metrics.radiusMedium
                color: Qt.alpha(Theme.tokens.accent, 0.13)
                PentadIcon {
                    anchors.centerIn: parent
                    source: root.glyph("lighting-symbolic")
                    pixelSize: Metrics.statusIcon
                    color: Theme.tokens.accent
                }
            }
            Column {
                width: Math.max(1,rgbHeader.width-40-rgbHeader.spacing)
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    role: "section"
                    text: root.t("RGB devices")
                }
                PentadText {
                    width: parent.width
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WordWrap
                    text: !root.enabledNext ? root.t("Skipped next night")
                        : root.hasDevices ? root.t("{count} detected", {count:root.lighting.devices.length})
                        : root.provider === "razer" && root.night.lightingProblems?.razer ? root.t(root.night.lightingProblems.razer)
                        : root.night.lightingProblems?.openrgb ? root.t(root.night.lightingProblems.openrgb)
                        : root.t("No compatible device confirmed")
                }
            }
        }
        Flow {
            width: parent.width
            spacing: Metrics.space2
            PentadButton {
                objectName: "overnight-setup-rgb"
                text: root.expanded && !root.advanced ? root.t("Close") : root.t("Set up")
                variant: "primary"
                requestedEnabled: root.available && root.lighting.writableSession
                onClicked: {
                    if (root.advanced) {
                        root.advanced = false;
                        root.expanded = true;
                    } else {
                        root.expanded = !root.expanded;
                        if (root.expanded && root.provider === "razer") root.advanced = true;
                    }
                    if (root.expanded && root.night.lightingInventory?.openrgb === null)
                        root.night.inspectLighting();
                }
            }
            PentadButton {
                objectName: "overnight-choice-rgb"
                visible: root.configuredNext || !root.enabledNext
                text: root.enabledNext ? root.t("Skip next night") : root.t("Enable next night")
                variant: "quiet"
                requestedEnabled: root.available && root.lighting.writableSession && !root.night.lightingPolicyRequest
                onClicked: root.night.selectLightingProvider(root.enabledNext ? "none" : "auto")
            }
        }
    }

    GroupCard {
        visible: root.expanded && !root.advanced
        Row {
            id: providerHeader
            width: parent.width
            spacing: Metrics.space2
            PentadText {
                width: Math.max(1,providerHeader.width-providerStatus.implicitWidth-providerHeader.spacing)
                role: "section"
                text: "OpenRGB"
            }
            PentadText {
                id: providerStatus
                anchors.verticalCenter: parent.verticalCenter
                role: "caption"
                color: Theme.tokens.textMuted
                text: root.genericPresent ? root.t("Installed") : root.genericMissing ? root.t("Not installed") : root.t("Unknown")
            }
        }
        PentadText {
            width: parent.width
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.WordWrap
            text: root.t("One controller for supported RGB devices.")
        }
        Flow {
            width: parent.width
            spacing: Metrics.space2
            PentadButton {
                objectName: "overnight-check-rgb"
                text: root.night.checkingLighting ? root.t("Checking…") : root.t("Check devices")
                requestedEnabled: !root.night.checkingLighting
                onClicked: root.night.inspectLighting()
            }
            PentadButton {
                text: root.t("Supported devices")
                variant: "quiet"
                onClicked: Qt.openUrlExternally("https://openrgb.org/devices.html")
            }
        }
        Column {
            width: parent.width
            spacing: Metrics.space2
            visible: root.genericPresent || root.genericMissing
            PentadToggle {
                id: compatible
                width: parent.width
                objectName: "overnight-compatible-openrgb"
                visible: !root.hasDevices
                text: root.t("My device is supported")
                onVisibleChanged: if (!visible) checked = false
            }
            PentadButton {
                objectName: "overnight-install-openrgb"
                visible: root.genericMissing
                width: parent.width
                text: root.lighting.installingProvider === "openrgb" ? root.t("Installing…") : root.t("Install OpenRGB")
                variant: "primary"
                pending: root.lighting.installingProvider === "openrgb"
                requestedEnabled: (root.hasDevices || compatible.checked) && !root.lighting.installingProvider
                onClicked: root.lighting.installOvernightProvider("openrgb", root.hasDevices || compatible.checked)
            }
            Flow {
                width: parent.width
                spacing: Metrics.space2
                visible: root.genericPresent
                PentadButton {
                    objectName: "lighting-connect"
                    visible: !root.lighting.connected
                    text: root.lighting.busy ? root.t("Connecting…") : root.connectionError !== ""
                        ? root.t("Retry") : root.t("Connect")
                    variant: "primary"
                    requestedEnabled: root.lighting.writableSession && !root.lighting.busy
                    onClicked: root.lighting.connectLighting()
                }
                PentadButton {
                    objectName: "overnight-open-openrgb"
                    text: root.t("Open OpenRGB")
                    variant: "quiet"
                    onClicked: root.lighting.openOpenRgb()
                }
            }
            PentadText {
                width: parent.width
                visible: root.connectionError !== "" && !root.lighting.connected
                role: "caption"
                wrapMode: Text.WordWrap
                color: Theme.tokens.textMuted
                text: root.connectionError
            }
            PentadText {
                visible: root.genericPresent
                width: parent.width
                wrapMode: Text.WordWrap
                role: "caption"
                color: Theme.tokens.textMuted
                text: root.t("Save {night} and {day} profiles in OpenRGB.",
                    {night: root.night.settings.openrgb.start, day: root.night.settings.openrgb.end})
            }
            PentadButton {
                objectName: "overnight-use-openrgb"
                visible: root.genericPresent && root.provider !== "openrgb"
                width: parent.width
                text: root.t("Use profiles next night")
                requestedEnabled: (root.hasDevices || compatible.checked) && !root.night.lightingPolicyRequest
                onClicked: root.night.selectLightingProvider("openrgb")
            }
            PentadText {
                visible: root.provider === "openrgb" && root.genericPresent
                width: parent.width
                role: "caption"
                color: Theme.tokens.textMuted
                text: root.t("Profiles selected for the next night")
            }
        }
        PentadText {
            width: parent.width
            visible: root.night.lightingPolicyError === true || !!root.lighting.installError
            text: root.night.lightingPolicyError === true ? root.t("Not saved")
                : root.t("Install failed. Check your package manager and try again.")
            role: "caption"
            wrapMode: Text.WordWrap
            color: Theme.tokens.error
        }
    }

    PentadButton {
        visible: root.expanded
        width: parent.width
        text: root.advanced ? root.t("Back to setup") : root.t("Advanced tools")
        variant: "quiet"
        leadingIcon: root.glyph("tools/tune-symbolic")
        objectName:"overnight-advanced"
        onClicked: root.advanced = !root.advanced
    }

    GroupCard {
        visible: root.expanded && root.advanced
        PentadComboBox {
            id: vendorChoice
            width: parent.width
            objectName: "overnight-manufacturer"
            model: root.vendorChoices
            textRole: "label"
            valueRole: "value"
            currentIndex: root.vendorChoices.findIndex(v=>v.value===root.vendorSelection)
            accessibleName: root.t("Manufacturer")
            onActivated: function(index) { root.vendorSelection = root.vendorChoices[index].value; }
        }
        PentadText {
            width: parent.width
            role: "caption"
            wrapMode: Text.WordWrap
            color: Theme.tokens.textMuted
            text: root.t("Guides only · model support varies")
        }
        PentadText {
            visible: root.vendorSuggestions.length === 0
            width: parent.width
            role: "caption"
            wrapMode: Text.WordWrap
            color: Theme.tokens.textMuted
            text: root.t("Choose a manufacturer if your device is not detected.")
        }
        Repeater {
            model: root.vendorSuggestions.filter(v=>v.tools.length>0)
            delegate: Column {
                id: vendor
                required property var modelData
                width: root.width-2*Metrics.space4
                spacing: Metrics.space2
                Repeater {
                    model: vendor.modelData.tools
                    delegate: Row {
                        id: tool
                        required property var modelData
                        width: vendor.width
                        spacing: Metrics.space2
                        Rectangle {
                            width: 34; height: 34; radius: Metrics.radiusMedium
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.tokens.layerWell
                            PentadIcon {
                                anchors.centerIn: parent
                                pixelSize: Metrics.exposedIcon
                                color: Theme.tokens.textMuted
                                source: root.glyph(vendor.modelData.id === "steelseries" ? "devices/mouse-symbolic"
                                    : vendor.modelData.id === "nzxt" || vendor.modelData.id === "board" ? "developer-board-symbolic"
                                    : "devices/keyboard-symbolic")
                            }
                        }
                        Column {
                            width: Math.max(1,tool.width-34-guide.width-2*tool.spacing)
                            spacing: Metrics.space1
                            PentadText {
                                width: parent.width
                                role:"body"
                                font.weight: Font.DemiBold
                                text: vendor.modelData.label + " · " + tool.modelData.name
                            }
                            PentadText {
                                width:parent.width; role:"caption"; wrapMode:Text.WordWrap; color:Theme.tokens.textMuted
                                text: root.t(tool.modelData.detail)
                            }
                            PentadText {
                                width:parent.width; role:"caption"; wrapMode:Text.WordWrap; color:Theme.tokens.textMuted
                                text: vendor.modelData.detected ? root.t("Vendor detected · model unverified")
                                    : root.t("Not detected · verify your model")
                            }
                        }
                        PentadButton {
                            id:guide
                            anchors.verticalCenter:parent.verticalCenter
                            text: root.t("Guide")
                            variant: "quiet"
                            onClicked: Qt.openUrlExternally(tool.modelData.url)
                        }
                    }
                }
            }
        }
    }

    GroupCard {
        visible: root.expanded && root.advanced && (root.provider === "razer" || root.vendorSelection === "razer"
            || (root.vendorSelection === "detected" && root.hasRazerEvidence))
        PentadText {
            width: parent.width
            role: "section"
            text: root.t("Razer adapter")
        }
        PentadText {
            width: parent.width
            role: "caption"
            wrapMode: Text.WordWrap
            color: Theme.tokens.textMuted
            text: root.hasRazerEvidence ? root.t("Vendor detected · model unverified")
                : root.t("Use only for a supported Razer device.")
        }
        PentadButton {
            objectName: "overnight-use-razer"
            text: root.provider === "razer" ? root.t("Use automatic selection") : root.t("Use Razer adapter next night")
            requestedEnabled: !root.night.lightingPolicyRequest
            onClicked: root.night.selectLightingProvider(root.provider === "razer" ? "auto" : "razer")
        }
        Flow {
            width: parent.width
            visible: root.provider === "razer"
            spacing: Metrics.space2
            PentadButton {
                text: root.night.checkingRazer ? root.t("Checking…") : root.t("Check again")
                requestedEnabled: !root.night.checkingRazer
                onClicked: root.night.checkRazer()
            }
            PentadButton {
                text: root.t("OpenRazer setup")
                variant: "quiet"
                onClicked: Qt.openUrlExternally("https://openrazer.github.io/")
            }
        }
        Column {
            width: parent.width
            spacing: Metrics.space2
            visible: root.provider === "razer" && root.razerMissing
            PentadToggle {
                id: razorCompatible
                width: parent.width
                text: root.t("My device is supported")
                onVisibleChanged: if (!visible) checked = false
            }
            PentadButton {
                width: parent.width
                text: root.lighting.installingProvider === "razer" ? root.t("Installing…") : root.t("Install OpenRazer")
                variant: "primary"
                pending: root.lighting.installingProvider === "razer"
                requestedEnabled: razorCompatible.checked && !root.lighting.installingProvider
                onClicked: root.lighting.installOvernightProvider("razer",razorCompatible.checked)
            }
            PentadText {
                width: parent.width
                role: "caption"
                wrapMode: Text.WordWrap
                color: Theme.tokens.textMuted
                text: root.t("OpenRazer also needs its kernel driver and user permissions.")
            }
        }
    }
}
