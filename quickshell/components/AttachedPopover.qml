pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import QtQuick.Shapes
import QtQuick.Window
import qs.theme
import "../logic/attached-popover.mjs" as PopoverGeometry
import "../logic/bar-attachment.mjs" as BarAttachment
import "../logic/bar-edge.mjs" as BarEdge
import "../logic/continuous-corners.mjs" as CornerGeometry

Item {
    id: root
    property Item anchorItem: null
    property Item barItem: null
    readonly property Item attachedBar: {
        let item = barItem || anchorItem;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }
    readonly property Item decoratedBar: placement === "right" ? null : attachedBar
    // A filled strip keeps its wide shoulders, including when keyboard focus or karaoke
    // temporarily fills a transparent bar. Without a strip, use a small join on the visible plate.
    // Off the top edge (BarPlace) a bar menu is always a free card beside the bar.
    readonly property bool besideBar: !!decoratedBar && !BarPlace.top
    readonly property bool detached: !!decoratedBar && (besideBar || decoratedBar.capsuleMode === true
        || (decoratedBar.capsuleMode === undefined && decoratedBar.transparent === true))
    readonly property real detachedGap: Metrics.space2
    readonly property var capsuleAttachment: opened && detached && !besideBar && typeof decoratedBar.attachmentFor === "function"
        ? decoratedBar.attachmentFor(anchorItem) : null
    property color fill: Theme.tokens.surface
    property var manager: null
    property Item contentItem: defaultContent
    readonly property var ownerWindow: anchorItem ? anchorItem.QsWindow.window : null
    property bool grabFocus: true
    property bool focusManagedExternally: false
    property bool pointerDismissEnabled: true
    property bool pointerIntentDebug: false
    property string placement: "below"
    // The neck that joins a popover without a bar to its trigger: its height and the radius of its shoulders.
    property real neckHeight: 12
    property real neckShoulder: 10
    // Moves the seam up into the trigger, so a body can begin beside the trigger rather than under it.
    property real seamOffset: 0
    readonly property bool opened: popup.visible
    readonly property alias surface: surfaceItem
    readonly property alias window: popup
    readonly property alias pointerIntent: pointerIntent
    readonly property real availableContentHeight: contentHost.height
    default property alias content: defaultContent.data
    property bool contentWidthFollowsPopover: false
    property bool contentHeightFollowsPopover: false
    property Item focusBeforeOpen: null
    // var, not Window: Item.Window.window is a plain QQuickWindow under Quickshell, and assigning it to a
    // Window property threw, so open() stopped before the popup appeared and no bar menu opened.
    property var focusWindowBeforeOpen: null
    property bool wasOpened: false
    property bool focusRequestedForOpen: false
    property int focusGeneration: 0
    property string closeReason: ""

    signal closed()
    signal contourChanged()

    MenuPointerIntent {
        id: pointerIntent
        anchorItem: root.anchorItem
        surfaceItem: pointerField
        useAnchorCorridor: !popup.sidePlacement
        debugEnabled: root.pointerIntentDebug
        coordinateItem: parentIntent ? parentIntent.coordinateItem
            : root.attachedBar && root.attachedBar.Window.window
                ? root.attachedBar.Window.window.contentItem : null
        coordinateOrigin: parentIntent ? parentIntent.coordinateOrigin
            : Qt.point(popup.sourceScreen ? popup.sourceScreen.x : 0,
                popup.sourceScreen ? popup.sourceScreen.y : 0)
        topReservation: parentIntent ? parentIntent.topReservation : popup.topReservation
        active: root.opened
        pointerDismissEnabled: root.pointerDismissEnabled
        inputRegion: popup.mask
        inputRegionOrigin: Qt.point(popup.placementRect.x
                - (pointerIntent.coordinateItem ? pointerIntent.coordinateOrigin.x : 0),
            popup.placementRect.y - (pointerIntent.coordinateItem ? pointerIntent.coordinateOrigin.y : 0))
        onDismissRequested: root.close("pointer-controller")
    }

    MenuPointerIntentOverlay {
        intent: pointerIntent
        targetScreen: popup.sourceScreen
        debugEnabled: root.pointerIntentDebug
        debugActive: root.opened
    }

    OutsideGrab {
        active: root.opened && root.grabFocus && !root.focusManagedExternally
            && (!root.manager || !root.manager.hosts || !root.manager.hosts.length)
        windows: [popup, root.ownerWindow].filter(window => !!window)
        onCleared: if (root.opened) root.close("outside-click")
    }

    readonly property real contentWidth: {
        let result = 0;
        if (contentItem !== defaultContent)
            return Math.max(contentItem.implicitWidth, contentWidthFollowsPopover ? 0 : contentItem.width);
        for (const child of defaultContent.children)
            if (child.visible) result = Math.max(result, child.x + Math.max(child.width, child.implicitWidth));
        return result;
    }
    readonly property real contentHeight: {
        let result = 0;
        if (contentItem !== defaultContent)
            return contentItem.implicitHeight > 0 ? contentItem.implicitHeight
                : contentHeightFollowsPopover ? 0 : contentItem.height;
        for (const child of defaultContent.children)
            if (child.visible) result = Math.max(result, child.y + Math.max(child.height, child.implicitHeight));
        return result;
    }

    function open() {
        if (!anchorItem || !anchorItem.Window.window || popup.visible) return;
        closeReason = "";
        const generation = ++focusGeneration;
        focusRequestedForOpen = grabFocus;
        focusBeforeOpen = grabFocus ? anchorItem.Window.window.activeFocusItem || anchorItem : null;
        // The control can move to a different window while this menu is still open.
        focusWindowBeforeOpen = focusBeforeOpen ? focusBeforeOpen.Window.window : null;
        wasOpened = true;
        if (manager && typeof manager.registerChild === "function") manager.registerChild(root);
        popup.visible = true;
        if (focusRequestedForOpen) Qt.callLater(function() {
            if (generation === root.focusGeneration && root.opened && root.grabFocus)
                contentHost.forceActiveFocus(Qt.PopupFocusReason);
        });
    }

    function finishClose() {
        if (!wasOpened) return;
        pointerIntent.trace("popup-closed", root.closeReason || "native-popup-dismissal");
        wasOpened = false;
        const generation = ++focusGeneration;
        // Switching between bar menus and the inline activity hands focus to the new surface.
        const restore = focusRequestedForOpen && closeReason !== "bar-handoff";
        focusRequestedForOpen = false;
        if (manager && typeof manager.unregisterChild === "function") manager.unregisterChild(root);
        const target = focusBeforeOpen;
        focusBeforeOpen = null;
        const owner = focusWindowBeforeOpen;
        focusWindowBeforeOpen = null;
        if (restore && owner && (!manager || !manager.childSurface)) Qt.callLater(function() {
            if (generation === root.focusGeneration && !root.opened
                && (!root.manager || !root.manager.childSurface)
                && target && target.visible !== false && target.enabled !== false
                && owner && target.Window && target.Window.window === owner)
                target.forceActiveFocus(Qt.PopupFocusReason);
        });
        closed();
    }

    function close(reason) {
        root.closeReason = reason || "api-close";
        if (popup.visible) popup.visible = false;
    }

    function toggle() {
        if (opened) close();
        else open();
    }

    function requestWindowFrame() {
        if (!popup.visible) return;
        const window = popup.contentItem.Window.window;
        if (window) window.update();
    }

    function requestResizeFrames() {
        resizeRetryCount = 0;
        if (!popup.visible) return;
        resizeFrameRetry.restart();
        requestWindowFrame();
    }

    property int resizeRetryCount: 0

    function layoutContent() {
        if (!contentItem || contentItem === defaultContent) return;
        contentItem.parent = contentHost;
        contentItem.x = 0;
        contentItem.y = 0;
        if (contentWidthFollowsPopover) contentItem.width = contentHost.width;
        else if (decoratedBar) contentItem.width = Math.min(Math.max(contentItem.width, contentItem.implicitWidth), contentHost.width);
        else contentItem.width = Math.max(contentItem.width, contentItem.implicitWidth);
        if (contentHeightFollowsPopover) contentItem.height = contentHost.height;
    }

    onContentItemChanged: {
        if (!contentItem) { contentItem = defaultContent; return; }
        contentWidthFollowsPopover = contentItem !== defaultContent && contentItem.width <= 0;
        contentHeightFollowsPopover = contentItem !== defaultContent
            && contentItem.height <= 0 && contentItem.implicitHeight <= 0;
        defaultContent.visible = contentItem === defaultContent;
        Qt.callLater(layoutContent);
    }

    onAnchorItemChanged: if (!anchorItem) close()
    Component.onDestruction: if (manager && typeof manager.unregisterChild === "function") manager.unregisterChild(root)

    width: 0
    height: 0

    PanelWindow {
        id: popup
        visible: false
        color: "transparent"
        screen: root.ownerWindow ? root.ownerWindow.screen : null
        anchors { top: true; left: true }
        // A card keeps shadow room above it too, so it is placed from the screen's top edge and
        // its room may reach up over the bar.
        exclusionMode: root.detached || !BarPlace.top ? ExclusionMode.Ignore : ExclusionMode.Normal
        WlrLayershell.namespace: "pentad-attached-popover"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.grabFocus ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        readonly property var sourceScreen: screen
        readonly property real topReservation: {
            if (!BarPlace.top) return 0;
            if (pointerIntent.parentIntent) return pointerIntent.parentIntent.topReservation;
            const barWindow = root.attachedBar ? root.attachedBar.QsWindow.window
                : root.ownerWindow && root.ownerWindow.barWindow ? root.ownerWindow.barWindow
                : root.ownerWindow && root.ownerWindow.barFace ? root.ownerWindow : null;
            return barWindow ? Math.max(0, barWindow.exclusiveZone) : 0;
        }
        readonly property real availableBarWidth: Math.max(1, sourceScreen ? sourceScreen.width : 1920)
        readonly property real barContentWidth: !root.attachedBar ? 0
            : root.contentItem !== defaultContent && root.contentItem.implicitWidth > 0
                ? root.contentItem.implicitWidth : root.contentWidth
        readonly property real barContentHeight: root.contentHeight
        readonly property bool sidePlacement: root.placement === "right"
        readonly property Item barAttachment: root.decoratedBar
        // The surface keeps its size and place; the window adds shadow room on its free edges.
        // Only side menus float free at the top, the rest meet the bar or their trigger there.
        readonly property real shadowRoom: Metrics.overlayShadowRoom
        readonly property real topRoom: sidePlacement || root.detached ? shadowRoom : 0
        readonly property real surfaceWidth: Math.max(0, width - 2 * shadowRoom)
        readonly property real surfaceHeight: Math.max(0, height - topRoom - shadowRoom)
        readonly property real surfaceImplicitWidth: barAttachment
            ? Math.min(Math.max(1, availableBarWidth - 2 * edgeGap),
                barContentWidth + 2 * ((root.detached ? 0 : Metrics.attachedShoulder) + 16))
            : Math.min(availableBarWidth, Math.max(100, root.contentWidth + 24))
        implicitWidth: surfaceImplicitWidth + 2 * shadowRoom
        readonly property real preferredHeight: sidePlacement
            ? Math.max(48, barContentHeight + 24)
            : barAttachment
            ? Math.max(root.detached ? 2 * Metrics.attachedRadius : Metrics.attachedShoulder + Metrics.attachedRadius,
                barContentHeight + 32 + (root.capsuleAttachment
                    ? root.capsuleAttachment.neckHeight + BarAttachment.barNeck.shoulder : 0))
            : Math.max(56, root.contentHeight + 48)
        readonly property real surfaceImplicitHeight: Math.min(preferredHeight, sourceScreen
            ? sidePlacement ? sourceScreen.height
                : root.besideBar ? Math.max(1, sourceScreen.height - BarPlace.insets.top - BarPlace.insets.bottom - 2 * root.detachedGap)
                : Math.max(1, sourceScreen.y + sourceScreen.height - seamY - (root.detached ? 2 * root.detachedGap : 0))
            : 1080)
        implicitHeight: surfaceImplicitHeight + topRoom + shadowRoom
        onImplicitWidthChanged: Qt.callLater(root.requestResizeFrames)
        onImplicitHeightChanged: Qt.callLater(root.requestResizeFrames)
        readonly property rect anchorRect: {
            if (!popup.visible || !root.anchorItem || !root.anchorItem.Window.window) return Qt.rect(0, 0, 1, 1);
            const window = root.anchorItem.Window.window;
            let item = root.anchorItem;
            while (item) { item.x; item.y; item.width; item.height; item = item.parent; }
            const transform = root.ownerWindow ? root.ownerWindow.windowTransform : window.x + window.y;
            const mapped = pointerIntent.globalPoint(root.anchorItem, { x: 0, y: 0 });
            const offset = pointerIntent.coordinateItem ? pointerIntent.coordinateOrigin : { x: 0, y: 0 };
            const point = { x: mapped.x + offset.x, y: mapped.y + offset.y };
            return Qt.rect(point.x, point.y, root.anchorItem.width, root.anchorItem.height);
        }
        readonly property real seamY: {
            if (!popup.visible) return 0;
            if (popup.capsulePoint) return popup.capsulePoint.y;
            const edge = root.decoratedBar || root.barItem || root.anchorItem;
            if (!edge) return 0;
            let item = edge;
            while (item) { item.x; item.y; item.width; item.height; item = item.parent; }
            const transform = root.ownerWindow ? root.ownerWindow.windowTransform : null;
            return pointerIntent.globalPoint(edge, { x: 0, y: edge.height }).y
                + (pointerIntent.coordinateItem ? pointerIntent.coordinateOrigin.y : 0) - root.seamOffset;
        }
        readonly property var capsulePoint: {
            if (!popup.visible || !root.capsuleAttachment) return null;
            const offset = pointerIntent.coordinateItem ? pointerIntent.coordinateOrigin : { x: 0, y: 0 };
            const point = pointerIntent.globalPoint(root.decoratedBar, {
                x: root.capsuleAttachment.centerX, y: root.capsuleAttachment.seamY
            });
            return { centerX: point.x + offset.x, y: point.y + offset.y,
                neckWidth: root.capsuleAttachment.neckWidth, neckHeight: root.capsuleAttachment.neckHeight };
        }
        readonly property real edgeGap: {
            if (!root.detached) return 0;
            const margin = Math.min(root.detachedGap, (availableBarWidth - 1) / 2);
            if (!capsulePoint || !sourceScreen) return margin;
            // Keep at least a pixel of body on both sides of an unusually edge-close trigger.
            return Math.max(0, Math.min(margin, capsulePoint.centerX - sourceScreen.x - 1,
                sourceScreen.x + availableBarWidth - capsulePoint.centerX - 1));
        }
        readonly property var placementAnchor: capsulePoint && root.placement !== "below-start"
            ? Qt.rect(capsulePoint.centerX, anchorRect.y, 0, anchorRect.height) : anchorRect
        // Beside a bar on another edge: in line with the trigger, on the bar's inner side.
        readonly property var besideRect: {
            if (!root.besideBar || !sourceScreen) return null;
            const card = BarEdge.cardBeside(BarPlace.edge, BarPlace.size,
                { x: anchorRect.x - sourceScreen.x, y: anchorRect.y - sourceScreen.y, width: anchorRect.width, height: anchorRect.height },
                { width: surfaceImplicitWidth, height: surfaceImplicitHeight }, sourceScreen, root.detachedGap);
            return { x: card.x + sourceScreen.x, y: card.y + sourceScreen.y, width: card.width, height: card.height };
        }
        readonly property var placementRect: besideRect || PopoverGeometry.popoverPlacement(placementAnchor,
            { x: (sourceScreen ? sourceScreen.x : 0) + edgeGap, y: sourceScreen ? sourceScreen.y : 0,
                width: availableBarWidth - 2 * edgeGap, height: sourceScreen ? sourceScreen.height : 1080 },
            surfaceImplicitWidth, surfaceImplicitHeight, root.placement, seamY + (capsulePoint ? 0 : edgeGap))
        margins.left: placementRect.x - shadowRoom - (sourceScreen ? sourceScreen.x : 0)
        margins.top: placementRect.y - topRoom - (sourceScreen ? sourceScreen.y : 0) - (root.detached ? 0 : topReservation)
        mask: SurfaceRegion { surface: surfaceItem; active: popup.visible && surfaceItem.visible }

        readonly property real triggerCenterX: {
            if (!root.anchorItem || !root.anchorItem.Window.window) return surfaceWidth / 2;
            const placementTransform = popup.windowTransform;
            const sourceTransform = root.anchorItem.Window.window.windowTransform;
            return anchorRect.x + anchorRect.width / 2 - placementRect.x;
        }
        readonly property var capsuleNeck: BarAttachment.fitBarNeck(capsulePoint, placementRect.x, surfaceWidth)
        readonly property var geometry: {
            if (sidePlacement) {
                const side = CornerGeometry.surfaceGeometry(surfaceWidth, surfaceHeight, Metrics.radiusLarge);
                return { path: side.path, contentLeft: 0, contentRight: surfaceWidth, bodyTop: 0, radius: side.radius };
            }
            if (!root.attachedBar)
                return PopoverGeometry.attachedPopoverGeometry(
                    surfaceWidth, surfaceHeight, triggerCenterX, root.anchorItem ? Math.max(32, Math.min(64, root.anchorItem.width)) : 40,
                    root.neckHeight, 20, root.neckShoulder);
            if (capsuleNeck)
                return PopoverGeometry.attachedPopoverGeometry(surfaceWidth, surfaceHeight,
                    capsuleNeck.center, capsuleNeck.width, capsuleNeck.height,
                    Metrics.attachedRadius, BarAttachment.barNeck.shoulder);
            if (root.detached) {
                const card = CornerGeometry.surfaceGeometry(surfaceWidth, surfaceHeight, Metrics.attachedRadius);
                return { path: card.path, contentLeft: 0, contentRight: surfaceWidth, bodyTop: 0, radius: card.radius };
            }
            const contour = CornerGeometry.surfaceGeometry(
                surfaceWidth, surfaceHeight, Metrics.attachedRadius, Metrics.attachedShoulder);
            return { path: contour.path, contentLeft: contour.shoulder,
                contentRight: surfaceWidth - contour.shoulder, bodyTop: 0, radius: contour.radius };
        }

        Item {
            id: surfaceItem
            x: popup.shadowRoom
            y: popup.topRoom
            width: popup.surfaceWidth
            height: popup.surfaceHeight
            objectName: "attached-popover-surface"
            readonly property point pointerGlobalOrigin: Qt.point(popup.placementRect.x, popup.placementRect.y)
            containmentMask: surfaceShape
            signal contourChanged()
            Shape {
                id: surfaceShape
                anchors.fill: parent
                containsMode: Shape.FillContains
                preferredRendererType: Shape.CurveRenderer
                layer.enabled: true
                layer.effect: OverlayShadowEffect {}
                ShapePath {
                    fillColor: root.fill
                    strokeColor: "transparent"
                    PathSvg { path: popup.geometry.path || "M 0 0" }
                }
            }
            Item {
                id: pointerField
                // Read one contour snapshot: the anchor can move into or out of the bar in this frame.
                x: popup.geometry.contentLeft
                y: popup.geometry.bodyTop
                width: popup.geometry.contentRight - popup.geometry.contentLeft
                height: Math.max(0, popup.surfaceHeight - y)
            }
            Item {
                id: contentHost
                parent: pointerField
                x: popup.barAttachment ? 16 : 12
                y: popup.barAttachment ? 16 : 12
                width: Math.max(0, pointerField.width - 2 * x)
                height: Math.max(0, pointerField.height - 2 * y)
                focus: root.grabFocus
                objectName: "attached-popover-content"
                onWidthChanged: root.layoutContent()
                onHeightChanged: root.layoutContent()
                Keys.priority: Keys.BeforeItem
                Keys.onEscapePressed: function(event) { event.accepted = true; root.close("escape"); }
                Item {
                    id: defaultContent
                    width: parent.width
                    height: parent.height
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                resizeFrameRetry.stop();
                root.finishClose();
            } else Qt.callLater(root.requestResizeFrames);
        }
        onWindowTransformChanged: { root.contourChanged(); surfaceItem.contourChanged(); }
        onGeometryChanged: { root.contourChanged(); surfaceItem.contourChanged(); }
        onTriggerCenterXChanged: { root.contourChanged(); surfaceItem.contourChanged(); }
        onWidthChanged: { root.contourChanged(); surfaceItem.contourChanged(); root.layoutContent(); }
        onHeightChanged: { root.contourChanged(); surfaceItem.contourChanged(); root.layoutContent(); }
    }

    Timer {
        id: resizeFrameRetry
        interval: 32
        repeat: true
        onTriggered: {
            if (!popup.visible || root.resizeRetryCount >= 8) { stop(); return; }
            root.requestWindowFrame();
            root.resizeRetryCount++;
            if (Math.abs(popup.height - popup.implicitHeight) < 1
                && Math.abs(popup.width - popup.implicitWidth) < 1) stop();
        }
    }
}
