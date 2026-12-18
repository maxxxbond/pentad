import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme

// The card an activity drops below the bar: one window over the bar strip and the card, at the
// card's full width, so only the shape grows inside it. Part of LiveIsland, which owns its state.
PanelWindow {
    id: drop
    required property var island
    required property var hostWindow
    readonly property bool hovered: dropHover.hovered
    readonly property real cardImplicitWidth: dropCard.implicitWidth
    readonly property real cardImplicitHeight: dropCard.implicitHeight
    objectName: 'island-drop-window'
    screen: hostWindow ? hostWindow.screen : null
    visible: drop.island.dropProgress > 0 && drop.island.visible
    color: 'transparent'
    // Like the karaoke overhang: one window over the bar strip and the card below it, at the card's
    // full width, so only the shape grows inside it.
    anchors { top: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-island-drop'
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    implicitWidth: Math.ceil(drop.island.dropSurfaceWidth)
    implicitHeight: Math.max(1, Math.ceil(drop.island.barHeight + drop.island.dropBodyHeight))
    margins.left: Math.round(drop.island.windowOrigin.x + drop.island.dropAnchorCentre - drop.island.dropSurfaceWidth / 2)
    margins.top: Math.round(drop.island.windowOrigin.y - (drop.island.barHeight - drop.island.height) / 2)
    // Only the island's own place in the bar and the card take the pointer; the shoulders and the
    // bar beside the island stay the bar's.
    mask: Region {
        item: dropStripBox
        regions: [ Region { item: dropBodyBox } ]
    }
    ContinuousSurface {
        id: dropSurface
        objectName: 'island-drop-surface'
        readonly property real progress: Math.max(0, drop.island.dropProgress)
        x: (drop.width - width) / 2
        y: 0
        // Grows out of the island: as wide as the island at first, as wide as the capsule at the end.
        width: drop.island.dropAnchorWidth + (drop.island.dropSurfaceWidth - drop.island.dropAnchorWidth) * Math.min(1, progress)
        height: drop.island.barHeight + drop.island.dropBodyHeight * progress
        extent: drop.island.dropBodyHeight / 2
        concaveShoulder: drop.island.dropShoulder
        joinOffset: drop.island.barHeight
        fill: 'transparent'
        clipContent: false
        Item {
            id: dropStripBox
            x: (dropSurface.width - drop.island.dropAnchorWidth) / 2
            width: drop.island.dropAnchorWidth
            height: drop.island.barHeight
        }
        Item {
            id: dropBodyBox
            x: dropSurface.cornerGeometry.shoulder
            y: dropSurface.joinOffset
            width: Math.max(0, dropSurface.width - 2 * x)
            height: Math.max(0, dropSurface.height - y)
        }
        HoverHandler { id: dropHover; blocking: false }
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            objectName: 'island-drop-trigger'
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: function(mouse) { drop.island.press(mouse.button, drop.island.shownDropOwner) }
            onWheel: function(wheel) { drop.island.handleWheel(wheel, drop.island.shownDropOwner) }
        }
        Item {
            objectName: 'island-drop-paint'
            y: dropSurface.joinOffset
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            Shape {
                y: -dropSurface.joinOffset
                width: dropSurface.width
                height: dropSurface.height
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.tokens.surface
                    strokeColor: 'transparent'
                    PathSvg { path: dropSurface.contour || 'M 0 0' }
                }
            }
            IslandCard {
                id: dropCard
                x: (parent.width - width) / 2
                y: drop.island.dropBodyHeight * (dropSurface.progress - 1) * 0.35
                width: implicitWidth
                height: implicitHeight
                presentation: drop.island.shownDrop
                opacity: Math.max(0, Math.min(1, 2 * dropSurface.progress - 1))
                onActionRequested: drop.island.press(Qt.LeftButton, drop.island.shownDropOwner, true)
            }
        }
    }
}
