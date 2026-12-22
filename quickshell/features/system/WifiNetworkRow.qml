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
        subtitle: {
            if (!root.point) return "";
            const state = NetworkLogic.accessPointStatus(root.point, root.joining);
            const parts = state ? [root.services.text(state)] : [];
            if (root.distinguish) parts.push(root.point.device, root.point.security);
            return parts.filter(Boolean).join(" · ");
        }
        secured: !!root.point && !selected && NetworkLogic.isSecured(root.point.security)
        discSignal: root.point ? root.point.bars : 0
        accessibleName: subtitle ? text + ", " + subtitle : text
        enabled: !!root.point && root.writable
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
