import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components

PanelWindow {
    id: popup
    required property var services
    required property var barWindow
    required property string outputId
    property string surfaceName: ''
    readonly property string visibilityKey: JSON.stringify([outputId, surfaceName])
    property Component surfaceComponent: null
    property Component leftComponent: null
    property Component rightComponent: null
    property Component activityComponent: null
    property bool leftPrepared: false
    property bool rightPrepared: false
    property bool activityPrepared: false
    readonly property alias leftContent: leftBody.item
    readonly property alias rightContent: rightBody.item
    readonly property alias leftContentStatus: leftBody.status
    readonly property alias rightContentStatus: rightBody.status
    // Menu content is built per output on demand: hovering the bar prepares the menu under the
    // pointer in the background, and opening builds whatever is still missing at once.
    function prepareSide(side) {
        if (side === 'left') leftPrepared = true;
        else if (side === 'right') rightPrepared = true;
        else if (side === 'activity') activityPrepared = true;
    }
    // Building ahead of time (OutputHost, the "speed" bar menu mode) is synchronous, one surface per
    // step: an asynchronous incubation can end in Loader.Error when models change while it runs. The
    // load starts first and is then finished at once, as opening does; creating the drawer inside the
    // Loader's `active` change reported a binding loop.
    property bool buildAtOnce: false
    function prebuild(side) {
        prepareSide(side);
        buildAtOnce = true;
    }
    property Component shownComponent: null
    readonly property string surface: services.popups.isOpen(surfaceName, outputId) ? surfaceName : ''
    property string shownSurface: ''
    property int focusGeneration: 0
    property real slideProgress: 0
    property real slideVelocity: 0
    readonly property alias inputRegion: outlineRegion
    readonly property alias focusItem: keyOwner
    readonly property alias attachedSurface: attached
    readonly property alias activitySurface: outline
    readonly property var activityContent: body.item
    readonly property alias activityContentStatus: body.status
    readonly property bool pointerHovered: open && surfaceHover.hovered
    readonly property bool dragOutActive: shownSurface === 'activity' && !!body.item?.dragOutActive
        || shownSurface === 'left' && !!leftBody.item?.dragOutActive
    readonly property bool dragHovered: open && (backgroundDrop.containsDrag
        || (shownSurface === 'left' && !!leftBody.item?.dragHover?.mime)
        || (shownSurface === 'activity' && !!body.item?.dragHovered))
    // `open` is whether the surface is shown. The layer surface itself stays mapped once it has been
    // opened, parked as a single transparent pixel without input: Quickshell destroys a hidden layer
    // window, and building a new window and scene graph on every open cost the first frame 15-25 ms.
    // The exception is an overlay surface (the side panels) on a screen showing a fullscreen window
    // (a game, a video): any mapped overlay surface, even a transparent pixel, stops Hyprland from
    // scanning the window out directly and from tearing, so there the parked surface goes away and
    // the next open builds it again. Top-layer surfaces sit under a fullscreen window and stay.
    property bool open: false
    property bool warm: false
    readonly property bool parked: !open
    readonly property bool fullscreenBelow: (surfaceName === 'left' || surfaceName === 'right')
        && !!services.hyprland && Array.isArray(services.hyprland.fullscreenOutputs)
        && services.hyprland.fullscreenOutputs.indexOf(outputId) >= 0
    visible: open || (warm && !fullscreenBelow)
    screen: barWindow.screen
    WlrLayershell.namespace: "pentad-surface"
    // Fixed per host, so a parked surface never changes layer (which would rebuild it).
    WlrLayershell.layer: surfaceName === 'left' || surfaceName === 'right' ? WlrLayer.Overlay : WlrLayer.Top
    // A parked surface must never hold the keyboard: it stays mapped, so it would keep a focus it
    // was given while open and swallow typing until the user clicked a window.
    WlrLayershell.keyboardFocus: parked ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand
    color: 'transparent'
    readonly property bool sideSurface: shownSurface === 'left' || shownSurface === 'right'
    readonly property int panelWidth: 390
    // On a transparent bar the side panels do not grow out of the bar: each hangs a small gap below
    // it with no shoulder, flush with its screen edge, rounded only toward the middle of the screen.
    readonly property bool detached: services.config.documents.layout.barTransparent === true
    readonly property int sideGap: detached ? Metrics.space2 : 0
    // Such a card keeps shadow room above it too, so its host is placed from the screen's top edge
    // and reaches up over the bar (without input there). Fixed per host, as the layer is.
    readonly property bool overBar: detached && (surfaceName === 'left' || surfaceName === 'right')
    readonly property int sideTop: (overBar ? Math.max(0, barWindow.exclusiveZone) : 0) + sideGap
    readonly property int shoulder: detached && sideSurface ? 0 : Metrics.attachedShoulder
    property int sideSurfaceHeightOverride: 0
    // Transparent room for the overlay shadow on free edges only: never toward the bar seam or a
    // screen edge the surface is flush with.
    readonly property int shadowRoom: Metrics.overlayShadowRoom
    readonly property int bottomRoom: !sideSurface || sideSurfaceHeightOverride > 0 ? shadowRoom : 0
    // The center panel sets its own width in whole cells (features/center); the shoulders and padding go around it.
    readonly property bool ownSurface: !sideSurface && !!body.item && body.item.drawsOwnSurface === true
    readonly property real activityWidth: body.item && body.item.implicitWidth > 0 ? body.item.implicitWidth : 420
    implicitWidth: parked ? 1 : sideSurface ? panelWidth + shoulder + shadowRoom
        : activityWidth + 2 * (shoulder + Metrics.activityPadding) + 2 * shadowRoom
    implicitHeight: parked ? 1 : sideSurface
        ? Math.max(0, sideSurfaceHeightOverride > 0
            ? Math.min(sideSurfaceHeightOverride, barWindow.screen ? barWindow.screen.height : 800) + sideTop + bottomRoom
            : 0)
        : Math.min(Math.max(0, (barWindow.screen ? barWindow.screen.height : 800) - services.config.documents.layout.barHeight - 48),
            Math.max(128, body.implicitHeight + (ownSurface ? 1 : 2) * Metrics.activityPadding)) + bottomRoom
    anchors.top: true
    anchors.bottom: !parked && sideSurface && sideSurfaceHeightOverride <= 0
    anchors.left: shownSurface === 'left'
    anchors.right: shownSurface === 'right'
    margins.top: 0
    exclusionMode: overBar ? ExclusionMode.Ignore : ExclusionMode.Normal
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
            shownComponent = null;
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
                popup.prepareSide(popup.surface);
                popup.shownComponent = popup.surfaceComponent;
                if (!continuing) {
                    popup.slideProgress = 0;
                    popup.slideVelocity = 0;
                }
                popup.open = !!popup.shownComponent;
                if (popup.open) {
                    slideIn.restart();
                    const generation = ++popup.focusGeneration;
                    Qt.callLater(function() {
                        if (generation === popup.focusGeneration && popup.open
                                && popup.surface && popup.shownSurface === popup.surface)
                            keyOwner.forceActiveFocus();
                    });
                }
            } else if (popup.open) {
                ++popup.focusGeneration;
                slideIn.stop();
                if (!slideOut.running) slideOut.restart();
            } else {
                popup.open = false;
                popup.shownSurface = '';
            }
        }
    }
    // A summoned surface is thrown out of the bar by a spring (PentadTravel): most of the way in the
    // first tenth of a second, a little past its place and back. It leaves on a stiffer spring that
    // ends when the free edge reaches the bar. Both carry on from the surface's current place and
    // speed, so turning it around half way never jolts. The progress may pass 1 for a moment; the
    // surfaces read `travel`, which is clamped, because they are flush with the bar or a screen edge;
    // the part past 1 pushes the free edge outward instead, inside the shadow room, so the panel
    // grows out of the bar and settles back without opening a gap at the seam.
    readonly property real travel: Math.min(1, Math.max(0, slideProgress))
    readonly property real overshoot: Math.max(0, slideProgress - 1)
    // The surfaces are soft (PentadJelly): fast travel stretches them along their way and spreads
    // the shoulders at the bar like the neck of a drop; the landing squashes them once. Every part
    // of it stays inside the shadow room and leaves the bar seam and screen edges where they are.
    // Only the outline deforms, by transforms on pieces that keep their shape; content is not scaled.
    readonly property real travelLength: sideSurface ? attached.width : outline.height
    PentadJelly { id: jelly; frameItem: keyOwner; velocity: popup.slideVelocity * popup.travelLength; extent: popup.travelLength; active: popup.open }
    // Half the shadow's blur stays clear past a deformed edge, so the shadow fades out before the window edge.
    readonly property int jellyMargin: Math.round(Metrics.overlayShadowBlur / 2)
    // The smooth motion style fades the content in as the surface arrives; jelly keeps it whole.
    readonly property real contentReveal: jelly.reveal(travel)
    readonly property bool surfaceMoving: slideIn.running || slideOut.running || !jelly.resting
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
        readonly property point pointerGlobalOrigin: !popup.screen ? Qt.point(0, 0) : Qt.point(
            popup.screen.x + (popup.anchors.left ? popup.margins.left
                : popup.anchors.right ? popup.screen.width - popup.width - popup.margins.right
                : (popup.screen.width - popup.width) / 2),
            popup.screen.y + (popup.overBar ? 0 : Math.max(0, popup.barWindow.exclusiveZone)) + popup.margins.top)
        anchors.fill: parent
        visible: popup.open
        clip: true
        focus: true
        Keys.onEscapePressed: popup.services.popups.dismissTop(popup.surfaceName, popup.outputId)
        HoverHandler { id: surfaceHover }
        DropArea {
            id: backgroundDrop
            anchors.fill: parent
            onEntered: drag => { drag.accepted = popup.surface !== ''; }
            onDropped: drop => { drop.accepted = false; }
        }
        AttachedSideSurface {
            id: attached
            readonly property bool fromLeft: popup.shownSurface === 'left'
            readonly property real baseWidth: Math.max(0, parent.width - popup.shadowRoom)
            readonly property real hidden: baseWidth * (1 - popup.travel)
            readonly property real pushed: Math.min(popup.shadowRoom, baseWidth * popup.overshoot)
            // The shoulder spreads toward the middle of the screen and the free edge stretches the
            // same way, both inside the shadow room; the panel's box and its content stay put. A
            // full-height panel is flush at the bottom too and never changes height.
            readonly property real spread: jelly.shoulderFor(popup.shadowRoom - pushed - popup.jellyMargin)
            readonly property var jellyScale: jelly.scaleFor(baseWidth * popup.travel, height,
                popup.shadowRoom - pushed - Math.max(0, spread), popup.bottomRoom - popup.jellyMargin)
            x: fromLeft ? -hidden : popup.shadowRoom + hidden
            y: popup.sideTop
            width: baseWidth
            height: Math.max(0, parent.height - popup.sideTop - popup.bottomRoom)
            shoulderSize: popup.shoulder
            cornerRadius: popup.detached ? Metrics.attachedRadius : 0
            roundBottom: popup.sideSurfaceHeightOverride > 0
            edgeRoom: popup.detached ? popup.shadowRoom : 0
            slack: popup.shadowRoom
            stretch: pushed + (jellyScale.along - 1) * baseWidth * popup.travel
            neck: spread
            acrossScale: jellyScale.across
            contentOpacity: popup.contentReveal
            side: popup.shownSurface
            contentComponent: popup.shownComponent
            loadContent: popup.shownSurface === 'left' ? !popup.leftComponent : !popup.rightComponent
            visible: popup.sideSurface
            enabled: popup.surface !== ''
            Loader {
                id: leftBody
                width: popup.panelWidth
                height: popup.sideSurface ? parent.height
                    : Math.max(0, (popup.screen ? popup.screen.height : 800)
                        - popup.services.config.documents.layout.barHeight)
                sourceComponent: popup.leftComponent
                active: popup.leftPrepared && !!sourceComponent
                // Like the right drawer, keep the content synchronous. An interrupted incubation
                // can leave this Loader in Error with its background still visible.
                asynchronous: false
                visible: popup.shownSurface === 'left'
            }
            Loader {
                id: rightBody
                width: popup.panelWidth
                height: popup.sideSurface ? parent.height
                    : Math.max(0, (popup.screen ? popup.screen.height : 800)
                        - popup.services.config.documents.layout.barHeight)
                sourceComponent: popup.rightComponent
                active: popup.rightPrepared
                // Kept synchronous: incubating the control center asynchronously right after startup
                // ended in Loader.Error ("Object or context destroyed during incubation").
                asynchronous: false
                visible: popup.shownSurface === 'right'
            }
        }
        // The activity surface grows out of the bar: its outline is drawn at the height shown so far
        // while the content slides down with the free edge, and the overshoot pushes the free edge
        // into the shadow room before it settles.
        AttachedTopSurface {
            id: outline
            readonly property real restWidth: Math.max(0, parent.width - 2 * popup.shadowRoom)
            readonly property real baseHeight: Math.max(0, parent.height - popup.bottomRoom)
            readonly property real grown: baseHeight * popup.travel + Math.min(popup.bottomRoom, baseHeight * popup.overshoot)
            // Below the height its corners need, the outline would flatten into a wide ledge under the
            // bar; there it keeps its full corners and slides up behind the bar instead.
            readonly property real cornerFloor: Math.min(baseHeight, radius + shoulder)
            readonly property real tucked: Math.max(0, cornerFloor - grown)
            readonly property real spread: jelly.shoulderFor(popup.shadowRoom - popup.jellyMargin)
            readonly property var jellyScale: jelly.scaleFor(grown, bodyWidth,
                Math.max(0, baseHeight + popup.bottomRoom - grown - popup.jellyMargin),
                popup.shadowRoom - popup.jellyMargin - Math.max(0, spread))
            x: popup.shadowRoom
            y: -tucked
            width: restWidth
            height: baseHeight
            slack: popup.shadowRoom
            shown: grown + tucked
            along: jellyScale.along
            across: jellyScale.across
            neck: spread
            visible: !popup.sideSurface
            // Under a transparent bar there is no bar to wrap the body in: a body with its own card
            // shows that card alone.
            drawn: !(popup.detached && popup.ownSurface)
            // In the bar's colour: the bar wraps what opens from it. A body that draws its own card (the
            // centre's notch, hanging from the island's lit item) sits right under the bar's edge.
            enabled: popup.surface !== ''
            // What of the content shows: all of it, or for a body with its own card, as much as the
            // surface has grown, less the inset under it; the body is told so its card ends there too.
            Item {
                id: reveal
                width: parent.width
                height: popup.ownSurface ? Math.max(0, outline.tucked + outline.grown - Metrics.activityPadding) : parent.height
                clip: popup.ownSurface
                Binding {
                    when: popup.ownSurface && !!body.item && body.item.revealHeight !== undefined
                    target: body.item
                    property: "revealHeight"
                    value: reveal.height - scroller.y
                }
                PentadScrollView {
                    id: scroller
                    x: outline.shoulder + Metrics.activityPadding
                    // A body with its own card does not slide: it hangs from the bar and is uncovered as the
                    // surface grows, so it never parts from what it hangs from.
                    y: popup.ownSurface ? outline.tucked : Metrics.activityPadding - outline.baseHeight * (1 - popup.travel) + outline.tucked
                    width: parent.width - 2 * x
                    height: Math.max(0, outline.baseHeight - (popup.ownSurface ? 1 : 2) * Metrics.activityPadding)
                    contentWidth: availableWidth
                    opacity: popup.contentReveal
                    Loader {
                        id: body
                        width: scroller.availableWidth
                        sourceComponent: popup.activityComponent || popup.shownComponent
                        active: popup.activityComponent ? popup.activityPrepared : popup.open && !popup.sideSurface
                        asynchronous: !popup.buildAtOnce && !(popup.open && popup.shownSurface === 'activity')
                        visible: popup.open && popup.shownSurface === 'activity'
                        height: item ? item.implicitHeight : 0
                    }
                }
            }
        }
    }
    // A palette change fades through a blur instead of snapping (components/PentadRecolorVeil.qml).
    PentadRecolorVeil { source: keyOwner }
    mask: SurfaceRegion {
        id: outlineRegion
        // A parked surface takes no input at all.
        surface: popup.parked ? null : popup.sideSurface ? attached : outline
        // While the surface moves, its whole box takes input; the outline is traced once it rests.
        approximate: popup.surfaceMoving
    }
    Component.onCompleted: services.popups.registerHost(popup)
    Component.onDestruction: services.popups.unregisterHost(popup)
}
