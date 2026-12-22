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
    implicitHeight: 46
    readonly property bool choiceFocused: choice.activeFocus
    readonly property string connectionStatus: {
        const state = NetworkLogic.accessPointStatus(point, joining);
        return state ? services.text(state) : "";
    }
    function focusChoice() { choice.forceActiveFocus(Qt.TabFocusReason); }

    SelectorOption {
        id: choice
        objectName: "wifi-choice"
        width: Math.max(0, root.width - (commands.width > 0
            ? commands.width + Metrics.space1 + Metrics.networkListInset : 0))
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
            radius: Metrics.radiusSmall
            color: root.actionOpen ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, 0.12))
                : choice.down || choice.hovered || choice.activeFocus ? Theme.tokens.surfaceOverlay : "transparent"
        }
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
        onClicked: root.choose()
    }
    Row {
        id: commands
        anchors.right: parent.right
        anchors.rightMargin: Metrics.networkListInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space1
        PentadButton {
            id: disconnect
            objectName: "wifi-disconnect"
            visible: !!root.point && root.point.connected
            width: 36; controlHeight: 36
            iconSource: Qt.resolvedUrl("../../assets/icons/material/devices/link-off-symbolic.svg")
            accessibleName: root.services.text("Disconnect") + (root.point ? ": " + root.point.name : "")
            requestedEnabled: root.writable
            pending: root.disconnecting
            onClicked: root.disconnectRequested()
            PentadHint { text: disconnect.accessibleName; shown: disconnect.hovered || disconnect.activeFocus }
        }
        PentadButton {
            id: forget
            objectName: "wifi-forget"
            visible: root.showForget && !!root.point && (root.point.known || root.point.connected || root.allowForget)
            width: 36; controlHeight: 36
            iconSource: Qt.resolvedUrl("../../assets/icons/material/network/delete-symbolic.svg")
            accessibleName: root.services.text("Forget this network") + (root.point ? ": " + root.point.name : "")
            requestedEnabled: root.writable && root.allowForget
            onClicked: root.forgetRequested()
            PentadHint { text: forget.accessibleName; shown: forget.hovered || forget.activeFocus }
        }
    }
}
