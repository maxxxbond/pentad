pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/network.mjs" as NetworkLogic

// Separate siblings, not buttons nested inside the choice: clicking Forget or Disconnect
// never also activates the network. A scan updates this row in place.
Item {
    id: root
    required property var point
    required property var services
    required property bool writable
    property bool readDetails: false
    property bool actionOpen: false
    required property bool allowForget
    required property bool showForget
    required property bool distinguish
    required property bool joining
    required property bool disconnecting
    signal choose()
    signal disconnectRequested()
    signal forgetRequested()
    implicitHeight: Metrics.controlLarge
    // Command capacity depends on the list's capabilities, not this AP's
    // connection/known status. Even empty slots keep the text on one grid.
    readonly property real commandSize: Metrics.controlLarge - Metrics.space2
    readonly property real commandSlot: root.showForget ? 2 * commandSize + Metrics.space1 : commandSize
    readonly property bool rtl: LayoutMirroring.enabled
    readonly property bool choiceFocused: choice.activeFocus
    readonly property string connectionStatus: {
        const state = NetworkLogic.accessPointStatus(point, joining);
        return state ? services.text(state) : "";
    }
    function focusChoice() { choice.forceActiveFocus(Qt.TabFocusReason); }

    SelectorOption {
        id: choice
        objectName: "wifi-choice"
        x: root.rtl ? root.commandSlot + Metrics.space1 + Metrics.networkListInset : 0
        width: Math.max(0, root.width - root.commandSlot - Metrics.space1 - Metrics.networkListInset)
        sharedRowGrid: true
        LayoutMirroring.enabled: root.rtl
        LayoutMirroring.childrenInherit: true
        height: parent.height
        leftPadding: Metrics.networkListInset
        rightPadding: Metrics.networkListInset
        text: root.point ? root.point.name : ""
        selected: !!root.point && root.point.connected
        preserveLabelEnd: true
        preserveSubtitleEnd: root.distinguish
        // For an identical SSID, use the limited subtitle width for the two identity
        // edges: security at the start and the device (including its suffix) at the end.
        // The status stays in the full accessible name and hint.
        subtitle: root.distinguish && root.point ? [root.point.security, root.point.device].filter(Boolean).join(" · ")
            : root.connectionStatus
        secured: !!root.point && !selected && NetworkLogic.isSecured(root.point.security)
        discSignal: root.point ? root.point.bars : 0
        accessibleName: [text, root.connectionStatus, root.distinguish ? subtitle : ""].filter(Boolean).join(", ")
        tooltipText: root.distinguish ? accessibleName : text
        enabled: !!root.point && (root.writable || selected && root.readDetails)
        PentadButtonCursor {}
        background: Rectangle {
            radius: Metrics.radiusMedium
            color: root.actionOpen ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, 0.12))
                : choice.down || choice.hovered ? Theme.tokens.surfaceOverlay : "transparent"
            border.width: choice.visualFocus ? Metrics.focusRing : 0
            border.color: Theme.tokens.accent
        }
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
        onClicked: root.choose()
    }
    Item {
        id: commands
        width: root.commandSlot
        height: root.commandSize
        x: root.rtl ? Metrics.networkListInset : root.width - Metrics.networkListInset - width
        LayoutMirroring.enabled: false
        anchors.verticalCenter: parent.verticalCenter
        PentadButton {
            id: disconnect
            x: root.rtl ? parent.width - width : 0
            objectName: "wifi-disconnect"
            visible: !!root.point && root.point.connected
            width: root.commandSize; controlHeight: root.commandSize
            iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/link-off-symbolic.svg")
            accessibleName: root.services.text("Disconnect") + (root.point ? ": " + root.point.name : "")
            requestedEnabled: root.writable
            pending: root.disconnecting
            onClicked: root.disconnectRequested()
            PentadHint { text: disconnect.accessibleName; shown: disconnect.hovered || disconnect.activeFocus }
        }
        PentadButton {
            id: forget
            x: root.rtl ? 0 : parent.width - width
            objectName: "wifi-forget"
            visible: root.showForget && !!root.point && (root.point.known || root.point.connected || root.allowForget)
            width: root.commandSize; controlHeight: root.commandSize
            iconSource: Qt.resolvedUrl("../../assets/icons/material/network/delete-symbolic.svg")
            accessibleName: root.services.text("Forget this network") + (root.point ? ": " + root.point.name : "")
            requestedEnabled: root.writable && root.allowForget
            onClicked: root.forgetRequested()
            PentadHint { text: forget.accessibleName; shown: forget.hovered || forget.activeFocus }
        }
    }
}
