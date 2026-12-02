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
    readonly property alias inputRegion: outlineRegion
    readonly property alias focusItem: keyOwner
    readonly property alias attachedSurface: attached
    readonly property alias activitySurface: outline
    readonly property var activityContent: body.item
    readonly property alias activityContentStatus: body.status
    readonly property bool pointerHovered: visible && surfaceHover.hovered
    readonly property bool dragOutActive: shownSurface === 'activity' && !!body.item?.dragOutActive
        || shownSurface === 'left' && !!leftBody.item?.dragOutActive
    readonly property bool dragHovered: visible && (backgroundDrop.containsDrag
        || (shownSurface === 'left' && !!leftBody.item?.dragHover?.mime)
        || (shownSurface === 'activity' && !!body.item?.dragHovered))
    visible: false
    screen: barWindow.screen
    exclusiveZone: 0
    WlrLayershell.namespace: "pentad-surface"
    WlrLayershell.layer: sideSurface ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    color: 'transparent'
    readonly property bool sideSurface: shownSurface === 'left' || shownSurface === 'right'
    readonly property int panelWidth: 390
    readonly property int shoulder: Metrics.attachedShoulder
    property int sideSurfaceHeightOverride: 0
    // Transparent room for the overlay shadow on free edges only: never toward the bar seam or a
    // screen edge the surface is flush with.
    readonly property int shadowRoom: Metrics.overlayShadowRoom
    readonly property int bottomRoom: !sideSurface || sideSurfaceHeightOverride > 0 ? shadowRoom : 0
    implicitWidth: sideSurface ? panelWidth + shoulder + shadowRoom : 508 + 2 * shadowRoom
    implicitHeight: sideSurface
        ? Math.max(0, sideSurfaceHeightOverride > 0
            ? Math.min(sideSurfaceHeightOverride, barWindow.screen ? barWindow.screen.height : 800) + bottomRoom
            : 0)
        : Math.min(Math.max(0, (barWindow.screen ? barWindow.screen.height : 800) - services.config.documents.layout.barHeight - 48),
            Math.max(128, body.implicitHeight + 2 * Metrics.activityPadding)) + bottomRoom
    anchors.top: true
    anchors.bottom: sideSurface && sideSurfaceHeightOverride <= 0
    anchors.left: shownSurface === 'left'
    anchors.right: shownSurface === 'right'
    margins.top: 0
    exclusionMode: ExclusionMode.Normal
    onVisibleChanged: {
        if (typeof services.popups.hostVisibility === 'function') services.popups.hostVisibility(visibilityKey, visible);
        if (!visible) {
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
            popup.visible = false;
        }
        function onChanged() {
            if (popup.surface) {
                const continuing = popup.visible && popup.shownSurface === popup.surface;
                if (continuing && !slideOut.running) return;
                slideIn.stop();
                slideOut.stop();
                popup.shownSurface = popup.surface;
                popup.prepareSide(popup.surface);
                popup.shownComponent = popup.surfaceComponent;
                if (!continuing) popup.slideProgress = 0;
                popup.visible = !!popup.shownComponent;
                if (popup.visible) {
                    slideIn.restart();
                    const generation = ++popup.focusGeneration;
                    Qt.callLater(function() {
                        if (generation === popup.focusGeneration && popup.visible
                                && popup.surface && popup.shownSurface === popup.surface)
                            keyOwner.forceActiveFocus();
                    });
                }
            } else if (popup.visible) {
                ++popup.focusGeneration;
                slideIn.stop();
                if (!slideOut.running) slideOut.restart();
            } else {
                popup.visible = false;
                popup.shownSurface = '';
            }
        }
    }
    // A summoned surface arrives on the default spatial curve: most of the travel in the first
    // fifth, then a soft settle, so it feels there at once and lands without a jolt. It leaves on the
    // effects curve, quickly and without overshoot. The curve may pass 1 for a moment; the surfaces
    // read `travel`, which is clamped, because they are flush with the bar or a screen edge; the part
    // past 1 stretches the free edge outward instead (`stretch`, px), inside the shadow room, so the
    // panel grows out of the bar and settles back without opening a gap at the seam.
    readonly property real travel: Math.min(1, slideProgress)
    readonly property real overshoot: Math.max(0, slideProgress - 1)
    // The surfaces are soft (PentadJelly): fast travel stretches them along their way and spreads
    // the shoulders at the bar like the neck of a drop; the landing squashes them once. Every part
    // of it stays inside the shadow room and leaves the bar seam and screen edges where they are.
    PentadJelly { id: jelly; progress: popup.slideProgress; active: popup.visible }
    // Half the shadow's blur stays clear past a deformed edge, so the shadow fades out before the window edge.
    readonly property int jellyMargin: Math.round(Metrics.overlayShadowBlur / 2)
    readonly property bool surfaceMoving: slideIn.running || slideOut.running || !jelly.resting
    PentadSpatialAnimation { id: slideIn; target: popup; property: 'slideProgress'; to: 1 }
    PentadEffectsAnimation {
        id: slideOut
        target: popup
        property: 'slideProgress'
        to: 0
        onFinished: popup.visible = false
    }
    Item {
        id: keyOwner
        readonly property point pointerGlobalOrigin: Qt.point(
            (popup.screen ? popup.screen.x : 0) + (popup.anchors.left ? popup.margins.left
                : popup.anchors.right ? popup.screen.width - popup.width - popup.margins.right
                : (popup.screen.width - popup.width) / 2),
            (popup.screen ? popup.screen.y : 0) + Math.max(0, popup.barWindow.exclusiveZone) + popup.margins.top)
        anchors.fill: parent
        clip: true
        focus: true
        Keys.onEscapePressed: popup.services.popups.dismissTop()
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
            readonly property real stretch: Math.min(popup.shadowRoom, baseWidth * popup.overshoot)
            readonly property real baseWidth: Math.max(0, parent.width - popup.shadowRoom)
            // The shoulder spreads toward the middle of the screen; the item widens by as much, so
            // the panel and its content stay put. A full-height panel is flush at the bottom too
            // and never changes height.
            readonly property real spread: jelly.shoulderFor(popup.shadowRoom - stretch - popup.jellyMargin)
            readonly property var jellyScale: jelly.scaleFor(baseWidth, height,
                popup.shadowRoom - stretch - Math.max(0, spread), popup.bottomRoom)
            x: fromLeft ? -baseWidth * (1 - popup.travel)
                : popup.shadowRoom + baseWidth * (1 - popup.travel) - stretch - spread
            width: baseWidth + stretch + spread
            height: Math.max(0, parent.height - popup.bottomRoom)
            shoulderSize: Metrics.attachedShoulder + spread
            transform: Scale {
                origin.x: attached.fromLeft ? -attached.x : attached.parent.width - attached.x
                origin.y: 0
                xScale: attached.jellyScale.along
                yScale: attached.jellyScale.across
            }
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
                asynchronous: !popup.buildAtOnce && !(popup.visible && popup.shownSurface === 'left')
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
        // The activity surface grows out of the bar: its outline, shoulders included, is drawn at the
        // height shown so far while the content slides down with the free edge, and the overshoot
        // pushes the free edge into the shadow room before it settles.
        ContinuousSurface {
            id: outline
            readonly property real restWidth: Math.max(0, parent.width - 2 * popup.shadowRoom)
            readonly property real baseHeight: Math.max(0, parent.height - popup.bottomRoom)
            readonly property real grown: baseHeight * popup.travel + Math.min(popup.bottomRoom, baseHeight * popup.overshoot)
            // Below the height its corners need, the outline would flatten into a wide ledge under the
            // bar; there it keeps its full corners and slides up behind the bar instead.
            readonly property real cornerFloor: Math.min(baseHeight, extent + concaveShoulder)
            readonly property real tucked: Math.max(0, cornerFloor - grown)
            readonly property real spread: jelly.shoulderFor(popup.shadowRoom - popup.jellyMargin)
            readonly property var jellyScale: jelly.scaleFor(grown, restWidth,
                Math.max(0, baseHeight + popup.bottomRoom - grown - popup.jellyMargin),
                popup.shadowRoom - Math.max(0, spread))
            x: popup.shadowRoom - spread
            y: -tucked
            width: restWidth + 2 * spread
            height: baseHeight + popup.bottomRoom
            shapeHeight: grown + tucked
            transform: Scale {
                origin.x: outline.width / 2
                origin.y: 0
                xScale: outline.jellyScale.across
                yScale: outline.jellyScale.along
            }
            castsShadow: true
            extent: Metrics.attachedRadius
            concaveShoulder: Metrics.attachedShoulder + spread
            joinOffset: 0
            fill: Theme.tokens.surface
            visible: !popup.sideSurface
            enabled: popup.surface !== ''
            PentadScrollView {
                id: scroller
                x: outline.cornerGeometry.shoulder + Metrics.activityPadding
                y: Metrics.activityPadding - outline.baseHeight * (1 - popup.travel) + outline.tucked
                width: parent.width - 2 * x
                height: Math.max(0, outline.baseHeight - 2 * Metrics.activityPadding)
                contentWidth: availableWidth
                Loader {
                    id: body
                    width: scroller.availableWidth
                    sourceComponent: popup.activityComponent || popup.shownComponent
                    active: popup.activityComponent ? popup.activityPrepared : popup.visible && !popup.sideSurface
                    asynchronous: !popup.buildAtOnce && !(popup.visible && popup.shownSurface === 'activity')
                    visible: popup.visible && popup.shownSurface === 'activity'
                    height: item ? item.implicitHeight : 0
                }
            }
        }
    }
    mask: SurfaceRegion {
        id: outlineRegion
        surface: popup.sideSurface ? attached : outline
        // The outline changes on every frame while the surface moves; tracing it each time is too
        // slow, so the whole surface box takes input until it rests.
        approximate: popup.surfaceMoving
    }
    Component.onCompleted: services.popups.registerHost(popup)
    Component.onDestruction: {
        services.popups.unregisterHost(popup);
        if (typeof services.popups.hostVisibility === 'function') services.popups.hostVisibility(visibilityKey, false);
        services.popups.closeSurface(surfaceName, outputId);
    }
}
