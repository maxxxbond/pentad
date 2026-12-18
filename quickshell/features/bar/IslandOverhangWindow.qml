import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme
import '../media'

// The karaoke overhang lives in its own layer surface on the bar's layer: Hyprland gave the bar
// no pointer below its 40 px, however tall the surface and its input mask were. It is not an
// xdg popup, because Hyprland draws popups above every layer, the screenshot overlay included.
// Part of LiveIsland, which owns its state and sizes.
PanelWindow {
    id: overhang
    required property var island
    // The bar's window: the overhang shows on its screen.
    required property var hostWindow
    readonly property alias surface: expandedSurface
    readonly property alias region: contourRegion
    readonly property alias notch: karaokeNotch
    readonly property bool hovered: expandedHover.hovered
    objectName: 'island-overhang-window'
    screen: hostWindow ? hostWindow.screen : null
    visible: overhang.island.expandProgress > 0 && overhang.island.visible
    color: 'transparent'
    // The window spans the bar strip under the island and the overhang below it, at the island's
    // full expanded width, so it never resizes while the island grows; the shape grows inside it.
    anchors { top: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-island-overhang'
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    implicitWidth: Math.ceil(overhang.island.expandedWidth)
    implicitHeight: Math.max(1, Math.ceil(overhang.island.overhangHeight))
    // The bar window sits at the output's top left, so a point in it is a point on the output.
    margins.left: Math.round(overhang.island.windowOrigin.x + overhang.island.mainX + (overhang.island.mainWidth - overhang.island.expandedWidth) / 2)
    margins.top: Math.round(overhang.island.windowOrigin.y - (overhang.island.barHeight - overhang.island.height) / 2)
    mask: SurfaceRegion { id: contourRegion; surface: expandedSurface }
    ContinuousSurface {
        id: expandedSurface
        objectName: 'island-outer-surface'
        visible: overhang.island.expandProgress > 0
        x: (overhang.width - width) / 2
        y: 0
        width: overhang.island.mainWidth
        height: overhang.island.barHeight + (overhang.island.karaokeShownHeight - overhang.island.barHeight) * overhang.island.expandProgress
        extent: Metrics.attachedRadius
        concaveShoulder: Metrics.attachedShoulder
        joinOffset: overhang.island.barHeight
        // The full contour, bar strip included, keeps the pointer and the input mask; only the part
        // below the bar is painted, so the shoulders leave the bar's bottom edge instead of laying a
        // second strip over the bar.
        fill: 'transparent'
        clipContent: false
        HoverHandler {
            id: expandedHover
            enabled: overhang.island.expanded
            blocking: false
        }
        Item {
            objectName: 'island-overhang-paint'
            y: expandedSurface.joinOffset
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            opacity: overhang.island.expandProgress
            Shape {
                y: -expandedSurface.joinOffset
                width: expandedSurface.width
                height: expandedSurface.height
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.tokens.surface
                    strokeColor: 'transparent'
                    PathSvg { path: expandedSurface.contour || 'M 0 0' }
                }
            }
        }
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            objectName: 'island-expanded-menu-trigger'
            enabled: overhang.island.expanded
            acceptedButtons: Qt.LeftButton
            onPressed: overhang.island.activated()
            onWheel: function(wheel) { overhang.island.handleWheel(wheel, 'main') }
        }
        // Layer 2: the song's item as a tab and the card under it, one shape in the cover's colour.
        KaraokeNotch {
            id: karaokeNotch
            objectName: 'island-karaoke-notch'
            x: (parent.width - width) / 2
            y: overhang.island.karaokeTabTop
            width: overhang.island.karaokeCardWidth
            cardHeight: overhang.island.karaokeCardHeight
            progress: overhang.island.expandProgress
            hover: overhang.island.hoverProgress
            services: overhang.island.services
            player: overhang.island.player
            consumerId: overhang.island.consumerId
            lines: overhang.island.lines
            lineIndex: overhang.island.lineIndex
            gap: overhang.island.gap
            position: overhang.island.position
            text: overhang.island.text
            plural: overhang.island.plural
        }
    }
}
