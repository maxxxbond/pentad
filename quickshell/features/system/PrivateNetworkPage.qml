pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/network-instrument.mjs" as Instrument

// The control centre's VPN page, opened on demand from the network page or the VPN tile: Tailscale as
// a first-class card (switch, this computer's address, exit node, the devices of the tailnet), then
// every other private network: NetworkManager VPN and WireGuard profiles, Mullvad, NetBird and
// Cloudflare WARP. A program that is not installed is simply not listed.
Column {
    id: root
    required property var services
    readonly property var privateNetworks: services.privateNetworks
    readonly property var status: privateNetworks ? privateNetworks.status : null
    readonly property var tailscale: status ? status.tailscale : null
    readonly property bool tailscaleOn: !!tailscale && tailscale.active === true
    readonly property var quickValue: services.quickSettings.state.kind === "ready" ? services.quickSettings.state.value : ({})
    readonly property var nmProfiles: (quickValue.vpns || []).filter(function(item) { return item.kind !== "tailscale"; })
    readonly property var others: Instrument.otherProviders(status, services.text)
    readonly property bool readOnly: !privateNetworks || privateNetworks.safeMode || privateNetworks.preview
    property bool exitPickerOpen: false
    property bool allPeers: false
    // Now, for "last seen"; refreshed with every status read.
    property real now: Date.now()
    signal trayscaleRequested()
    spacing: Metrics.space2

    onVisibleChanged: if (privateNetworks) { if (visible) privateNetworks.acquire(root); else privateNetworks.release(root); }
    Component.onCompleted: if (privateNetworks && visible) privateNetworks.acquire(root)
    Component.onDestruction: if (privateNetworks) privateNetworks.release(root)
    onStatusChanged: now = Date.now()
    onTailscaleOnChanged: if (!tailscaleOn) exitPickerOpen = false

    component Caption: PentadText {
        x: Metrics.space4
        width: parent ? parent.width - 2 * Metrics.space4 : 0
        topPadding: Metrics.space2
        role: "caption"
        color: Theme.tokens.textMuted
        elide: Text.ElideRight
    }

    component Peer: Item {
        id: peer
        required property var modelData
        width: parent ? parent.width : 0
        height: 52
        opacity: modelData.online ? 1 : 0.55
        Accessible.role: Accessible.StaticText
        Accessible.name: modelData.name + ", " + detail.text
        Rectangle {
            id: well
            x: Metrics.space4
            width: 32
            height: 32
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.tokens.surfaceRaised
            PentadIcon {
                anchors.centerIn: parent
                source: Qt.resolvedUrl("../../assets/icons/material/" + Instrument.peerIcon(peer.modelData.os))
                pixelSize: Metrics.exposedIcon
                color: Theme.tokens.text
                Accessible.ignored: true
            }
            Rectangle {
                x: 23
                y: 23
                width: 10
                height: 10
                radius: height / 2
                color: peer.modelData.online ? Theme.tokens.success : Theme.tokens.textFaint
                border.width: 2
                border.color: Theme.tokens.surfaceOverlay
            }
        }
        Column {
            x: well.x + well.width + Metrics.space3
            width: Math.max(0, copy.x - x - Metrics.space2)
            anchors.verticalCenter: parent.verticalCenter
            PentadText { width: parent.width; text: peer.modelData.name; solid: true; elide: Text.ElideRight }
            PentadText {
                id: detail
                width: parent.width
                text: root.privateNetworks.copied !== "" && root.privateNetworks.copied === peer.modelData.ip
                    ? root.services.text("Copied")
                    : Instrument.peerDetail(peer.modelData, root.now, root.services.text, root.services.plural)
                role: "caption"
                solid: true
                color: root.privateNetworks.copied === peer.modelData.ip && peer.modelData.ip !== ""
                    ? Theme.tokens.accent : Theme.tokens.textMuted
                elide: Text.ElideRight
                font.features: { "tnum": 1 }
            }
        }
        PentadButton {
            id: copy
            x: parent.width - width - 6
            anchors.verticalCenter: parent.verticalCenter
            visible: peer.modelData.ip !== ""
            width: 36
            controlHeight: 36
            restFill: "transparent"
            iconSource: Qt.resolvedUrl("../../assets/icons/material/screenshot/content-copy-symbolic.svg")
            iconSize: Metrics.panelIcon
            ink: Theme.tokens.textMuted
            accessibleName: root.services.text("Copy the address of {name}", { name: peer.modelData.name })
            onPressed: root.privateNetworks.copyText(peer.modelData.ip)
        }
    }

    // Tailscale.
    Rectangle {
        visible: !!root.tailscale
        width: root.width
        height: tailscaleColumn.implicitHeight + Metrics.space2
        radius: Metrics.radiusMedium
        color: Theme.tokens.surfaceOverlay
        Column {
            id: tailscaleColumn
            y: Metrics.space1
            width: parent.width
            Item {
                width: parent.width
                height: 56
                Rectangle {
                    id: tailscaleDisc
                    x: Metrics.space4
                    width: 32
                    height: 32
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.tailscaleOn ? Theme.tokens.accent : Theme.tokens.surfaceRaised
                    PentadIcon {
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl("../../assets/icons/material/network/vpn-lock-symbolic.svg")
                        pixelSize: Metrics.exposedIcon
                        color: root.tailscaleOn ? Theme.tokens.onAccent : Theme.tokens.text
                        Accessible.ignored: true
                    }
                }
                Column {
                    x: tailscaleDisc.x + tailscaleDisc.width + Metrics.space3
                    width: Math.max(0, tailscaleAction.x - x - Metrics.space2)
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText { width: parent.width; text: "Tailscale"; solid: true; font.weight: Font.Medium }
                    PentadText {
                        width: parent.width
                        text: Instrument.tailscaleCaption(root.tailscale, root.services.text)
                        role: "caption"
                        solid: true
                        color: Theme.tokens.textMuted
                        elide: Text.ElideRight
                    }
                }
                Item {
                    id: tailscaleAction
                    x: parent.width - width - Metrics.space4
                    width: signIn.visible ? signIn.width : tailscaleToggle.width
                    height: parent.height
                    PentadToggle {
                        id: tailscaleToggle
                        visible: !signIn.visible
                        anchors.verticalCenter: parent.verticalCenter
                        height: 36
                        text: ""
                        accessibleName: root.tailscaleOn ? root.services.text("Turn off Tailscale") : root.services.text("Turn on Tailscale")
                        checkable: false
                        checked: root.tailscaleOn
                        pending: root.privateNetworks.busy === "tailscale"
                        requestedEnabled: !root.readOnly && root.privateNetworks.busy === ""
                            && !!root.tailscale && root.tailscale.state !== "unavailable"
                        onClicked: root.privateNetworks.setActive("tailscale", !root.tailscaleOn)
                    }
                    PentadButton {
                        id: signIn
                        visible: !!root.tailscale && root.tailscale.state === "needs-login"
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: 32
                        restFill: Theme.tokens.surfaceRaised
                        text: root.services.text("Sign in")
                        requestedEnabled: !root.readOnly
                        onPressed: {
                            if (root.services.desktop && root.services.desktop.tailscaleAvailable === true) root.trayscaleRequested();
                            else root.privateNetworks.setActive("tailscale", true);
                        }
                    }
                }
            }
            NetworkFactRow {
                visible: root.tailscaleOn && root.tailscale.ip !== ""
                width: parent.width
                services: root.services
                label: root.services.text("This computer")
                value: root.tailscale ? root.tailscale.ip : ""
            }
            // The exit node as one row that opens its picker in place: label, current choice, chevron.
            AbstractButton {
                id: exitRow
                visible: root.tailscaleOn
                width: parent.width
                height: 40
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                enabled: !root.readOnly && root.privateNetworks.busy === ""
                readonly property string choice: root.privateNetworks.busy === "tailscale" ? root.services.text("Working…")
                    : Instrument.exitNodeName(root.tailscale, root.services.text)
                Accessible.role: Accessible.Button
                Accessible.name: root.services.text("Exit node: {name}", { name: choice })
                onClicked: root.exitPickerOpen = !root.exitPickerOpen
                background: Rectangle {
                    radius: Metrics.radiusMedium
                    color: exitRow.down || exitRow.hovered ? Theme.tokens.surfaceRaised : "transparent"
                    border.width: exitRow.activeFocus && exitRow.focusReason === Qt.TabFocusReason ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                contentItem: Item {
                    opacity: exitRow.enabled ? 1 : Metrics.stateDisabled
                    PentadText {
                        x: Metrics.space4
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.services.text("Exit node")
                        color: Theme.tokens.textMuted
                    }
                    PentadText {
                        x: exitChevron.x - Metrics.space1 - width
                        width: Math.min(implicitWidth, parent.width * 0.55)
                        anchors.verticalCenter: parent.verticalCenter
                        text: exitRow.choice
                        elide: Text.ElideRight
                    }
                    PentadChevron {
                        id: exitChevron
                        x: parent.width - Metrics.space3 - width
                        anchors.verticalCenter: parent.verticalCenter
                        direction: root.exitPickerOpen ? "up" : "down"
                        engaged: exitRow.hovered || exitRow.activeFocus
                    }
                }
            }
            Column {
                visible: root.tailscaleOn && root.exitPickerOpen
                width: parent.width
                Repeater {
                    model: root.tailscaleOn && root.exitPickerOpen ? Instrument.exitNodeOptions(root.tailscale, root.services.text) : []
                    delegate: SelectorOption {
                        required property var modelData
                        width: tailscaleColumn.width
                        text: modelData.name
                        selected: modelData.selected
                        iconSource: Qt.resolvedUrl("../../assets/icons/material/network/public-symbolic.svg")
                        subtitle: modelData.ip === "" ? root.services.text("Traffic goes out here")
                            : modelData.online ? modelData.ip : root.services.text("Offline")
                        enabled: !root.readOnly && root.privateNetworks.busy === "" && (modelData.online || modelData.ip === "")
                        onPressed: {
                            root.exitPickerOpen = false;
                            if (!modelData.selected) root.privateNetworks.setExitNode(modelData.ip);
                        }
                    }
                }
            }
            Rectangle {
                visible: root.tailscaleOn && root.tailscale.peers.length > 0
                x: Metrics.space4
                width: parent.width - 2 * Metrics.space4
                height: 1
                color: Theme.tokens.outline
            }
            Caption {
                visible: root.tailscaleOn && root.tailscale.peers.length > 0
                text: root.tailscale ? root.services.text("Devices · {online} of {count} online",
                    { online: root.tailscale.online, count: root.tailscale.peerCount }) : ""
            }
            Repeater {
                model: root.tailscaleOn ? (root.allPeers ? root.tailscale.peers : root.tailscale.peers.slice(0, 6)) : []
                delegate: Peer {}
            }
            PentadButton {
                visible: root.tailscaleOn && !root.allPeers && root.tailscale.peers.length > 6
                x: Metrics.space2
                variant: "quiet"
                controlHeight: 32
                text: root.tailscale ? root.services.text("Show all {count}", { count: root.tailscale.peers.length }) : ""
                onPressed: root.allPeers = true
            }
        }
    }

    // Every other private network.
    Caption {
        visible: (root.nmProfiles.length + root.others.length) > 0
        text: root.tailscale ? root.services.text("Other connections") : root.services.text("Connections")
    }
    Repeater {
        model: root.nmProfiles
        delegate: SelectorOption {
            required property var modelData
            width: root.width
            text: modelData.name
            iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/vpn-key-symbolic.svg")
            selected: modelData.active
            subtitle: modelData.active ? root.services.text("Connected") : modelData.detail || ""
            accessibleName: root.services.text("Toggle VPN ") + modelData.name
            enabled: !root.quickValue.busy && !root.services.quickSettings.safeMode
            onPressed: root.services.quickSettings.toggleVpn(modelData.uuid)
        }
    }
    Repeater {
        model: root.others
        delegate: SelectorOption {
            required property var modelData
            width: root.width
            text: modelData.name
            iconSource: Qt.resolvedUrl("../../assets/icons/material/network/public-symbolic.svg")
            selected: modelData.active
            subtitle: root.privateNetworks.busy === modelData.key ? root.services.text("Working…") : modelData.detail
            enabled: !root.readOnly && root.privateNetworks.busy === ""
            onPressed: root.privateNetworks.setActive(modelData.key, !modelData.active)
        }
    }
    PentadText {
        width: root.width
        leftPadding: Metrics.space4
        rightPadding: Metrics.space4
        visible: !!root.status && !root.tailscale && (root.nmProfiles.length + root.others.length) === 0
        text: root.services.text("No VPN connections. Install Tailscale or another VPN app, or import a profile in Settings → Network.")
        role: "caption"
        color: Theme.tokens.textMuted
        wrapMode: Text.Wrap
    }
    PentadText {
        width: root.width
        leftPadding: Metrics.space4
        rightPadding: Metrics.space4
        visible: !root.status && !!root.privateNetworks && root.privateNetworks.reading
        text: root.services.text("Looking for VPN apps…")
        role: "caption"
        color: Theme.tokens.textMuted
    }
    PentadText {
        width: root.width
        leftPadding: Metrics.space4
        rightPadding: Metrics.space4
        visible: !!root.privateNetworks && !!root.privateNetworks.failure
        text: root.privateNetworks && root.privateNetworks.failure
            ? Instrument.actionError(root.privateNetworks.failure.reason, root.privateNetworks.failure.provider, root.services.text) : ""
        role: "caption"
        color: Theme.tokens.error
        wrapMode: Text.Wrap
    }
    PentadText {
        width: root.width
        leftPadding: Metrics.space4
        rightPadding: Metrics.space4
        visible: root.services.quickSettings.errorSetting === "vpn" && root.services.quickSettings.error !== ""
        text: root.services.quickSettings.error
        role: "caption"
        color: Theme.tokens.error
        wrapMode: Text.Wrap
    }
    PentadButton {
        objectName: "control-center-open-trayscale"
        width: root.width
        visible: !!root.services.desktop && root.services.desktop.tailscaleAvailable === true && !!root.tailscale
        variant: "quiet"
        text: root.services.text("Open Trayscale")
        onPressed: root.trayscaleRequested()
    }
}
