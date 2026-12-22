import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// A quiet row that opens a page on demand: icon, label, one fact, chevron. Its icon sits on the centre
// of the 32 px discs in the rows above, and its label on their text line.
AbstractButton {
    id: root
    property url iconSource: ""
    property string fact: ""
    implicitHeight: 48
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    leftPadding: 0
    rightPadding: 0
    Accessible.name: text + (fact ? ", " + fact : "")
    Accessible.role: Accessible.Button

    background: Rectangle {
        radius: Metrics.radiusMedium
        color: root.down || root.hovered ? Theme.tokens.surfaceOverlay : "transparent"
        border.width: root.activeFocus && root.focusReason === Qt.TabFocusReason ? Metrics.focusRing : 0
        border.color: Theme.tokens.accent
    }
    contentItem: Item {
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        PentadIcon {
            objectName: "network-more-glyph"
            x: Metrics.networkListGlyphX - width / 2
            anchors.verticalCenter: parent.verticalCenter
            source: root.iconSource
            pixelSize: Metrics.statusIcon
            color: Theme.tokens.text
            Accessible.ignored: true
        }
        PentadText {
            objectName: "network-more-label"
            x: Metrics.networkListLabelX
            width: Math.max(0, factText.x - x - Metrics.space2)
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            elide: Text.ElideRight
        }
        PentadText {
            id: factText
            x: chevron.x - Metrics.space2 - width
            width: Math.min(implicitWidth, parent.width * 0.55)
            anchors.verticalCenter: parent.verticalCenter
            text: root.fact
            color: Theme.tokens.textMuted
            elide: Text.ElideLeft
            font.features: { "tnum": 1 }
        }
        PentadChevron {
            id: chevron
            objectName: "network-more-chevron"
            x: parent.width - Metrics.networkListInset - width
            anchors.verticalCenter: parent.verticalCenter
            engaged: root.hovered
        }
    }
}
