import QtQuick
import qs.theme
import qs.components

// A card on the game hub's "Now" tab: a heading over its content, on a raised surface.
Item {
    id: card
    property string title: ''
    default property alias items: body.data
    implicitHeight: body.implicitHeight + 2 * Metrics.space5
    height: implicitHeight
    ContinuousSurface {
        anchors.fill: parent
        extent: Metrics.radiusLarge
        fill: Theme.tokens.surfaceRaised
    }
    Column {
        id: body
        x: Metrics.space5
        y: Metrics.space5
        width: card.width - 2 * Metrics.space5
        spacing: Metrics.space3
        PentadText {
            width: parent.width
            visible: card.title !== ''
            role: 'section'
            solid: true
            color: Theme.tokens.textStrong
            text: card.title
        }
    }
}
