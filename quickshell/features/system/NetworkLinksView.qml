pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import "../../logic/network-links.mjs" as Rules

Column {
    id: root
    required property var services
    required property bool syncPage
    required property real viewportHeight
    signal revealRequested(Item item)
    readonly property var links: services.networkSettings.links
    readonly property var tail: links.status?.tail || ({})
    readonly property var sync: links.status?.sync || ({})
    readonly property bool connected: tail.state === "Running"
    readonly property bool writable: links.writable && !links.busy
    readonly property var peers: !syncPage && connected ? tail.peers || [] : []
    readonly property var exits: peers.filter(p => p.exit || p.selected)
    readonly property var devices: syncPage ? sync.devices || [] : peers.filter(p => !p.exit && !p.selected)
    readonly property var folders: syncPage ? sync.folders || [] : []
    readonly property bool empty: syncPage ? !sync.ok || (!folders.length && !devices.length) : !tail.ok
    readonly property string tailFailure: Rules.tailFailure(tail, links.failures?.tail)
    readonly property string tailRecovery: Rules.recovery(tail, links.failures?.tail)
    readonly property bool permissionRecovery: tailRecovery === "grant-operator"
    readonly property string recoveryDetail: permissionRecovery
        ? t("Allow this Linux account to manage the system Tailscale service. This replaces any previous operator.")
        : tailRecovery === "start-service" ? t("Start the system Tailscale daemon. This does not change isolated app routes.") : ""
    readonly property string waiting: links.writable || links.busy ? t("Loading…") : t("Unavailable")
    spacing: Metrics.space1

    function t(source, args) { return services.text(source, args); }
    function recover() {
        if (!writable) return;
        if (tailRecovery === "install-guide") Qt.openUrlExternally("https://tailscale.com/docs/install/linux");
        else if (tailRecovery === "login-guide") Qt.openUrlExternally("https://tailscale.com/docs/install/linux");
        else if (tailRecovery === "setup-guide") Qt.openUrlExternally(tailFailure === "needs-operator"
            ? "https://tailscale.com/docs/reference/troubleshooting/linux/linux-operator-permission"
            : "https://tailscale.com/docs/reference/tailscaled");
        else if (tailRecovery === "sign-in" && Rules.knownLogin(tail.authUrl)) Qt.openUrlExternally(tail.authUrl);
        else if (["start-service", "grant-operator", "up"].includes(tailRecovery)) links.refresh(tailRecovery);
        else links.refresh();
    }
    property var held: null
    Component.onCompleted: { held = links; held.viewers++; }
    Component.onDestruction: if (held) held.viewers--

    component Note: PentadText {
        width: root.width
        leftPadding: Metrics.space3
        rightPadding: Metrics.space3
        topPadding: Metrics.space2
        bottomPadding: Metrics.space1
        role: "caption"
        color: Theme.tokens.textMuted
    }

    component Entry: Item {
        id: entry
        required property string title
        required property string detail
        property string action
        property bool available: true
        property bool highlighted: false
        property bool fault: false
        property color actionFill: Theme.tokens.surfaceOverlay
        signal invoked()
        width: root.width
        height: Metrics.controlLarge
        Column {
            x: Metrics.space3
            width: Math.max(0, (button.visible ? button.x - Metrics.space2 : entry.width - Metrics.space3) - x)
            anchors.verticalCenter: parent.verticalCenter
            PentadText {
                width: parent.width
                text: entry.title
                solid: true
                font.weight: Font.Medium
                elide: Text.ElideMiddle
                wrapMode: Text.NoWrap
            }
            PentadText {
                width: parent.width
                text: entry.detail
                solid: true
                role: "caption"
                color: entry.fault ? Theme.tokens.error : entry.highlighted ? Theme.tokens.accent : Theme.tokens.textMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
        PentadButton {
            id: button
            visible: !!entry.action
            x: entry.width - width - Metrics.space3
            width: Math.min(implicitWidth, entry.width * 0.48)
            anchors.verticalCenter: parent.verticalCenter
            controlHeight: Metrics.controlSmall
            restFill: entry.actionFill
            onVisualFocusChanged: if (visualFocus) root.revealRequested(entry)
            text: entry.action
            accessibleName: entry.action + " · " + entry.title
            requestedEnabled: root.writable && entry.available
            onClicked: entry.invoked()
        }
    }

    Note {
        id: failure
        visible: root.syncPage && (root.links.failures?.sync || root.links.failedService === "sync")
        text: root.t("Could not apply the change. Check service permissions and try again.")
        color: Theme.tokens.error
    }
    PentadEmptyState {
        visible: root.empty
        width: root.width
        height: Math.max(implicitHeight, root.viewportHeight - (failure.visible ? failure.height + root.spacing : 0))
        iconSource: root.syncPage ? Qt.resolvedUrl("../../assets/icons/material/tools/folder-open-symbolic.svg")
            : Qt.resolvedUrl("../../assets/icons/material/network/vpn-lock-symbolic.svg")
        objectName: "network-links-empty"
        text: !root.links.status ? root.waiting : !root.syncPage
            ? [root.tailFailure ? root.t(Rules.tailMessage(root.tailFailure)) : root.t("Tailscale unavailable"), root.recoveryDetail].filter(Boolean).join("\n")
            : root.sync.ok ? root.t("No shared folders") : root.t("Syncthing unavailable. Check the local API.")
        actionText: !root.syncPage && root.links.status ? root.t(Rules.recoveryLabel(root.tailRecovery || "check")) : ""
        actionEnabled: root.writable
        actionPending: !root.syncPage && root.links.busy && !!root.links.pendingAction
        onActionRequested: root.recover()
    }
    // A write failure retains live peers and status. Put the specific remedy beside it
    // instead of showing an unrelated empty panel or exposing raw CLI errors.
    Rectangle {
        visible: !root.syncPage && !root.empty && !!root.tailFailure
        width: root.width
        height: correction.implicitHeight + 2 * Metrics.space3
        radius: Metrics.radiusMedium
        color: Theme.tokens.surfaceOverlay
        Column {
            id: correction
            x: Metrics.space3; y: Metrics.space3
            width: parent.width - 2 * x; spacing: Metrics.space2
            PentadText {
                width: parent.width
                text: root.t(Rules.tailMessage(root.tailFailure))
                color: Theme.tokens.error
                role: "caption"
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
            }
            PentadText {
                visible: !!root.recoveryDetail
                width: parent.width
                text: root.recoveryDetail
                color: Theme.tokens.textMuted
                role: "caption"
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
            }
            PentadButton {
                id: recoverButton
                objectName: "network-links-recover"
                visible: !!root.tailRecovery
                text: root.t(Rules.recoveryLabel(root.tailRecovery))
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceRaised
                requestedEnabled: root.writable
                pending: root.links.busy && !!root.links.pendingAction
                keepPendingLabel: true
                onClicked: root.recover()
                onVisualFocusChanged: if (visualFocus) root.revealRequested(recoverButton)
            }
        }
    }
    Rectangle {
        visible: !root.syncPage && !root.empty
        width: root.width
        height: connection.height + 2 * Metrics.space1
        radius: Metrics.radiusMedium
        color: Theme.tokens.surfaceOverlay
        Entry {
            id: connection
            actionFill: Theme.tokens.surfaceRaised
            y: Metrics.space1
            title: root.connected ? root.t("This computer") : "Tailscale"
            detail: root.connected ? [root.t("Connected"), root.tail.ip].filter(Boolean).join(" · ")
                : root.tail.state === "NeedsLogin" ? root.t("Sign in to Tailscale")
                : root.tail.state === "NeedsMachineAuth" ? root.t("Waiting for device approval")
                : root.tail.state === "Starting" ? root.t("Loading…") : root.t("Disconnected")
            highlighted: root.connected
            action: root.connected ? root.t("Disconnect") : root.tail.state === "Stopped" ? root.t("Connect")
                : root.tail.state === "NeedsLogin" ? (root.tailFailure ? "" : root.t(Rules.recoveryLabel(root.tailRecovery))) : root.tail.state === "NeedsMachineAuth" ? root.t("Check again") : ""
            available: root.tailFailure !== "needs-operator"
            onInvoked: {
                if (root.tail.state === "NeedsLogin" || root.tail.state === "NeedsMachineAuth") root.recover();
                else root.links.refresh(root.connected ? "down" : "up");
            }
        }
    }
    Note {
        visible: !root.syncPage && root.connected && !root.peers.length
        text: root.t("No devices")
    }
    Note {
        visible: root.exits.length > 0
        text: root.t("Exit node for the whole system")
    }
    Repeater {
        model: ScriptModel { values: root.exits.map(p => p.ip) }
        delegate: Entry {
            required property string modelData
            readonly property var peer: root.exits.find(p => p.ip === modelData) || ({})
            title: peer.name || modelData
            detail: peer.selected ? root.t("In use") + (peer.online ? "" : " · " + root.t("Offline"))
                : peer.online ? root.t("Online") : root.t("Offline")
            highlighted: !!peer.selected
            fault: !!peer.selected && !peer.online
            action: peer.selected ? root.t("No exit node") : root.t("Use exit node")
            available: !!peer.selected || !!peer.online
            onInvoked: root.links.refresh("exit", peer.selected ? "" : modelData)
        }
    }
    Note {
        visible: root.syncPage && !root.empty
        text: root.folders.length ? root.t("Shared folders") : root.t("No shared folders")
    }
    Repeater {
        model: ScriptModel { values: root.folders.map(f => f.id) }
        delegate: Entry {
            required property string modelData
            readonly property var folder: root.folders.find(f => f.id === modelData) || ({})
            title: folder.name || modelData
            detail: folder.paused ? root.t("Paused") : folder.error ? root.t("Sync error")
                : folder.percent === 100 ? root.t("In sync") : folder.percent + "%"
            highlighted: !folder.paused && !folder.error
            fault: !!folder.error
            action: folder.paused ? root.t("Resume") : root.t("Pause")
            onInvoked: root.links.refresh(folder.paused ? "resume" : "pause", modelData)
        }
    }
    Note {
        visible: root.devices.length > 0
        text: root.t("Devices")
    }
    Repeater {
        model: root.devices
        delegate: Item {
            id: device
            required property var modelData
            width: root.width
            height: Metrics.controlSmall
            PentadText {
                x: Metrics.space3
                width: Math.max(0, stateLabel.x - x - Metrics.space2)
                anchors.verticalCenter: parent.verticalCenter
                text: device.modelData.name
                elide: Text.ElideMiddle
                wrapMode: Text.NoWrap
            }
            PentadText {
                id: stateLabel
                x: parent.width - width - Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                role: "caption"
                text: device.modelData.online ? root.t("Online") : root.t("Offline")
                color: device.modelData.online ? Theme.tokens.accent : Theme.tokens.textMuted
            }
        }
    }
}
