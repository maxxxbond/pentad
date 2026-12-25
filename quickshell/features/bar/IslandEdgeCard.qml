import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme
import "../../logic/bar-edge.mjs" as BarEdge

// The island's card for a bar that is not at the top (BarPlace): the same IslandCard the top bar
// drops from the island (IslandDropWindow), as a free card on the bar's inner side. It comes out from
// behind the bar and stands in line with the island.
PanelWindow {
    id: root

    required property Item barItem
    // 0 hidden, 1 shown.
    required property real progress
    required property var presentation
    readonly property alias hovered: cardHover.hovered

    signal pressed(int button)
    signal wheelMoved(var wheel)
    signal actionRequested(string id)

    objectName: 'island-edge-card'
    readonly property var hostWindow: root.barItem ? root.barItem.QsWindow.window : null
    screen: hostWindow ? hostWindow.screen : null
    readonly property rect screenRect: Qt.rect(0, 0, screen ? screen.width : 1280, screen ? screen.height : 800)
    // The island's place on the screen; reading every ancestor keeps it current while the bar relayouts.
    readonly property var anchorRect: {
        let offsets = 0;
        for (let item = root.barItem; item; item = item.parent) offsets += item.x + item.y;
        const at = isFinite(offsets) && root.barItem ? root.barItem.mapToItem(null, 0, 0) : Qt.point(0, 0);
        const origin = BarEdge.barOrigin(BarPlace.edge, BarPlace.size, root.screenRect);
        return { x: origin.x + at.x, y: origin.y + at.y, width: root.barItem ? root.barItem.width : 0, height: root.barItem ? root.barItem.height : 0 };
    }
    readonly property var cardRect: BarEdge.cardBeside(BarPlace.edge, BarPlace.size, anchorRect,
        { width: card.implicitWidth, height: card.implicitHeight }, screenRect, Metrics.space2)
    readonly property var frame: BarEdge.cardWindow(cardRect, BarPlace.edge, BarPlace.size, screenRect, Metrics.overlayShadowRoom)
    readonly property var slide: BarEdge.slideOffset(BarPlace.edge, cardRect, Metrics.space2, Math.max(0, Math.min(1, progress)))

    anchors { top: true; left: true }
    margins.left: frame.x
    margins.top: frame.y
    implicitWidth: Math.max(1, frame.width)
    implicitHeight: Math.max(1, frame.height)
    color: 'transparent'
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-island-drop'
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: rest }

    Item {
        id: rest
        // Reaches the bar's edge, so the pointer crosses from the island to the card without a gap.
        x: BarPlace.edge === 'left' ? 0 : root.cardRect.x - root.frame.x
        y: root.cardRect.y - root.frame.y
        width: root.cardRect.width + (BarPlace.vertical ? Metrics.space2 : 0)
        height: root.cardRect.height + (BarPlace.edge === 'bottom' ? Metrics.space2 : 0)
        HoverHandler { id: cardHover; blocking: false }
    }
    ContinuousSurface {
        x: root.cardRect.x - root.frame.x + root.slide.x
        y: root.cardRect.y - root.frame.y + root.slide.y
        width: root.cardRect.width
        height: root.cardRect.height
        extent: Math.min(Metrics.attachedRadius, height / 2)
        fill: Theme.tokens.surface
        castsShadow: true
        clipContent: false
        MouseArea {
            anchors.fill: parent
            objectName: 'island-edge-card-trigger'
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: function(mouse) { root.pressed(mouse.button) }
            onWheel: function(wheel) { root.wheelMoved(wheel) }
        }
        IslandCard {
            id: card
            width: parent.width
            height: implicitHeight
            presentation: root.presentation
            onActionRequested: id => root.actionRequested(id)
        }
    }
}
