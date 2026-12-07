import QtQuick
import qs.components
import qs.theme

// One card of the center panel: a raised block on the panel, its corner concentric with the panel's
// (the panel's 32 px corner less its 12 px padding). A card that does one thing on a press says so
// with `pressable`; the whole card is then its button and lights up under the pointer.
ContinuousSurface {
    id: card
    // The card's box from logic/center-panel.mjs, or null while the card has nothing to show.
    property var box: null
    property bool pressable: false
    property string accessibleName: ""
    // Content padding: the cell's corner radius less the content's own, so content sits concentric.
    readonly property int padding: Metrics.space3
    readonly property bool hovered: hover.hovered
    signal activated
    visible: !!box
    x: box ? box.x : 0
    y: box ? box.y : 0
    width: box ? box.width : 0
    height: box ? box.height : 0
    extent: Metrics.radiusBlock
    fill: pressable && hover.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
    Behavior on fill {
        ColorAnimation {
            duration: Motion.stateDuration
        }
    }
    Accessible.role: pressable ? Accessible.Button : Accessible.Grouping
    Accessible.name: accessibleName
    Accessible.onPressAction: if (pressable)
        card.activated()

    HoverHandler {
        id: hover
        enabled: card.pressable
    }
    TapHandler {
        enabled: card.pressable
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: card.activated()
    }
}
