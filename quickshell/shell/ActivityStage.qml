import QtQuick
import qs.theme
import qs.components
import QtQuick.Shapes

// What opens from the bar's centre, drawn in the bar's own window. A shape that touches the bar is
// never split between two windows: the windows of a Wayland session are drawn and moved apart from
// each other, so a tab in one and its card in another part for a frame whenever either moves. Here
// the bar, the tab that rises from it and the card that hangs from the tab are one scene, and their
// places are read from the items themselves on every frame.
//
// The item is the surface's box under the bar: its outline with the shoulders, the padding and the
// shadow room. The bar's window grows down once to hold it when it opens and shrinks back once it
// has closed; nothing about the window moves in between.
//
// It answers to the popup manager as a menu host does (shell/SurfaceHost.qml): `open`, the content,
// the input region, the focus owner.
Item {
    id: stage
    required property var services
    // The bar's window, which this is drawn in.
    required property var barWindow
    required property string outputId
    readonly property string surfaceName: 'activity'
    readonly property string visibilityKey: JSON.stringify([outputId, surfaceName])
    readonly property var hostWindow: barWindow
    property Component activityComponent: null
    // The strip over the bar that a body with its own card draws its top in (the notch's row and the
    // tab's top): as wide as the body and at its place across, as tall as the bar, cut at the bar's edge.
    property Item crownHost: null
    property real barHeight: 0
    // Where the body stands across this item, for the strip above.
    readonly property real contentLeft: outline.x + scroller.x
    readonly property real contentWidth: body.width
    property bool activityPrepared: false
    // Content is built on demand: hovering the island prepares it in the background, and opening
    // builds whatever is still missing at once. The pointer on the island also gives away that the
    // surface may open, so the bar's window takes its room ahead of the first frame (`primed`).
    property bool primed: false
    function prepareSide(side) {
        if (side !== 'activity') return;
        activityPrepared = true;
        primed = true;
        primedTimer.restart();
    }
    Timer {
        id: primedTimer
        interval: 4000
        onTriggered: stage.primed = false
    }
    property bool buildAtOnce: false
    function prebuild(side) {
        prepareSide(side);
        buildAtOnce = true;
    }
    readonly property string surface: services.popups.isOpen(surfaceName, outputId) ? surfaceName : ''
    property string shownSurface: ''
    property int focusGeneration: 0
    property real slideProgress: 0
    property real slideVelocity: 0
    readonly property alias inputRegion: outlineRegion
    readonly property alias focusItem: keyOwner
    readonly property alias activitySurface: outline
    readonly property var activityContent: body.item
    readonly property alias activityContentStatus: body.status
    readonly property bool pointerHovered: open && surfaceHover.hovered
    readonly property bool dragOutActive: open && !!body.item?.dragOutActive
    readonly property bool dragHovered: open && (backgroundDrop.containsDrag || !!body.item?.dragHovered)
    property bool open: false
    readonly property bool parked: !open
    readonly property int shoulder: Metrics.attachedShoulder
    // Transparent room for the overlay shadow on the free edges: never toward the bar.
    readonly property int shadowRoom: Metrics.overlayShadowRoom
    // A body whose outer layer floats free (CenterPanel floatsFree) casts the whole shadow downward
    // with no strip above to take it: it needs more room under it before the window ends.
    readonly property int bottomRoom: shadowRoom + (!!body.item && body.item.floatsFree === true ? Metrics.space4 : 0)
    // A body that draws its own card (the centre's notch) sits right under the bar's edge.
    readonly property bool ownSurface: !!body.item && body.item.drawsOwnSurface === true
    readonly property real activityWidth: body.item && body.item.implicitWidth > 0 ? body.item.implicitWidth : 420
    readonly property real screenHeight: barWindow && barWindow.screen ? barWindow.screen.height : 800
    implicitWidth: activityWidth + 2 * (shoulder + Metrics.activityPadding) + 2 * shadowRoom
    implicitHeight: Math.min(Math.max(0, screenHeight - services.config.documents.layout.barHeight - 48),
        Math.max(128, body.implicitHeight + (ownSurface ? 1 : 2) * Metrics.activityPadding)) + bottomRoom
    width: implicitWidth
    height: implicitHeight
    visible: open
    onOpenChanged: {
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
        target: stage.services.popups
        function onCapturePreparing() {
            slideIn.stop();
            slideOut.stop();
            stage.open = false;
        }
        function onChildrenChanged() {
            // Do not leave an exiting card or its input mask over a newly opened bar menu.
            // Escape and ordinary dismissal still play their normal exit animation.
            if (stage.open && !stage.surface && stage.services.popups.children.some(entry =>
                entry.name === 'bar' && entry.output === stage.outputId)) stage.open = false;
        }
        function onChanged() {
            if (stage.surface) {
                const continuing = stage.open && stage.shownSurface === stage.surface;
                if (continuing && !slideOut.running) return;
                slideIn.stop();
                slideOut.stop();
                stage.shownSurface = stage.surface;
                stage.prepareSide(stage.surface);
                if (!continuing) {
                    stage.slideProgress = 0;
                    stage.slideVelocity = 0;
                }
                stage.open = !!stage.activityComponent;
                if (stage.open) {
                    slideIn.restart();
                    const generation = ++stage.focusGeneration;
                    Qt.callLater(function() {
                        if (generation === stage.focusGeneration && stage.open
                                && stage.surface && stage.shownSurface === stage.surface)
                            keyOwner.forceActiveFocus();
                    });
                }
            } else if (stage.open) {
                ++stage.focusGeneration;
                slideIn.stop();
                if (!slideOut.running) slideOut.restart();
            } else {
                stage.open = false;
                stage.shownSurface = '';
            }
        }
    }
    // The same travel and softness as the side menus (shell/SurfaceHost.qml): thrown out of the bar by
    // a spring, a little past its place and back; the part past 1 pushes the free edge into the shadow
    // room, so nothing opens at the seam.
    readonly property real travel: Math.min(1, Math.max(0, slideProgress))
    readonly property real overshoot: Math.max(0, slideProgress - 1)
    PentadJelly { id: jelly; frameItem: stage; velocity: stage.slideVelocity * outline.height; extent: outline.height; active: stage.open }
    readonly property int jellyMargin: Math.round(Metrics.overlayShadowBlur / 2)
    readonly property real contentReveal: jelly.reveal(travel)
    readonly property bool surfaceMoving: slideIn.running || slideOut.running || !jelly.resting
    PentadTravel { id: slideIn; target: stage; frameItem: stage; to: 1 }
    PentadTravel {
        id: slideOut
        target: stage
        frameItem: stage
        to: 0
        onFinished: stage.open = false
    }
    Item {
        id: keyOwner
        // Where this box stands on the screens, for menus opened from inside it.
        readonly property point pointerGlobalOrigin: {
            let offsets = 0;
            for (let item = keyOwner; item; item = item.parent) offsets += item.x + item.y;
            const here = isFinite(offsets) ? keyOwner.mapToItem(null, 0, 0) : Qt.point(0, 0);
            const screen = stage.barWindow ? stage.barWindow.screen : null;
            return Qt.point((screen ? screen.x : 0) + here.x, (screen ? screen.y : 0) + here.y);
        }
        anchors.fill: parent
        clip: true
        focus: true
        Keys.onEscapePressed: stage.services.popups.dismissTop(stage.surfaceName, stage.outputId)
        HoverHandler { id: surfaceHover }
        DropArea {
            id: backgroundDrop
            anchors.fill: parent
            onEntered: drag => { drag.accepted = stage.surface !== ''; }
            onDropped: drop => { drop.accepted = false; }
        }
        // The surface grows out of the bar: its outline is drawn at the height shown so far while the
        // content is uncovered with the free edge, and the overshoot pushes the free edge into the
        // shadow room before it settles.
        AttachedTopSurface {
            id: outline
            readonly property real restWidth: Math.max(0, parent.width - 2 * stage.shadowRoom)
            readonly property real baseHeight: Math.max(0, parent.height - stage.bottomRoom)
            // A body with a head on the bar (the notch's tab) unrolls from the head's top: the head first,
            // then the surface under the bar, in one move.
            readonly property real head: stage.ownSurface && body.item && body.item.notchHead > 0 ? body.item.notchHead : 0
            readonly property real unrolled: (baseHeight + head) * stage.travel
            readonly property real grown: Math.max(0, unrolled - head) + Math.min(stage.bottomRoom, baseHeight * stage.overshoot)
            // Below the height its corners need, the outline would flatten into a wide ledge under the
            // bar; there it keeps its full corners and slides up behind the bar instead.
            readonly property real cornerFloor: Math.min(baseHeight, radius + shoulder)
            readonly property real tucked: Math.max(0, cornerFloor - grown)
            readonly property real spread: jelly.shoulderFor(stage.shadowRoom - stage.jellyMargin)
            readonly property var jellyScale: jelly.scaleFor(grown, bodyWidth,
                Math.max(0, baseHeight + stage.bottomRoom - grown - stage.jellyMargin),
                stage.shadowRoom - stage.jellyMargin - Math.max(0, spread))
            x: stage.shadowRoom
            y: -tucked
            width: restWidth
            height: baseHeight
            slack: stage.shadowRoom
            shown: grown + tucked
            along: jellyScale.along
            across: jellyScale.across
            neck: spread
            // Under a transparent bar there is no bar to wrap the body in: a body with its own card
            // shows that card alone, with its own shadow.
            drawn: !(stage.ownSurface && stage.services.config.documents.layout.barTransparent === true)
            enabled: stage.surface !== ''
            // What of the content shows: all of it, or for a body with its own card, as much as the
            // surface has grown, less the inset under it; the body is told so its card ends there too.
            // Under a transparent bar a body with its own card brings its outer layer too (CenterPanel
            // floatsFree): the island's capsule flowing into a card round the body's own. The row draws
            // it on the bar; here it is drawn from the bar's edge down, with the shadow.
            Item {
                id: outerLayer
                readonly property bool casting: !outline.drawn && !!body.item && body.item.floatsFree === true
                // Out of the outline's own clip, under it, so the shadow reaches the window's foot.
                parent: outline.parent
                z: -1
                visible: casting
                x: outline.x
                y: outline.y + scroller.y
                width: outline.width
                height: Math.max(0, (parent ? parent.height : 0) - y)
                clip: true
                Shape {
                    x: scroller.x - (parent.casting ? body.item.outerPad : 0)
                    y: parent.casting ? -body.item.outerTop : 0
                    width: parent.casting ? scroller.width + 2 * body.item.outerPad : 0
                    height: parent.casting ? body.item.outerTop + body.item.shownHeight + body.item.outerPad : 0
                    preferredRendererType: Shape.CurveRenderer
                    layer.enabled: parent.casting
                    layer.effect: OverlayShadowEffect {}
                    ShapePath {
                        fillColor: Theme.tokens.surface
                        strokeColor: "transparent"
                        PathSvg { path: outerLayer.casting ? body.item.outerShape.path || "M 0 0" : "M 0 0" }
                    }
                }
            }
            Item {
                id: reveal
                width: parent.width
                height: stage.ownSurface ? Math.max(0, outline.tucked + outline.grown - Metrics.activityPadding) : parent.height
                clip: stage.ownSurface
                Binding {
                    when: stage.ownSurface && !!body.item && body.item.revealHeight !== undefined
                    target: body.item
                    property: "revealHeight"
                    value: Math.max(0, reveal.height - scroller.y)
                }
                Binding {
                    when: stage.ownSurface && !!body.item && body.item.travelShown !== undefined
                    target: body.item
                    property: "travelShown"
                    value: stage.travel
                }
                Binding {
                    when: stage.ownSurface && !!body.item && body.item.headShown !== undefined
                    target: body.item
                    property: "headShown"
                    value: Math.min(outline.head, outline.unrolled)
                }
                Binding {
                    when: !!body.item && body.item.crownHost !== undefined
                    target: body.item
                    property: "crownHost"
                    value: stage.crownHost
                }
                Binding {
                    when: !!body.item && body.item.barHeight !== undefined
                    target: body.item
                    property: "barHeight"
                    value: stage.barHeight
                }
                Binding {
                    when: !!body.item && body.item.notchShown !== undefined
                    target: body.item
                    property: "notchShown"
                    value: stage.surface !== ''
                }
                PentadScrollView {
                    id: scroller
                    x: outline.shoulder + Metrics.activityPadding
                    // A body with its own card does not slide: it hangs from the bar and is uncovered as the
                    // surface grows, so it never parts from what it hangs from.
                    y: stage.ownSurface ? outline.tucked : Metrics.activityPadding - outline.baseHeight * (1 - stage.travel) + outline.tucked
                    width: parent.width - 2 * x
                    height: Math.max(0, outline.baseHeight - (stage.ownSurface ? 1 : 2) * Metrics.activityPadding)
                    contentWidth: availableWidth
                    opacity: stage.contentReveal
                    Loader {
                        id: body
                        width: scroller.availableWidth
                        sourceComponent: stage.activityComponent
                        active: stage.activityPrepared && !!sourceComponent
                        asynchronous: !stage.buildAtOnce && !stage.open
                        visible: stage.open
                        height: item ? item.implicitHeight : 0
                    }
                }
            }
        }
    }
    // A palette change fades through a blur instead of snapping (components/PentadRecolorVeil.qml).
    PentadRecolorVeil { source: keyOwner }
    SurfaceRegion {
        id: outlineRegion
        // A parked surface takes no input at all.
        surface: stage.parked ? null : outline
        // While the surface moves, its whole box takes input; the outline is traced once it rests.
        approximate: stage.surfaceMoving
    }
    Component.onCompleted: services.popups.registerHost(stage)
    Component.onDestruction: services.popups.unregisterHost(stage)
}
