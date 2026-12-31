pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.theme
import "../logic/action-layout.mjs" as ActionLayout

// A Control so keyboard focus (visualFocus) is told apart from pointer focus; arrows inside the
// group count as keyboard too, so the ring shows after an arrow even if the click came first.
// An option is { value, label } with these optional fields: `icon` (a source shown before the
// label), `iconOnly` (show just the icon; the label still names the segment for assistive tech
// and in a hint on hover), `marked` (a small accent dot after the label) and `description` (the
// segment's accessible description, e.g. what the mark means).
Control {
    id: root
    property var options: []
    property var value: undefined
    property string accessibleName: ""
    property color fill: Theme.tokens.surface
    property bool activateOnPress: false
    property bool tabList: false
    property string segmentObjectName: ""
    signal activated(var value)
    property bool keyboardEngaged: false
    readonly property bool ringVisible: activeFocus && (visualFocus || keyboardEngaged) && focusIndex >= 0 && focusIndex < count

    readonly property int count: options ? options.length : 0
    readonly property int selectedIndex: {
        for (let i = 0; i < count; ++i) if (options[i].value === value) return i;
        return -1;
    }
    property int focusIndex: -1
    readonly property real inset: 3
    readonly property real segmentWidth: count > 0 ? Math.max(0, (width - 2 * inset) / count) : 0
    readonly property bool rtl: LayoutMirroring.enabled
    readonly property alias indicator: thumb
    readonly property alias segments: segmentRepeater

    FontMetrics {
        id: labelMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textBody
    }
    readonly property real markSize: Metrics.space1
    readonly property real widestLabel: {
        let widest = 0;
        for (let i = 0; i < count; ++i) {
            const option = options[i];
            const textWidth = labelMetrics.advanceWidth(String(option.label));
            widest = Math.max(widest, ActionLayout.segmentContentWidth(option, textWidth,
                Metrics.statusIcon, Metrics.space2, markSize, Metrics.space1));
        }
        return widest;
    }

    // The least a segment is given before its label is counted; a host that wants the control to
    // hug short labels (a settings row) lowers it.
    property real segmentMinimumWidth: 96
    implicitWidth: Math.max(160, 2 * inset + count * Math.max(segmentMinimumWidth, widestLabel + Metrics.space5))
    implicitHeight: Metrics.controlMedium
    activeFocusOnTab: true
    Accessible.name: accessibleName
    Accessible.role: tabList ? Accessible.PageTabList : Accessible.RadioButton
    Accessible.description: selectedIndex >= 0 ? options[selectedIndex].label : ""

    onActiveFocusChanged: {
        if (activeFocus) focusIndex = selectedIndex >= 0 ? selectedIndex : 0;
        else keyboardEngaged = false;
    }
    onSelectedIndexChanged: if (!activeFocus) focusIndex = selectedIndex

    function moveFocus(target) {
        if (count === 0) return;
        focusIndex = Math.max(0, Math.min(count - 1, target));
    }
    function commit(index) {
        if (index < 0 || index >= count) return;
        activated(options[index].value);
    }

    Keys.onPressed: function(event) {
        const forward = rtl ? Qt.Key_Left : Qt.Key_Right;
        const backward = rtl ? Qt.Key_Right : Qt.Key_Left;
        const current = focusIndex >= 0 ? focusIndex : Math.max(0, selectedIndex);
        if (event.key === forward || event.key === Qt.Key_Down) moveFocus(current + 1);
        else if (event.key === backward || event.key === Qt.Key_Up) moveFocus(current - 1);
        else if (event.key === Qt.Key_Home) moveFocus(0);
        else if (event.key === Qt.Key_End) moveFocus(count - 1);
        else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) commit(current);
        else return;
        keyboardEngaged = true;
        event.accepted = true;
    }

    // Animate the segment index. The width and both markers stay in step on resize.
    function markerX(position) {
        return inset + ActionLayout.segmentOffset(position, count, segmentWidth, rtl);
    }

    // A capsule track (user decision, 2026-10-20); the thumb stays concentric:
    // inner radius = outer radius - inset.
    readonly property real thumbRadius: Math.max(Metrics.radiusTag, height / 2 - inset)
    ContinuousSurface {
        id: track
        anchors.fill: parent
        fill: root.fill
        capsule: true
        opacity: root.enabled ? 1 : Metrics.stateDisabled
    }
    ContinuousSurface {
        id: thumb
        visible: root.selectedIndex >= 0
        property real position: root.selectedIndex
        x: root.markerX(position)
        y: root.inset
        width: root.segmentWidth
        height: Math.max(0, root.height - 2 * root.inset)
        fill: Theme.tokens.surfaceOverlay
        capsule: true
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        Behavior on position {
            enabled: thumb.visible && thumb.position >= 0 && root.selectedIndex >= 0 && !Theme.tokens.reducedMotion
            PentadSpatialAnimation { speed: "fast" }
        }
    }
    Rectangle {
        id: focusRing
        objectName: "segmentedFocusRing"
        visible: root.ringVisible
        property real position: root.focusIndex
        x: root.markerX(position)
        y: root.inset
        width: root.segmentWidth
        height: Math.max(0, root.height - 2 * root.inset)
        radius: root.thumbRadius
        color: "transparent"
        border.width: Metrics.focusRing
        border.color: Theme.tokens.accent
        Behavior on position {
            enabled: focusRing.visible && focusRing.position >= 0 && root.ringVisible && !Theme.tokens.reducedMotion
            PentadSpatialAnimation { speed: "fast" }
        }
    }
    Row {
        x: root.inset
        y: root.inset
        height: Math.max(0, root.height - 2 * root.inset)
        // The labels fade with the track, so a disabled control does not read as a live choice.
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        layoutDirection: root.rtl ? Qt.RightToLeft : Qt.LeftToRight
        Repeater {
            id: segmentRepeater
            model: root.options
            delegate: PentadSegment {
                id: segment
                objectName: root.segmentObjectName !== "" ? root.segmentObjectName + index : ""
                width: root.segmentWidth
                height: Math.max(0, root.height - 2 * root.inset)
                rtl: root.rtl
                tabList: root.tabList
                selected: index === root.selectedIndex
                markSize: root.markSize
                activateOnPress: root.activateOnPress
                onActivated: {
                    root.forceActiveFocus();
                    root.keyboardEngaged = false;
                    root.focusIndex = segment.index;
                    root.commit(segment.index);
                }
            }
        }
    }
}
