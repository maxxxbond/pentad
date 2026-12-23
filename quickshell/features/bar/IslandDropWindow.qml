import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme

PanelWindow {
    id: root

    required property Item barItem
    required property point windowOrigin
    required property real barHeight
    required property real anchorCentre
    required property real anchorWidth
    required property real dropProgress
    required property var presentation

    readonly property alias hovered: dropHover.hovered
    readonly property real bodyHeight: dropCard.implicitHeight
    // The capsule is wider than the island it grows from, so its shoulders reach past it.
    readonly property real shoulder: Metrics.space4
    readonly property real surfaceWidth: Math.max(dropCard.implicitWidth, anchorWidth + 2 * Metrics.space3) + 2 * shoulder

    signal pressed(int button)
    signal wheelMoved(var wheel)
    signal actionRequested(string id)

    objectName: 'island-drop-window'
    readonly property var hostWindow: root.barItem.QsWindow.window
    screen: hostWindow ? hostWindow.screen : null
    color: 'transparent'
    // Like the karaoke overhang: one window over the bar strip and the card below it, at the card's
    // full width, so only the shape grows inside it.
    anchors { top: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-island-drop'
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    implicitWidth: Math.ceil(root.surfaceWidth)
    implicitHeight: Math.max(1, Math.ceil(root.barHeight + root.bodyHeight))
    margins.left: Math.round(root.windowOrigin.x + root.anchorCentre - root.surfaceWidth / 2)
    margins.top: Math.round(root.windowOrigin.y - (root.barHeight - root.barItem.height) / 2)
    // Only the island's own place in the bar and the card take the pointer; the shoulders and the
    // bar beside the island stay the bar's.
    mask: Region {
        item: dropStripBox
        regions: [ Region { item: dropBodyBox } ]
    }
    ContinuousSurface {
        id: dropSurface
        objectName: 'island-drop-surface'
        readonly property real progress: Math.max(0, root.dropProgress)
        x: (root.width - width) / 2
        y: 0
        // Grows out of the island: as wide as the island at first, as wide as the capsule at the end.
        width: root.anchorWidth + (root.surfaceWidth - root.anchorWidth) * Math.min(1, progress)
        height: root.barHeight + root.bodyHeight * progress
        extent: root.bodyHeight / 2
        concaveShoulder: root.shoulder
        joinOffset: root.barHeight
        fill: 'transparent'
        clipContent: false
        Item {
            id: dropStripBox
            x: (dropSurface.width - root.anchorWidth) / 2
            width: root.anchorWidth
            height: root.barHeight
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
            onPressed: function(mouse) { root.pressed(mouse.button) }
            onWheel: function(wheel) { root.wheelMoved(wheel) }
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
            // The card stays inside the capsule's body while it narrows: its text never reaches the
            // shoulders or the bar beside them, and it shows only once the capsule is nearly whole.
            Item {
                id: dropCardBox
                x: dropSurface.cornerGeometry.shoulder
                width: Math.max(0, parent.width - 2 * x)
                height: parent.height
                clip: true
                IslandCard {
                    id: dropCard
                    x: (parent.width - width) / 2
                    y: root.bodyHeight * (dropSurface.progress - 1) * 0.35
                    width: implicitWidth
                    height: implicitHeight
                    presentation: root.presentation
                    // Fully shown only when the body has room for the whole card; a few pixels short, it fades.
                    opacity: Math.max(0, Math.min(1, 1 - (width - dropCardBox.width) / 6, 4 * dropSurface.progress - 3))
                    onActionRequested: id => root.actionRequested(id)
                }
            }
        }
    }
}
