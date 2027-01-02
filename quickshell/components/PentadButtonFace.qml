pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import "../logic/action-layout.mjs" as Layout

// A leading icon and its replacement (progress or receipt) share the same slot.
// Keep the natural label measurement even while a spinner covers the whole face.
Item {
    id: face
    required property string labelText
    required property color ink
    required property bool mirrored
    property url leadingIcon: ""
    property int slotSize: 0
    property real rasterScale: 1
    property point leadingOffset: Qt.point(0, 0)
    property bool showLeading: true
    property bool showLabel: true
    property bool startAligned: false
    property int weight: Font.Normal
    property int gap: Metrics.space1
    property color iconInk: ink
    readonly property var geometry: Layout.actionLayout(width, label.implicitWidth, slotSize, gap, mirrored, startAligned)
    readonly property real slotX: geometry.slotX
    implicitWidth: Layout.naturalWidth(label.implicitWidth, slotSize, gap)
    implicitHeight: Math.max(slotSize, label.implicitHeight)

    PentadIcon {
        visible: face.showLeading && face.leadingIcon.toString() !== ""
        x: face.slotX + face.leadingOffset.x
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: face.leadingOffset.y
        source: face.leadingIcon
        pixelSize: face.slotSize
        rasterScale: face.rasterScale
        color: face.iconInk
        Accessible.ignored: true
    }
    Text {
        id: label
        x: face.geometry.labelX
        width: face.geometry.labelWidth
        anchors.verticalCenter: parent.verticalCenter
        visible: face.showLabel && width > 0
        text: face.labelText
        textFormat: Text.PlainText
        color: face.ink
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textBody
        font.weight: face.weight
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        Accessible.ignored: true
    }
}
