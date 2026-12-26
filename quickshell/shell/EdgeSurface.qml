import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../logic/bar-edge.mjs" as BarEdge

// One menu of a bar that is not at the top (shell/EdgeBarWindow.qml): the tools, the control centre or
// the island's panel, as a free card one gap away from the bar. Nothing here joins the bar, so a menu
// is a window of its own; logic/bar-edge.mjs says where its card stands and which side it comes from.
// It answers to the popup manager and to DragIngress the way SurfaceHost and ActivityStage do.
PanelWindow {
    id: popup
    required property var services
    required property var barWindow
    required property string outputId
    // 'left', 'right' or 'activity'.
    required property string surfaceName
    required property Component contentComponent
    // The part of the bar the island's panel stands in line with, on the screen.
    property rect anchorRect: Qt.rect(0, 0, 0, 0)
    readonly property string visibilityKey: JSON.stringify([outputId, surfaceName])
    readonly property bool sideSurface: surfaceName !== 'activity'

    // ---- content: built on demand (hover or open), or ahead of time (OutputHost) ----
    property bool prepared: false
    property bool buildAtOnce: false
    readonly property bool leftPrepared: prepared
    readonly property bool rightPrepared: prepared
    readonly property bool activityPrepared: prepared
    readonly property var leftContent: surfaceName === 'left' ? body.item : null
    readonly property var rightContent: surfaceName === 'right' ? body.item : null
    readonly property var activityContent: surfaceName === 'activity' ? body.item : null
    readonly property alias contentStatus: body.status
    function prepareSide(side) { if (side === surfaceName) prepared = true; }
    function prebuild(side) {
        prepareSide(side);
        buildAtOnce = true;
    }

    // ---- open, parked, closed: as in SurfaceHost ----
    readonly property string surface: services.popups.isOpen(surfaceName, outputId) ? surfaceName : ''
    property string shownSurface: ''
    property int focusGeneration: 0
    property real slideProgress: 0
    property real slideVelocity: 0
    property bool open: false
    property bool warm: false
    readonly property bool parked: !open
    readonly property bool fullscreenBelow: sideSurface && !!services.hyprland
        && Array.isArray(services.hyprland.fullscreenOutputs) && services.hyprland.fullscreenOutputs.indexOf(outputId) >= 0
    readonly property alias inputRegion: cardRegion
    readonly property alias focusItem: keyOwner
    readonly property alias activitySurface: rest
    readonly property bool pointerHovered: open && surfaceHover.hovered
    readonly property bool dragOutActive: open && !!body.item?.dragOutActive
    readonly property bool dragHovered: open && (backgroundDrop.containsDrag || !!body.item?.dragHover?.mime || body.item?.dragHovered === true)
    readonly property bool surfaceMoving: slideIn.running || slideOut.running
    // What of this window takes the pointer, for the sheet that closes menus on an outside press.
    readonly property var outsideExempt: open ? [rest] : []

    // ---- place ----
    readonly property int panelWidth: 390
    readonly property int gap: Metrics.space2
    readonly property int padding: sideSurface ? 0 : Metrics.space3
    // The island's row stands on the bar at the top edge; here it has a strip of its own in the card.
    readonly property int crownHeight: sideSurface ? 0 : 40
    readonly property rect screenRect: Qt.rect(0, 0, barWindow.screen ? barWindow.screen.width : 1280, barWindow.screen ? barWindow.screen.height : 800)
    readonly property size cardSize: sideSurface ? Qt.size(panelWidth, screenRect.height)
        : Qt.size((body.item && body.item.implicitWidth > 0 ? body.item.implicitWidth : 420) + 2 * padding,
            Math.max(128, (body.item ? body.item.implicitHeight : 0) + crownHeight + 2 * padding))
    readonly property var card: BarEdge.surfaceCard(surfaceName, BarPlace.edge, BarPlace.size, cardSize, anchorRect, screenRect, gap)
    // The island's panel changes its size as its scenes change; its window holds the whole work area,
    // so the card never waits for a window to follow it.
    readonly property var frame: sideSurface ? BarEdge.cardWindow(card, BarPlace.edge, BarPlace.size, screenRect, Metrics.overlayShadowRoom)
        : BarEdge.workArea(BarPlace.edge, BarPlace.size, screenRect)
    readonly property real travel: Math.max(0, slideProgress)
    readonly property var slide: BarEdge.slideOffset(card.from, card, gap, Theme.tokens.reducedMotion ? 1 : travel)

    visible: open || (warm && !fullscreenBelow)
    screen: barWindow.screen
    color: 'transparent'
    anchors { top: true; left: true }
    margins.left: frame.x
    margins.top: frame.y
    implicitWidth: parked ? 1 : Math.max(1, frame.width)
    implicitHeight: parked ? 1 : Math.max(1, frame.height)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "pentad-surface"
    WlrLayershell.layer: sideSurface ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: parked ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand

    onOpenChanged: {
        if (open) warm = true;
        if (typeof services.popups.hostVisibility === 'function') services.popups.hostVisibility(visibilityKey, open);
        if (!open) {
            keyOwner.focus = false;
            ++focusGeneration;
            slideIn.stop();
            slideOut.stop();
            if (surface && shownSurface === surface) services.popups.closeSurface(surfaceName, outputId);
            shownSurface = '';
        }
    }
    Connections {
        target: popup.services.popups
        function onCapturePreparing() {
            slideIn.stop();
            slideOut.stop();
            popup.open = false;
        }
        function onChanged() {
            if (popup.surface) {
                const continuing = popup.open && popup.shownSurface === popup.surface;
                if (continuing && !slideOut.running) return;
                slideIn.stop();
                slideOut.stop();
                popup.shownSurface = popup.surface;
                popup.prepared = true;
                if (!continuing) {
                    popup.slideProgress = 0;
                    popup.slideVelocity = 0;
                }
                popup.open = true;
                slideIn.restart();
                const generation = ++popup.focusGeneration;
                Qt.callLater(function() {
                    if (generation === popup.focusGeneration && popup.open && popup.surface)
                        keyOwner.forceActiveFocus();
                });
            } else if (popup.open) {
                ++popup.focusGeneration;
                slideIn.stop();
                if (!slideOut.running) slideOut.restart();
            }
        }
    }
    PentadTravel { id: slideIn; target: popup; frameItem: keyOwner; to: 1 }
    PentadTravel {
        id: slideOut
        target: popup
        frameItem: keyOwner
        to: 0
        onFinished: popup.open = false
    }
    Item {
        id: keyOwner
        readonly property point pointerGlobalOrigin: Qt.point((popup.screen ? popup.screen.x : 0) + popup.frame.x,
            (popup.screen ? popup.screen.y : 0) + popup.frame.y)
        anchors.fill: parent
        visible: popup.open
        focus: true
        Keys.onEscapePressed: popup.services.popups.dismissTop(popup.surfaceName, popup.outputId)
        // The card's place at rest: input never follows the slide.
        Item {
            id: rest
            x: popup.card.x - popup.frame.x
            y: popup.card.y - popup.frame.y
            width: popup.card.width
            height: popup.card.height
            HoverHandler { id: surfaceHover }
            DropArea {
                id: backgroundDrop
                anchors.fill: parent
                onEntered: drag => { drag.accepted = popup.surface !== ''; }
                onDropped: drop => { drop.accepted = false; }
            }
        }
        ContinuousSurface {
            id: cardSurface
            x: rest.x + popup.slide.x
            y: rest.y + popup.slide.y
            width: rest.width
            height: rest.height
            extent: Metrics.attachedRadius
            fill: Theme.tokens.surface
            castsShadow: true
            opacity: Theme.tokens.reducedMotion ? Math.min(1, popup.travel) : 1
            enabled: popup.surface !== ''
            // The row of the island's panel (CenterPanel crownHost).
            Item {
                id: crown
                x: popup.padding
                y: popup.padding
                z: 1
                width: parent.width - 2 * popup.padding
                height: popup.crownHeight
                clip: true
            }
            Item {
                id: sideHost
                anchors.fill: parent
                visible: popup.sideSurface
            }
            Item {
                id: noIsland
                readonly property bool capsuleMode: false
                readonly property rect plateRect: Qt.rect(0, 0, 0, 0)
            }
            PentadScrollView {
                id: scroller
                visible: !popup.sideSurface
                x: popup.padding
                y: crown.y + crown.height
                width: crown.width
                height: Math.max(0, parent.height - y - popup.padding)
                contentWidth: availableWidth
                clip: contentHeight > height + 0.5
            }
            Loader {
                id: body
                parent: popup.sideSurface ? sideHost : scroller.contentItem.contentItem || scroller.contentItem
                width: popup.sideSurface ? popup.panelWidth : scroller.availableWidth
                height: popup.sideSurface ? cardSurface.height : item ? item.implicitHeight : 0
                sourceComponent: popup.contentComponent
                active: popup.prepared
                // The side panels stay synchronous (SurfaceHost says why).
                asynchronous: !popup.sideSurface && !popup.buildAtOnce && !popup.open
                visible: popup.open
            }
            Binding {
                when: !popup.sideSurface && !!body.item && body.item.crownHost !== undefined
                target: body.item
                property: "crownHost"
                value: crown
            }
            Binding {
                when: !popup.sideSurface && !!body.item && body.item.barHeight !== undefined
                target: body.item
                property: "barHeight"
                value: popup.crownHeight
            }
            // Never the two flowing capsules of a transparent top bar: there is no island to join.
            Binding {
                when: !popup.sideSurface && !!body.item && body.item.floatingHost !== undefined
                target: body.item
                property: "floatingHost"
                value: noIsland
            }
            Binding {
                when: !popup.sideSurface && !!body.item && body.item.notchShown !== undefined
                target: body.item
                property: "notchShown"
                value: popup.surface !== ''
            }
        }
    }
    PentadRecolorVeil { source: keyOwner }
    mask: Region {
        id: cardRegion
        item: popup.parked ? null : rest
    }
    Component.onCompleted: services.popups.registerHost(popup)
    Component.onDestruction: services.popups.unregisterHost(popup)
}
