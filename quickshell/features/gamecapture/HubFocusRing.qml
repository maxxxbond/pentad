import QtQuick
import qs.theme

// The ring around what a gamepad or the arrow keys would press in the game hub. Put it inside the
// item; it sits just outside its edge.
Rectangle {
    property bool shown: false
    property real cornerRadius: Metrics.radiusPill
    anchors.fill: parent
    anchors.margins: -Metrics.space1
    radius: cornerRadius >= Metrics.radiusPill ? Metrics.radiusPill : cornerRadius + Metrics.space1
    color: 'transparent'
    border.width: Metrics.focusRing + 1
    border.color: Theme.tokens.textStrong
    visible: shown
    z: 10
}
