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
            text: root.value
            color: Theme.tokens.text
            elide: Text.ElideMiddle
            font.features: { "tnum": 1 }
        }
        NetworkCopyButton {
            visible: root.copyable
            services: root.services
            value: root.value
            accessibleName: root.services.text("Copy {name}", { name: root.label })
        }
    }
}
