import QtQuick
import qs.components
import qs.theme

// One check step or a copyable address. Stack an address when label and value cannot share a line.
Item {
    id: root
    required property var services
    property string label: ""
    property string value: ""
    property bool copyable: true
    // "ok", "warn" or "fail" draws a dot before the value; "" draws none.
    property string status: ""
    readonly property real textStart: Metrics.space4
    readonly property real textEnd: copyable ? copyAction.x - Metrics.space2 : width - Metrics.space4
    readonly property real textRoom: Math.max(0, textEnd - textStart)
    readonly property real dotRoom: status !== "" ? Metrics.space2 + Metrics.space2 : 0
    readonly property bool stacked: copyable
        && Math.ceil(labelMeasure.advanceWidth) + Metrics.space2 + Math.ceil(valueMeasure.advanceWidth) + dotRoom > textRoom
    implicitHeight: stacked ? Math.max(40, 2 * Metrics.space2 + nameLabel.height + Metrics.space1 + valueRow.height) : 40
    Accessible.role: copyable ? Accessible.Grouping : Accessible.StaticText
    Accessible.name: label + ": " + value

    TextMetrics { id: labelMeasure; font: nameLabel.font; text: root.label }
    TextMetrics { id: valueMeasure; font: valueText.font; text: root.value }

    PentadText {
        id: nameLabel
        x: root.textStart
        width: root.stacked ? root.textRoom : Math.max(0, valueRow.x - x - Metrics.space2)
        y: root.stacked ? Metrics.space2 : (root.height - height) / 2
        text: root.label
        color: Theme.tokens.textMuted
        wrapMode: root.stacked ? Text.WrapAtWordBoundaryOrAnywhere : Text.Wrap
        elide: root.stacked ? Text.ElideNone : Text.ElideRight
        Accessible.ignored: true
    }
    Row {
        id: valueRow
        x: root.stacked ? root.textStart : root.textEnd - width
        y: root.stacked ? nameLabel.y + nameLabel.height + Metrics.space1 : (root.height - height) / 2
        spacing: Metrics.space2
        Rectangle {
            visible: root.status !== ""
            width: Metrics.space2
            height: width
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.status === "ok" ? Theme.tokens.success : root.status === "warn" ? Theme.tokens.warning : Theme.tokens.error
        }
        PentadText {
            id: valueText
            anchors.verticalCenter: parent.verticalCenter
            width: root.stacked ? Math.max(0, root.textRoom - root.dotRoom)
                : root.copyable ? Math.ceil(valueMeasure.advanceWidth) : Math.min(implicitWidth, root.width * 0.62)
            // Wrap at group separators, including after (but never inside) an IPv6 "::".
            // The accessibility name and Copy still use the unchanged address.
            text: root.stacked ? root.value.replace(/:(?!:)/g, ":\u200b") : root.value
            color: Theme.tokens.text
            wrapMode: root.stacked ? Text.WrapAtWordBoundaryOrAnywhere : root.copyable ? Text.NoWrap : Text.Wrap
            elide: root.stacked ? Text.ElideNone : Text.ElideMiddle
            font.family: root.copyable ? "monospace" : Theme.tokens.fontFamily
            font.features: { "tnum": 1 }
            Accessible.ignored: true
        }
    }
    NetworkCopyButton {
        id: copyAction
        visible: root.copyable
        anchors {
            right: parent.right
            rightMargin: Metrics.space2
            verticalCenter: parent.verticalCenter
        }
        services: root.services
        value: root.value
        accessibleName: root.services.text("Copy {name}", { name: root.label }) + (value ? ": " + value : "")
    }
}
