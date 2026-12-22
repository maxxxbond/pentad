pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/network-instrument.mjs" as Instrument

// The control centre's network details, opened on demand: a check that shows where a connection
// breaks (link, router, name lookup, internet, Tailscale) and the addresses to copy. The check runs
// once when the page opens and again on request; it only reaches the router and the host
// NetworkManager already uses for its own connectivity check.
Column {
    id: root
    required property var services
    readonly property var privateNetworks: services.privateNetworks
    readonly property var networkSettings: services.networkSettings
    readonly property string deviceName: Instrument.measuredInterface(services.network.state)
    readonly property var checkRows: privateNetworks && privateNetworks.checkResult
        ? Instrument.checkRows(privateNetworks.checkResult.steps, services.text) : []
    readonly property var addresses: Instrument.addressRows(networkSettings ? networkSettings.status : null,
        deviceName, services.text)
    property bool held: false
    spacing: Metrics.space2

    function hold(on) {
        if (on === held) return;
        held = on;
        if (on) {
            if (networkSettings) networkSettings.acquire();
            if (privateNetworks) privateNetworks.check();
        } else if (networkSettings) networkSettings.release();
    }
    onVisibleChanged: hold(visible)
    Component.onCompleted: hold(visible)
    Component.onDestruction: hold(false)

    component Caption: PentadText {
        x: Metrics.space4
        width: parent ? parent.width - 2 * Metrics.space4 : 0
        role: "caption"
        color: Theme.tokens.textMuted
    }
    component Card: Rectangle {
        default property alias rows: inner.data
        width: root.width
        height: inner.implicitHeight + Metrics.space2
        radius: Metrics.radiusMedium
        color: Theme.tokens.surfaceOverlay
        Column {
            id: inner
            y: Metrics.space1
            width: parent.width
        }
    }

    Caption { text: root.services.text("Check") }
    Card {
        Repeater {
            model: root.checkRows
            delegate: NetworkFactRow {
                required property var modelData
                width: root.width
                services: root.services
                label: modelData.label
                value: modelData.value
                status: modelData.state
                copyable: false
            }
        }
        PentadText {
            visible: root.checkRows.length === 0
            width: root.width
            leftPadding: Metrics.space4
            rightPadding: Metrics.space4
            topPadding: Metrics.space3
            bottomPadding: Metrics.space3
            text: root.privateNetworks && root.privateNetworks.checking ? root.services.text("Checking…")
                : root.privateNetworks && root.privateNetworks.checkResult && root.privateNetworks.checkResult.failed
                ? root.services.text("The check could not run.") : root.services.text("Not checked yet")
            color: Theme.tokens.textMuted
        }
    }
    PentadButton {
        width: root.width
        controlHeight: 36
        restFill: Theme.tokens.surfaceOverlay
        objectName: "network-check-again"
        text: root.services.text("Check again")
        actionFeedback: true
        leadingIcon: Qt.resolvedUrl("../../assets/icons/material/activity/sync-symbolic.svg")
        error: !pending && !!root.privateNetworks && root.privateNetworks.checkResult?.failed === true
        feedbackDescription: pending ? root.services.text("Checking…") : error ? root.services.text("The check could not run.") : ""
        pending: !!root.privateNetworks && root.privateNetworks.checking
        requestedEnabled: !!root.privateNetworks && !root.privateNetworks.checking && !root.privateNetworks.preview
        onClicked: root.privateNetworks.check()
    }
    Caption {
        topPadding: Metrics.space2
        visible: root.addresses.length > 0
        text: root.services.text("Addresses")
    }
    Card {
        visible: root.addresses.length > 0
        Repeater {
            model: root.addresses
            delegate: NetworkFactRow {
                required property var modelData
                width: root.width
                services: root.services
                label: modelData.label
                value: modelData.value
            }
        }
    }

    // Live throughput and graphs belong in diagnostics, not above the wireless picker.
    NetworkInstrument {
        width: root.width
        services: root.services
    }
}
