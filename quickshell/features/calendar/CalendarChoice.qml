import QtQuick
import qs.components
import qs.theme

// Keeps every calendar date, source and event reachable without a pointer.
PentadButton {
    id: button
    property color rest: "transparent"
    ink: Theme.tokens.text
    property bool leading: false
    property bool strong: false
    property bool small: false
    property int inset: Metrics.space2
    Accessible.name: accessibleName
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    padding: 0
    background: Rectangle {
        radius: Metrics.radiusSmall
        color: button.down || button.visualFocus ? Qt.tint(button.rest, Theme.tokens.layerPressed)
            : button.hovered ? Qt.tint(button.rest, Theme.tokens.layerHover) : button.rest
    }
    contentItem: PentadText {
        text: button.text
        role: button.small ? "caption" : "body"
        color: button.ink
        font.weight: button.strong ? Font.DemiBold : Font.Normal
        horizontalAlignment: button.leading ? Text.AlignLeft : Text.AlignHCenter
        leftPadding: button.leading ? button.inset : 0
        rightPadding: button.leading ? button.inset : 0
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
    }
}
