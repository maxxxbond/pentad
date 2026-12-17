import QtQuick
import qs.components
import qs.theme

// A label with its value at the trailing edge: an address to copy, or a check step with a status dot.
Item {
    id: root
    required property var services
    property string label: ""
    property string value: ""
    property bool copyable: true
    // "ok", "warn" or "fail" draws a dot before the value; "" draws none.
    property string status: ""
    readonly property bool justCopied: copyable && !!services.privateNetworks
        && services.privateNetworks.copied === value && value !== ""
    implicitHeight: 40
    Accessible.role: Accessible.StaticText
    Accessible.name: label + ": " + value

    PentadText {
        x: Metrics.space4
        width: Math.max(0, valueRow.x - x - Metrics.space2)
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        color: Theme.tokens.textMuted
        elide: Text.ElideRight
    }
    Row {
        id: valueRow
        x: parent.width - width - (root.copyable ? 6 : Metrics.space4)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space2
        Rectangle {
            visible: root.status !== ""
            width: 8
            height: 8
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.status === "ok" ? Theme.tokens.success : root.status === "warn" ? Theme.tokens.warning : Theme.tokens.error
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width * 0.62)
            text: root.justCopied ? root.services.text("Copied") : root.value
            color: root.justCopied ? Theme.tokens.accent : Theme.tokens.text
            elide: Text.ElideMiddle
            font.features: { "tnum": 1 }
        }
        PentadButton {
            visible: root.copyable
            width: 36
            controlHeight: 36
            restFill: "transparent"
            iconSource: Qt.resolvedUrl("../../assets/icons/material/screenshot/content-copy-symbolic.svg")
            iconSize: Metrics.panelIcon
            ink: Theme.tokens.textMuted
            accessibleName: root.services.text("Copy {name}", { name: root.label })
            onPressed: root.services.privateNetworks.copyText(root.value)
        }
    }
}
