import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme
import '../../logic/center-panel.mjs' as CenterLogic

// A separate surface on the bar's layer keeps pointer input below the bar on Hyprland
// without drawing above the screenshot overlay, as an xdg popup would.
PanelWindow {
    id: root

    required property Item barItem
    required property point windowOrigin
    required property real barHeight
    required property real mainX
    required property real mainWidth
    required property bool expanded
    required property real expandProgress
    required property real hoverProgress
    required property var services
    required property var player
    required property string consumerId
    required property var lines
    required property int lineIndex
    required property int gap
    required property real position
    required property var text
    required property var plural

    readonly property alias surface: expandedSurface
    readonly property alias region: contourRegion

    signal activated()
    signal wheelMoved(var wheel)

    // Karaoke is a small notch: the song's item in the bar is a tab, and a card hangs from it with the
    // line being sung and the next one, in the cover's colour, inside the bar's colour (the same two
    // layers and outline as the centre's notch, continuous-corners.mjs notchGeometry).
    readonly property real karaokeCardWidth: 352
    readonly property real expandedWidth: karaokeCardWidth + 2 * (Metrics.attachedShoulder + Metrics.activityPadding)
    // The tab's top in the overhang window (the island's place in the bar) and the card's top under it.
    readonly property real karaokeTabTop: (barHeight - CenterLogic.TAB_HEIGHT) / 2
    readonly property real karaokeCardTop: karaokeTabTop + CenterLogic.TAB_HEIGHT + CenterLogic.NOTCH_GAP
    // The card holds the two lines, and grows to hold the player while the pointer is on it.
    readonly property real karaokeLinesHeight: karaokeNotch.linesHeight
    readonly property real karaokeCardHeight: karaokeLinesHeight + (karaokeNotch.focusHeight - karaokeLinesHeight) * hoverProgress
    readonly property real overhangHeight: karaokeCardTop + Math.max(karaokeLinesHeight, karaokeNotch.focusHeight) + Metrics.activityPadding
    readonly property real karaokeShownHeight: karaokeCardTop + karaokeCardHeight + Metrics.activityPadding

    objectName: 'island-overhang-window'
    readonly property var hostWindow: root.barItem.QsWindow.window
    screen: hostWindow ? hostWindow.screen : null
    color: 'transparent'
    // The window spans the bar strip under the island and the overhang below it, at the island's
    // full expanded width, so it never resizes while the island grows; the shape grows inside it.
    anchors { top: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-island-overhang'
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    implicitWidth: Math.ceil(root.expandedWidth)
    implicitHeight: Math.max(1, Math.ceil(root.overhangHeight))
    // The bar window sits at the output's top left, so a point in it is a point on the output.
    margins.left: Math.round(root.windowOrigin.x + root.mainX + (root.mainWidth - root.expandedWidth) / 2)
    margins.top: Math.round(root.windowOrigin.y - (root.barHeight - root.barItem.height) / 2)
    mask: SurfaceRegion { id: contourRegion; surface: expandedSurface }
    ContinuousSurface {
        id: expandedSurface
        objectName: 'island-outer-surface'
        visible: root.expandProgress > 0
        x: (root.width - width) / 2
        y: 0
        width: root.mainWidth
        height: root.barHeight + (root.karaokeShownHeight - root.barHeight) * root.expandProgress
        extent: Metrics.attachedRadius
        concaveShoulder: Metrics.attachedShoulder
        joinOffset: root.barHeight
        // The full contour, bar strip included, keeps the pointer and the input mask; only the part
        // below the bar is painted, so the shoulders leave the bar's bottom edge instead of laying a
        // second strip over the bar.
        fill: 'transparent'
        clipContent: false
        Item {
            objectName: 'island-overhang-paint'
            y: expandedSurface.joinOffset
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            opacity: root.expandProgress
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
            enabled: root.expanded
            acceptedButtons: Qt.LeftButton
            onPressed: root.activated()
            onWheel: function(wheel) { root.wheelMoved(wheel) }
        }
        // Layer 2: the song's item as a tab and the card under it, one shape in the cover's colour.
        KaraokeNotch {
            id: karaokeNotch
            objectName: 'island-karaoke-notch'
            x: (parent.width - width) / 2
            y: root.karaokeTabTop
            width: root.karaokeCardWidth
            cardHeight: root.karaokeCardHeight
            progress: root.expandProgress
            hover: root.hoverProgress
            services: root.services
            player: root.player
            consumerId: root.consumerId
            lines: root.lines
            lineIndex: root.lineIndex
            gap: root.gap
            position: root.position
            text: root.text
            plural: root.plural
        }
    }
}
