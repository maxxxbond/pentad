pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// A single passive surface for related actions. Children retain independent input, keyboard
// focus and accessibility. Declare each action with presentation: "grouped".
Rectangle {
    id: group
    default property alias actions: actionRow.data
    property real inset: Metrics.capsulePadding
    property real gap: 0
    property color fill: Theme.tokens.surfaceRaised

    implicitWidth: actionRow.implicitWidth + 2 * inset
    implicitHeight: actionRow.implicitHeight + 2 * inset
    width: implicitWidth
    height: implicitHeight
    color: fill
    radius: Metrics.radiusPill
    LayoutMirroring.childrenInherit: true
    Row {
        id: actionRow
        anchors.centerIn: parent
        spacing: group.gap
    }
}
