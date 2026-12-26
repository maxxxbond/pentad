pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import QtQuick.Window
import qs.theme
import "../logic/bar-tooltip.mjs" as BarTooltipGeometry
import "../logic/bar-attachment.mjs" as BarAttachment
import "../logic/attached-popover.mjs" as PopoverGeometry
import "../logic/continuous-corners.mjs" as CornerGeometry
import "../logic/jelly.mjs" as JellyLogic

Item {
    id: root
    readonly property var window: sharedTooltip ? sharedTooltip.window : bubble
    property Item anchorItem: parent
    property bool sharedRenderer: false
    property var sourceTooltip: null
    readonly property var sharedTooltip: !sharedRenderer && bar && bar.tooltip ? bar.tooltip : null
    property string text: ""
    property string detail: ""
    property string sizeMode: "auto"
    // Off the bar the tooltip is a plain label: a small rounded plate 6 px from its item, with no
    // neck (the attached neck belongs to the bar, where the bubble grows out of it). `above` puts it
    // over the item, for controls at the bottom of a panel where a label below would cover a field.
    property bool above: false
    readonly property int plainGap: 6
    property bool animateContent: true
    property int delay: Metrics.tooltipDelay
    property bool ready: false
    property int direction: 1
    property int transitionDirection: 1
    property real progress: 1
    readonly property bool captureSuppressed: !!barFace && !!barFace.services?.screenshot?.active
    // An open popover owns the bar: no tooltip of that bar shows over it, not even one held by reveal().
    readonly property bool popoverSuppressed: {
        const popups = barFace && barFace.services ? barFace.services.popups : null;
        const window = barFace ? barFace.QsWindow.window : null;
        return !!popups && !!window && (popups.children || []).some(function(entry) {
            return !!entry.child && entry.child.ownerWindow === window;
        });
    }
    onPopoverSuppressedChanged: if (popoverSuppressed) hold.stop()
    readonly property bool requested: !captureSuppressed && !popoverSuppressed && !!parent && ((visible && ready) || hold.running)
    property real exposure: requested ? 1 : 0
    Behavior on exposure {
        NumberAnimation {
            duration: Motion.medium
            easing.type: Motion.easeStandard
        }
    }
    property string currentText: ""
    property string currentDetail: ""
    property string previousText: ""
    property string previousDetail: ""
    property string lockedBarSizeMode: ""
    // Only a top bar draws its hints as part of itself. On the other edges (BarPlace) a hint is the
    // plain label, on the bar's inner side.
    readonly property Item bar: BarPlace.top ? barFace : null
    readonly property bool besideBar: !BarPlace.top && !!barFace
    readonly property bool plainAbove: besideBar ? BarPlace.edge === "bottom" : above
    readonly property Item barFace: {
        let item = anchorItem;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }

    readonly property bool capsuleMode: !!bar && bar.capsuleMode === true
    readonly property var capsuleAttachment: capsuleMode && !sharedTooltip && (requested || exposure > 0)
        && typeof bar.attachmentFor === "function"
        ? bar.attachmentFor(anchorItem) : null

    function claim(source) {
        dismiss.stop();
        sourceTooltip = source;
        visible = true;
    }
    function release(source) {
        if (sourceTooltip === source) dismiss.restart();
    }
    Timer {
        id: dismiss
        interval: 120
        onTriggered: root.visible = false
    }
    function forget(source) {
        if (sourceTooltip !== source) return;
        dismiss.stop();
        visible = false;
        sourceTooltip = null;
    }
    function reveal(steps) {
        direction = steps < 0 ? -1 : 1;
        ready = true;
        hold.restart();
    }
    function chooseBarSizeMode() {
        if (detail.length || currentDetail.length || (progress < 1 && previousDetail.length)) return "status";
        const measured = Math.ceil(Math.max(
            requestedTextMetrics.width, requestedTextMetrics.advanceWidth,
            currentTextMetrics.width, currentTextMetrics.advanceWidth,
            progress < 1 ? previousTextMetrics.width : 0,
            progress < 1 ? previousTextMetrics.advanceWidth : 0));
        if (measured <= Metrics.barTooltipCompactWidth - bubble.barHorizontalOverhead) return "compact";
        if (measured <= Metrics.barTooltipLabelWidth - bubble.barHorizontalOverhead) return "label";
        return "status";
    }
    function updateContent() {
        if (currentText === text && currentDetail === detail) return;
        if (slide.running && requested && animateContent) return;
        slide.stop();
        previousText = currentText;
        previousDetail = currentDetail;
        currentText = text;
        currentDetail = detail;
        transitionDirection = direction;
        if (animateContent && requested && exposure > 0.2 && previousText && !Theme.tokens.reducedMotion) {
            progress = 0;
            slide.restart();
        } else progress = 1;
    }
    readonly property string automaticBarSizeMode: chooseBarSizeMode()
    readonly property string activeBarSizeMode: {
        if (!bar) return "content";
        if (sizeMode === "compact" || sizeMode === "label" || sizeMode === "status") return sizeMode;
        return lockedBarSizeMode || automaticBarSizeMode;
    }
    onRequestedChanged: {
        if (sharedTooltip) {
            if (requested) sharedTooltip.claim(root);
            else sharedTooltip.release(root);
        }
        if (requested && sizeMode === "auto" && !lockedBarSizeMode) lockedBarSizeMode = automaticBarSizeMode;
        else if (!requested && exposure <= 0) lockedBarSizeMode = "";
    }
    onExposureChanged: if (!requested && exposure <= 0) lockedBarSizeMode = ""
    onSizeModeChanged: {
        if ((requested || exposure > 0) && sizeMode === "auto" && !lockedBarSizeMode)
            lockedBarSizeMode = automaticBarSizeMode;
        else if (sizeMode !== "auto") lockedBarSizeMode = "";
    }
    onAnimateContentChanged: if (!animateContent) {
        if (slide) slide.stop();
        progress = 1;
        Qt.callLater(updateContent);
    }
    onTextChanged: Qt.callLater(updateContent)
    onDetailChanged: Qt.callLater(updateContent)
    Component.onCompleted: updateContent()
    onVisibleChanged: {
        if (!visible) ready = false;
        else if (sharedTooltip && sharedTooltip.exposure > 0) {
            ready = true;
            sharedTooltip.claim(root);
        }
    }
    Component.onDestruction: if (sharedTooltip) sharedTooltip.forget(root)
    Timer {
        interval: root.delay
        running: root.visible && !root.sharedRenderer
        onTriggered: root.ready = true
    }
    Timer { id: hold; interval: 1800 }
    NumberAnimation {
        id: slide
        target: root
        property: "progress"
        from: 0; to: 1
        duration: Theme.tokens.reducedMotion ? 0 : 180
        easing.type: Motion.easeStandard
        onFinished: Qt.callLater(root.updateContent)
    }

    PopupWindow {
        id: bubble
        grabFocus: false
        readonly property alias captureItem: bubbleContent
        visible: !root.captureSuppressed && !root.sharedTooltip && (root.requested || root.exposure > 0)
        color: "transparent"
        mask: Region {}
        readonly property var sourceScreen: root.bar && root.bar.QsWindow.window && root.bar.QsWindow.window.screen
            ? root.bar.QsWindow.window.screen : screen
        readonly property real availableBarWidth: Math.max(1, sourceScreen ? sourceScreen.width : 1920)
        readonly property real barShoulder: 16
        readonly property real barTextPadding: Metrics.space3
        readonly property real barVerticalPadding: 6
        readonly property real barHorizontalOverhead: 2 * (barShoulder + barTextPadding)
        readonly property real barPresetWidth: root.activeBarSizeMode === "compact" ? Metrics.barTooltipCompactWidth
            : root.activeBarSizeMode === "label" ? Metrics.barTooltipLabelWidth : Metrics.barTooltipStatusWidth
        readonly property real barPresetHeight: root.activeBarSizeMode === "compact" ? Metrics.barTooltipCompactHeight
            : root.activeBarSizeMode === "label" ? Metrics.barTooltipLabelHeight : Metrics.barTooltipStatusHeight
        readonly property real barMeasuredLabelWidth: Math.ceil(Math.max(
            currentTextMetrics.width, currentTextMetrics.advanceWidth,
            currentDetailMetrics.width, currentDetailMetrics.advanceWidth,
            previousTextMetrics.width, previousTextMetrics.advanceWidth,
            previousDetailMetrics.width, previousDetailMetrics.advanceWidth))
        readonly property real labelWidth: Math.max(1, Math.min(root.bar
            ? Math.max(1, Math.min(360, Math.min(availableBarWidth, barPresetWidth) - barHorizontalOverhead)) : 360, Math.max(
            root.bar ? barMeasuredLabelWidth : Math.max(
                currentTextMetrics.width, currentDetailMetrics.width,
                previousTextMetrics.width, previousDetailMetrics.width))))
        // The bar tooltip's surface, which glides inside the window (see below).
        readonly property var capsuleNeck: BarAttachment.fitBarNeck(root.capsuleAttachment,
            bubbleContent.x + screenLeftInBar, bubbleContent.width)
        readonly property real neckInset: root.capsuleAttachment
            ? root.capsuleAttachment.neckHeight + BarAttachment.barNeck.shoulder : 0
        readonly property var geometry: {
            if (!root.bar) return { path: "" };
            if (!root.capsuleMode)
                return BarTooltipGeometry.barTooltipGeometry(bubbleContent.width, bubbleContent.height, barShoulder);
            const height = Math.max(0, bubbleContent.height - neckInset);
            const shape = capsuleNeck ? PopoverGeometry.attachedPopoverGeometry(bubbleContent.width,
                bubbleContent.height, capsuleNeck.center, capsuleNeck.width, capsuleNeck.height,
                Metrics.radiusSmall, BarAttachment.barNeck.shoulder)
                : CornerGeometry.surfaceGeometry(bubbleContent.width, height, Metrics.radiusSmall);
            return { path: shape.path, contentLeft: barShoulder, contentRight: bubbleContent.width - barShoulder };
        }
        readonly property real targetWidth: root.bar
            ? Math.min(availableBarWidth, barPresetWidth)
            : Math.ceil(labelWidth) + 24
        readonly property real targetHeight: root.bar ? barPresetHeight : Math.max(28, Math.max(
            currentTextMeasure.implicitHeight + (root.currentDetail ? currentDetailMeasure.implicitHeight : 0),
            previousTextMeasure.implicitHeight + (root.previousDetail ? previousDetailMeasure.implicitHeight : 0))
            + 12)
        // A bar tooltip's window is a still strip as wide as the screen and as tall as the tallest
        // preset, hung under the bar; the surface moves inside it. Moving or resizing a Wayland popup
        // every frame makes the compositor place it late or only at the end, so the tooltip jumped
        // from icon to icon instead of travelling.
        implicitWidth: root.bar ? availableBarWidth : targetWidth
        // On a transparent bar the stable window starts at the top. Only its drawing moves
        // down to the actual capsule; switching sources never repositions the Wayland popup.
        implicitHeight: root.bar ? Math.max(Metrics.barTooltipStatusHeight, targetHeight)
            + (root.capsuleMode ? root.bar.height + BarAttachment.barNeck.inset : 0) : targetHeight
        anchor.item: root.bar || root.anchorItem
        property real animatedCenterX: {
            if (root.capsuleAttachment) return root.capsuleAttachment.centerX;
            if (!root.anchorItem) return 0;
            let item = root.anchorItem;
            while (item && item !== root.bar) { item.x; item.width; item = item.parent; }
            return root.anchorItem.mapToItem(root.bar || root.anchorItem, root.anchorItem.width / 2, 0).x;
        }
        // The screen's left edge in the bar's coordinates: where a bar tooltip's window starts.
        readonly property real screenLeftInBar: {
            if (!root.bar || !root.bar.QsWindow.window || !sourceScreen) return 0;
            const sourceWindowTransform = root.bar.QsWindow.window.windowTransform;
            return sourceScreen.x - root.bar.mapToGlobal(0, 0).x;
        }
        // Beside a side bar the label stands next to its item instead of under it.
        readonly property bool sideways: root.besideBar && BarPlace.vertical
        anchor.rect.x: root.bar ? screenLeftInBar : !sideways ? animatedCenterX - targetWidth / 2
            : BarPlace.edge === "left" ? sideGap : -sideGap
        // How far the item stands from the bar's inner edge, and the label's own gap past that.
        readonly property real sideGap: {
            if (!root.besideBar || !root.anchorItem) return 0;
            for (let item = root.anchorItem; item && item !== root.barFace; item = item.parent) { item.x; item.y; item.width; item.height; }
            const from = root.anchorItem.mapToItem(root.barFace, 0, 0);
            return root.plainGap + (BarPlace.edge === "left" ? root.barFace.width - from.x : BarPlace.edge === "right" ? from.x : from.y);
        }

        // Where the bar tooltip's surface belongs in its window: centred under the hovered item and
        // kept on screen. Its two side edges and its height glide there on springs of the selected
        // motion style (JellyLogic.stepGlide): jelly pours over with a small swing, smooth glides and
        // stops. A tooltip that appears, and every move with reduced motion, lands at once.
        readonly property real targetLeft: Math.max(0, Math.min(width - targetWidth,
            animatedCenterX - screenLeftInBar - targetWidth / 2))
        readonly property var glideTarget: ({ left: targetLeft, right: targetLeft + targetWidth, height: targetHeight })
        readonly property bool animateGeometry: root.sharedRenderer && !!root.bar && root.exposure > 0
            && !Theme.tokens.reducedMotion
        property var glide: ({ left: 0, right: 0, height: 0, leftVelocity: 0, rightVelocity: 0, heightVelocity: 0, lead: 0 })
        property var landedTarget: null
        property bool gliding: false
        function landGlide() {
            gliding = false;
            glide = { left: glideTarget.left, right: glideTarget.right, height: glideTarget.height,
                leftVelocity: 0, rightVelocity: 0, heightVelocity: 0, lead: 0 };
            landedTarget = glideTarget;
        }
        onGlideTargetChanged: {
            if (!animateGeometry || !landedTarget) { landGlide(); return; }
            const lead = JellyLogic.glideLead(landedTarget, glideTarget);
            glide = Object.assign({}, glide, { lead: lead !== 0 ? lead : glide.lead });
            landedTarget = glideTarget;
            gliding = true;
        }
        onAnimateGeometryChanged: if (!animateGeometry && root.exposure <= 0 || Theme.tokens.reducedMotion) landGlide()
        Component.onCompleted: landGlide()
        PentadFrameClock {
            running: bubble.gliding
            onTriggered: {
                if (!bubble.animateGeometry) { bubble.landGlide(); return; }
                const next = JellyLogic.stepGlide(bubble.glide, bubble.glideTarget, frameTime,
                    JellyLogic.motionStyle(Theme.tokens.motionStyle));
                bubble.glide = next;
                if (next.done) bubble.gliding = false;
            }
        }
        anchor.rect.y: root.bar ? (root.capsuleMode ? 0 : root.bar.height)
            : sideways ? (root.anchorItem ? (root.anchorItem.height - targetHeight) / 2 : 0)
            : root.plainAbove ? -(root.besideBar ? sideGap : root.plainGap) : root.anchorItem ? root.anchorItem.height + root.plainGap - 1 : 0
        anchor.rect.width: 1
        anchor.rect.height: 1
        anchor.edges: Edges.Top | Edges.Left
        anchor.gravity: sideways && BarPlace.edge === "right" ? Edges.Bottom | Edges.Left
            : !sideways && !root.bar && root.plainAbove ? Edges.Top | Edges.Right : Edges.Bottom | Edges.Right
        anchor.adjustment: sideways ? PopupAdjustment.SlideY : PopupAdjustment.SlideX

        TextMetrics { id: requestedTextMetrics; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; font.weight: Font.Medium; text: root.text }
        TextMetrics { id: currentTextMetrics; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; font.weight: Font.Medium; text: root.currentText }
        TextMetrics { id: currentDetailMetrics; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; text: root.currentDetail }
        TextMetrics { id: previousTextMetrics; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; font.weight: Font.Medium; text: root.previousText }
        TextMetrics { id: previousDetailMetrics; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; text: root.previousDetail }
        PentadText {
            id: currentTextMeasure
            solid: true
            visible: false
            width: bubble.labelWidth
            text: root.currentText
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textCaption
            font.weight: Font.Medium
            wrapMode: Text.WordWrap
            maximumLineCount: 2
        }
        PentadText {
            id: currentDetailMeasure
            solid: true
            visible: false
            width: bubble.labelWidth
            text: root.currentDetail
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textCaption
            wrapMode: Text.WordWrap
            maximumLineCount: 2
        }
        PentadText {
            id: previousTextMeasure
            solid: true
            visible: false
            width: bubble.labelWidth
            text: root.previousText
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textCaption
            font.weight: Font.Medium
            wrapMode: Text.WordWrap
            maximumLineCount: 2
        }
        PentadText {
            id: previousDetailMeasure
            solid: true
            visible: false
            width: bubble.labelWidth
            text: root.previousDetail
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textCaption
            wrapMode: Text.WordWrap
            maximumLineCount: 2
        }

        Item {
            id: bubbleContent
            objectName: "pentad-tooltip-content"
            x: root.bar ? bubble.glide.left : 0
            width: root.bar ? Math.max(0, bubble.glide.right - bubble.glide.left) : parent.width
            y: !root.capsuleMode ? 0 : root.capsuleAttachment
                ? root.capsuleAttachment.seamY : root.bar.height
            height: root.bar ? bubble.glide.height + bubble.neckInset : parent.height
            // A translucent hover hint fades in place so its body never crosses another
            // capsule or paints above its owning seam during reveal/dismissal.
            opacity: root.capsuleMode ? root.exposure : 1
            transform: Translate {
                y: root.bar && !root.capsuleMode ? -bubbleContent.height * (1 - root.exposure) : 0
            }
            Rectangle {
                objectName: "pentad-tooltip-plate"
                visible: !root.bar
                anchors.fill: parent
                radius: Math.min(Metrics.radiusSmall, height / 2)
                color: Theme.tokens.surface
                border.width: 1
                border.color: Theme.tokens.layerTrack
                opacity: root.exposure
            }
            Shape {
                id: tooltipShape
                visible: root.bar
                anchors.fill: parent
                transform: Translate { y: !bubble.capsuleNeck ? bubble.neckInset : 0 }
                containsMode: Shape.FillContains
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.tokens.surface
                    strokeColor: "transparent"
                    PathSvg { path: bubble.geometry.path || "M 0 0" }
                }
            }
            Item {
                x: root.bar ? bubble.geometry.contentLeft + bubble.barTextPadding : 12
                y: root.bar ? bubble.barVerticalPadding + bubble.neckInset : 6 + (root.above ? 2 : -2) * (1 - root.exposure)
                width: parent ? (root.bar
                    ? Math.max(0, bubble.geometry.contentRight - bubble.geometry.contentLeft - 2 * bubble.barTextPadding)
                    : Math.max(0, parent.width - 24)) : 0
                height: parent ? (root.bar ? Math.max(0, parent.height - bubble.neckInset - 2 * bubble.barVerticalPadding)
                    : parent.height - 12) : 0
                clip: true
                Item {
                    id: textStack
                    width: parent ? Math.max(0, parent.width) : 0
                    height: Math.max(
                        stackRepeater.itemAt(0) ? stackRepeater.itemAt(0).implicitHeight : 0,
                        stackRepeater.itemAt(1) ? stackRepeater.itemAt(1).implicitHeight : 0)
                    y: parent ? (parent.height - height) / 2 : 0
                    Repeater {
                        id: stackRepeater
                        model: 2
                        delegate: Column {
                            required property int index
                            readonly property bool outgoing: index === 0
                            readonly property real slideProgress: root ? root.progress : 1
                            readonly property real slideDirection: root ? root.transitionDirection : 1
                            readonly property string displayText: root
                                ? (outgoing ? root.previousText : root.currentText) : ""
                            readonly property string displayDetail: root
                                ? (outgoing ? root.previousDetail : root.currentDetail) : ""
                            width: parent ? Math.max(0, parent.width) : 0
                            spacing: 0
                            y: (parent ? (parent.height - height) / 2 : 0)
                                + (outgoing ? -slideProgress : 1 - slideProgress) * slideDirection * 12
                            opacity: outgoing ? 1 - slideProgress : slideProgress
                            visible: !outgoing || slideProgress < 1
                            PentadText {
                                objectName: root && root.bar ? (outgoing ? "tooltip-previous-title" : "tooltip-title") : ""
                                width: parent ? Math.max(0, parent.width) : 0
                                text: parent ? parent.displayText : ""
                                textFormat: Text.PlainText
                                solid: true
                                font.pixelSize: Metrics.textCaption
                                font.weight: Font.Medium
                                verticalAlignment: root && root.bar ? Text.AlignVCenter : Text.AlignTop
                                wrapMode: root && root.bar ? Text.NoWrap : Text.WordWrap
                                maximumLineCount: root && root.bar ? 1 : 2
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }
                            PentadText {
                                objectName: root && root.bar ? (outgoing ? "tooltip-previous-detail" : "tooltip-detail") : ""
                                width: parent ? Math.max(0, parent.width) : 0
                                text: parent ? parent.displayDetail : ""
                                visible: root && root.bar
                                    ? root.activeBarSizeMode === "status" && text.length > 0 : text.length > 0
                                textFormat: Text.PlainText
                                solid: true
                                font.pixelSize: Metrics.textCaption
                                color: Theme.tokens.textMuted
                                verticalAlignment: root && root.bar ? Text.AlignVCenter : Text.AlignTop
                                wrapMode: root && root.bar ? Text.NoWrap : Text.WordWrap
                                maximumLineCount: root && root.bar ? 1 : 2
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }
                }
            }
        }
    }
}
