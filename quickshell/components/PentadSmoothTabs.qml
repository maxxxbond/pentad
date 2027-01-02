pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.theme
import "../logic/action-layout.mjs" as ActionLayout

// Tabs whose pill and panels follow one spring, after Kokonut UI's "Smooth tab" (MIT,
// kokonutui.com/docs/navigation/smooth-tab; only its motion numbers are used, no code).
// The capsule pill slides to the chosen tab and the panels slide with it; the panels can also be
// dragged sideways, the pill follows the finger, and a release (or a quick flick) settles on a tab
// with the release velocity carried into the spring. Past either end the drag is rubber-banded.
//
//   PentadSmoothTabs {
//       options: [{ value: "a", label: "One" }, { value: "b", label: "Two" }]
//       Item { /* panel for "One": gets the full width and height of the panel area */ }
//       Item { /* panel for "Two" */ }
//   }
//
// One child per option, in order. Panels beside the current one fade to 35 %.
Control {
    id: root
    property var options: []
    property int currentIndex: 0
    property string accessibleName: ""
    // 0 shows the tab list alone, for a page that swaps its own content when the tab changes.
    property real panelHeight: 220
    property color fill: Theme.tokens.surface
    // The current tab's pill and its label; the game hub draws it on its own ground.
    property color pillFill: Theme.tokens.surfaceOverlay
    property color selectedInk: Theme.tokens.text
    property color focusColor: Theme.tokens.accent
    property bool activateOnPress: false
    // Organizer keeps explicit keyboard activation and the service-owned route.
    // Settings keeps its existing immediate activation; swipe panels stay automatic.
    property bool manualActivation: false
    property bool controlled: false
    property bool navigationFeedback: false
    property int focusIndex: -1
    property bool keyboardEngaged: false
    property bool pointerFocused: false
    readonly property bool ringVisible: activeFocus && (keyboardEngaged || (visualFocus && !pointerFocused))
        && focusIndex >= 0 && focusIndex < count
    // How much larger the strip ends up on screen because it or an ancestor is scaled (the game hub):
    // the surfaces draw their labels at that size so they stay sharp (ContinuousSurface.rasterScale).
    property real rasterScale: 1
    property string segmentObjectName: ""
    readonly property int selectedIndex: currentIndex
    signal activated(int index)
    default property alias panels: strip.data

    // Motion numbers from the source: spring, rubber band, swipe speed (px/ms), axis lock (px), neighbour fade.
    readonly property real springStiffness: 420
    readonly property real springDamping: 38
    readonly property real rubberBand: 0.35
    readonly property real flingSpeed: 0.11
    readonly property real axisLock: 6
    readonly property real neighbourOpacity: 0.35

    readonly property int count: options ? options.length : 0
    readonly property real position: spring.value
    readonly property real inset: Metrics.space1
    readonly property real tabHeight: Metrics.controlMedium
    readonly property real segmentWidth: count > 0 ? Math.max(0, (width - 2 * inset) / count) : 0
    readonly property bool rtl: LayoutMirroring.enabled
    readonly property real direction: rtl ? -1 : 1
    readonly property alias dragging: drag.active
    readonly property alias segments: segmentRepeater
    readonly property alias indicator: pill

    FontMetrics {
        id: labelMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textBody
    }
    readonly property real widestLabel: {
        let widest = 0;
        for (let i = 0; i < count; ++i) {
            const option = options[i];
            const textWidth = labelMetrics.advanceWidth(String(option.label));
            widest = Math.max(widest, ActionLayout.segmentContentWidth(option, textWidth,
                Metrics.statusIcon, Metrics.space2, Metrics.space1, Metrics.space1));
        }
        return widest;
    }
    implicitWidth: Math.max(160, 2 * inset + count * Math.max(96, widestLabel + Metrics.space5))
    implicitHeight: panelHeight > 0 ? tabHeight + Metrics.space3 + panelHeight : tabHeight
    activeFocusOnTab: true
    Accessible.name: accessibleName
    Accessible.role: Accessible.PageTabList
    Accessible.description: currentIndex >= 0 && currentIndex < count ? options[currentIndex].label : ""

    onActiveFocusChanged: {
        if (activeFocus) focusIndex = currentIndex >= 0 && currentIndex < count ? currentIndex : count > 0 ? 0 : -1;
        else keyboardEngaged = false;
        pointerFocused = false;
    }
    onCurrentIndexChanged: if (!manualActivation || !activeFocus) focusIndex = currentIndex >= 0 && currentIndex < count ? currentIndex : -1
    onCountChanged: {
        if (focusIndex >= count || (focusIndex < 0 && count > 0))
            focusIndex = currentIndex >= 0 && currentIndex < count ? currentIndex : count > 0 ? 0 : -1;
    }

    function select(index) {
        if (count === 0) return;
        const next = Math.max(0, Math.min(count - 1, index));
        if (next === currentIndex && !manualActivation) return;
        if (!controlled) currentIndex = next;
        activated(next);
    }
    function placePanels() {
        const items = strip.children;
        for (let i = 0; i < items.length; ++i) {
            items[i].x = direction * i * viewport.width;
            items[i].y = 0;
            items[i].width = viewport.width;
            items[i].height = viewport.height;
            items[i].opacity = 1 - (1 - neighbourOpacity) * Math.min(1, Math.abs(i - position));
        }
    }
    onVisibleChanged: if (!visible) spring.snap()
    onPositionChanged: placePanels()
    onDirectionChanged: placePanels()
    Component.onCompleted: {
        spring.jump(currentIndex);
        placePanels();
    }

    Keys.onPressed: function(event) {
        const forward = rtl ? Qt.Key_Left : Qt.Key_Right;
        const backward = rtl ? Qt.Key_Right : Qt.Key_Left;
        let action = "";
        if (event.key === forward || (manualActivation && event.key === Qt.Key_Down)) action = "next";
        else if (event.key === backward || (manualActivation && event.key === Qt.Key_Up)) action = "previous";
        else if (event.key === Qt.Key_Home) action = "first";
        else if (event.key === Qt.Key_End) action = "last";
        else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) action = "commit";
        const current = manualActivation && focusIndex >= 0 ? focusIndex : currentIndex;
        const result = ActionLayout.navigationTabAction(action, current, count, manualActivation);
        if (!result) return;
        keyboardEngaged = true;
        focusIndex = result.index;
        if (result.activate && result.index >= 0) select(result.index);
        event.accepted = true;
    }

    PentadSpring {
        id: spring
        stiffness: root.springStiffness
        damping: root.springDamping
        target: root.currentIndex
        onTargetChanged: if (!root.visible) snap()
    }
    PentadFrameClock {
        running: root.visible && !spring.settled && !drag.active
        onTriggered: spring.advance(frameTime)
    }

    // Tab list: a capsule track with the pill concentric inside it.
    ContinuousSurface {
        id: track
        width: root.width
        height: root.tabHeight
        fill: root.fill
        capsule: true
        rasterScale: root.rasterScale
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        ContinuousSurface {
            id: pill
            visible: root.currentIndex >= 0 && root.currentIndex < root.count
            x: root.inset + ActionLayout.segmentOffset(root.position, root.count, root.segmentWidth, root.rtl)
            y: root.inset
            width: root.segmentWidth
            height: root.tabHeight - 2 * root.inset
            fill: root.pillFill
            capsule: true
            rasterScale: root.rasterScale
        }
        Rectangle {
            id: focusRing
            objectName: "navigationTabFocusRing"
            // Focus stays above temporary hover/pressed fills and never acts as selection.
            z: 1
            visible: root.ringVisible
            property real markerPosition: root.manualActivation ? root.focusIndex : root.position
            x: root.inset + ActionLayout.segmentOffset(markerPosition, root.count, root.segmentWidth, root.rtl)
            y: root.inset
            width: root.segmentWidth
            height: Math.max(0, root.tabHeight - 2 * root.inset)
            radius: height / 2
            color: "transparent"
            border.width: Metrics.focusRing
            border.color: root.focusColor
            Behavior on markerPosition {
                enabled: root.manualActivation && focusRing.visible && !Theme.tokens.reducedMotion
                PentadSpatialAnimation { speed: "fast" }
            }
        }
        Row {
            x: root.inset
            y: root.inset
            height: root.tabHeight - 2 * root.inset
            layoutDirection: root.rtl ? Qt.RightToLeft : Qt.LeftToRight
            Repeater {
                id: segmentRepeater
                model: root.options
                delegate: PentadSegment {
                    id: tab
                    objectName: root.segmentObjectName !== "" ? root.segmentObjectName + index : ""
                    width: root.segmentWidth
                    height: root.tabHeight - 2 * root.inset
                    rtl: root.rtl
                    tabList: true
                    selected: index === root.currentIndex
                    highlighted: Math.abs(index - root.position) < 0.5
                    selectedInk: root.selectedInk
                    rasterScale: root.rasterScale
                    activateOnPress: root.activateOnPress
                    navigationFeedback: root.navigationFeedback
                    onActivated: {
                        root.forceActiveFocus(Qt.MouseFocusReason);
                        root.keyboardEngaged = false;
                        root.pointerFocused = true;
                        root.focusIndex = tab.index;
                        root.select(tab.index);
                    }
                }
            }
        }
    }

    // Panel area: the strip of panels slides under the clip; dragging it moves the spring directly.
    ContinuousSurface {
        id: viewport
        visible: root.panelHeight > 0
        y: root.tabHeight + Metrics.space3
        width: root.width
        height: root.panelHeight
        extent: Metrics.radiusCard
        onWidthChanged: root.placePanels()
        onHeightChanged: root.placePanels()
        Item {
            id: strip
            x: -root.direction * root.position * viewport.width
            width: viewport.width * Math.max(1, root.count)
            height: viewport.height
            onChildrenChanged: root.placePanels()
        }
        DragHandler {
            id: drag
            property real startPosition: 0
            target: null
            enabled: root.enabled && !Theme.tokens.reducedMotion && root.count > 1
            yAxis.enabled: false
            dragThreshold: root.axisLock
            onActiveChanged: {
                if (active) {
                    startPosition = spring.value;
                    return;
                }
                // pointer speed in px/ms, converted to pages per second for the spring
                const speed = centroid.velocity.x / 1000;
                const swiped = Math.abs(speed) > root.flingSpeed;
                let landing = Math.round(spring.value);
                if (swiped) landing = Math.round(startPosition) + (speed * root.direction < 0 ? 1 : -1);
                landing = Math.max(0, Math.min(root.count - 1, landing));
                const pagesPerSecond = -speed * 1000 * root.direction / Math.max(1, viewport.width);
                root.select(landing);
                spring.launch(pagesPerSecond);
            }
            onTranslationChanged: {
                if (!active) return;
                const raw = startPosition - root.direction * translation.x / Math.max(1, viewport.width);
                const last = root.count - 1;
                const banded = raw < 0 ? raw * root.rubberBand
                    : raw > last ? last + (raw - last) * root.rubberBand : raw;
                spring.kick(banded);
            }
        }
    }
}
