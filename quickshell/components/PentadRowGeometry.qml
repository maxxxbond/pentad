import QtQuick
import qs.theme
import "../logic/row-geometry.mjs" as Geometry

// An opt-in grid shared by rows with different interactive semantics.
// The trailing slot belongs to the row family, not to the current visual state.
QtObject {
    id: root
    required property real availableWidth
    property real reservedTail: 0
    property bool rtl: false
    readonly property real inset: Metrics.space2
    readonly property real leadSize: Metrics.selectorDisc
    readonly property real gap: Metrics.space2
    readonly property real rowHeight: Metrics.controlLarge
    readonly property var slots: Geometry.rowGeometry(availableWidth, reservedTail,
        { inset, lead: leadSize, gap, rtl })
    readonly property real leadX: slots.leadX
    readonly property real leadCenter: slots.leadCenter
    readonly property real textX: slots.textX
    readonly property real textWidth: slots.textWidth
    readonly property real tailX: slots.tailX
    readonly property real tailWidth: slots.tailWidth
}
