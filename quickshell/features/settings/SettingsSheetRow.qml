import QtQuick
import qs.components
import qs.theme

// One row of a settings sheet: the name on the left, the control on the right, and an inline
// error under the control. At least Metrics.settingsRowMinHeight tall.
Item {
    id: root
    property string label: ""
    property string errorText: ""
    property real labelWidth: 112
    default property alias content: host.data
    readonly property real lineHeight: Math.max(Metrics.settingsRowMinHeight, name.implicitHeight, host.height)
    implicitHeight: lineHeight + (error.visible ? error.implicitHeight + Metrics.space1 : 0)
    Accessible.role: Accessible.Grouping
    Accessible.name: label

    PentadText {
        id: name
        x: 0
        y: Math.round((root.lineHeight - height) / 2)
        width: Math.max(0, root.labelWidth - Metrics.space3)
        text: root.label
        textFormat: Text.PlainText
        font.weight: Font.Medium
        wrapMode: Text.Wrap
    }
    Item {
        id: host
        x: root.labelWidth
        y: Math.round((root.lineHeight - height) / 2)
        width: Math.max(0, root.width - root.labelWidth)
        height: childrenRect.height
    }
    PentadText {
        id: error
        x: root.labelWidth
        y: root.lineHeight
        width: host.width
        visible: root.errorText !== ""
        text: root.errorText
        textFormat: Text.PlainText
        role: "caption"
        color: Theme.tokens.error
    }
}
