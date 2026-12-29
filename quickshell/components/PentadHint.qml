pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import QtQuick.Window
import qs.theme
import "../logic/help-bubble.mjs" as HelpBubble

// A text-only hint is paint, not a Popup. Its visual item lives above the window's
// contents, but has no pointer handler, focus, grab, or modal overlay to intercept input.
// Interactive explanations remain PentadBubble/PentadInfoButton.
Item {
    id: hint
    property string text: ""
    property bool shown: false
    property int delay: Metrics.tooltipDelay
    property string axis: "vertical"
    property real gap: Metrics.space1
    property bool dismissed: false
    property bool ready: false
    readonly property alias delayTimer: wait
    width: 0
    height: 0
    visible: shown && ready && !dismissed && text !== "" && !!visualHost
    Accessible.ignored: true
    readonly property Item visualHost: parent && parent.Window.window ? parent.Window.window.contentItem : null

    function restart() {
        wait.stop();
        ready = false;
        if (shown && !dismissed && text !== "" && visualHost) {
            if (delay <= 0) ready = true;
            else wait.restart();
        }
    }
    function dismiss() {
        dismissed = true;
        wait.stop();
        ready = false;
    }
    onShownChanged: { dismissed = false; restart(); }
    onParentChanged: { dismissed = false; restart(); }
    onVisualHostChanged: { syncPaint(); restart(); }
    onVisibleChanged: syncPaint()
    onDelayChanged: if (shown) restart()
    onTextChanged: if (text === "" || !ready && !wait.running) restart()
    Component.onCompleted: restart()
    Component.onDestruction: dropPaint()

    // The paint is made inside the window that shows it and never moved to another one. Moving it
    // (when the anchor reached another window, such as a popover's) left its shadow layer tied to
    // the first window: Qt warned "Cannot use same item on different windows" and then crashed in
    // the render thread or when an item was disabled. A new window gets a new paint instead, and a
    // hint that never shows makes none.
    property Item paintItem: null
    property Item paintHost: null
    function dropPaint() {
        if (paintItem) {
            paintItem.visible = false;
            paintItem.destroy();
        }
        paintItem = null;
        paintHost = null;
    }
    function syncPaint() {
        if (paintItem && paintHost !== visualHost)
            dropPaint();
        if (!paintItem && visible && visualHost) {
            paintHost = visualHost;
            paintItem = paintComponent.createObject(visualHost);
        }
    }
    Timer {
        id: wait
        interval: hint.delay
        onTriggered: if (hint.shown && !hint.dismissed && hint.text !== "" && hint.visualHost) hint.ready = true
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: hint.visible
        onActivated: hint.dismiss()
        onActivatedAmbiguously: hint.dismiss()
    }
    Component {
        id: paintComponent
        Item {
            id: paint
            // The application window's popup overlay uses a high z; a passive item above it
            // still allows hits to the underlying controls, even inside another popup.
            z: 1000001
            visible: hint.visible && hint.paintHost === parent
            Accessible.ignored: true
            objectName: "passive-hint-paint"
            readonly property real inset: Metrics.space2
            readonly property real tailHeight: Metrics.space2
            readonly property bool horizontal: hint.axis === "horizontal"
            readonly property real maxWidth: Math.max(1, Math.min(264, (parent ? parent.width : 0) - 2 * inset))
            readonly property real textLimit: Math.max(1, maxWidth - 4 * inset)
            readonly property int textLines: Math.max(1, Math.ceil(measure.advanceWidth / textLimit))
            readonly property real balancedWidth: Math.min(textLimit,
                Math.ceil(measure.advanceWidth / textLines) + (textLines > 1 ? 2 * inset : Metrics.space1))
            readonly property real textWidth: textLines > 1 && balanceProbe.lineCount > textLines ? textLimit : balancedWidth
            readonly property real bodyWidth: Math.min(maxWidth, textWidth + 4 * inset)
            width: bodyWidth + (horizontal ? tailHeight : 0)
            height: label.implicitHeight + 2 * inset + (horizontal ? 0 : tailHeight)
            readonly property var placement: {
                const host = paint.parent;
                if (!hint.parent || !host || hint.visualHost !== host) return { x: 0, y: 0, side: 'below', tail: 0 };
                for (let item = hint.parent; item && item !== host; item = item.parent) {
                    item.x; item.y; item.width; item.height;
                }
                const anchor = hint.parent;
                const origin = anchor.mapToItem(host, 0, 0);
                return HelpBubble.helpBubblePlacement({ x: origin.x, y: origin.y, width: anchor.width, height: anchor.height },
                    { width: host.width, height: host.height }, width, height, hint.gap, inset, hint.axis);
            }
            x: placement.x
            y: placement.y
            TextMetrics { id: measure; font: label.font; text: hint.text }
            PentadText {
                id: balanceProbe
                opacity: 0
                Accessible.ignored: true
                width: paint.balancedWidth
                font: label.font
                text: hint.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            Shape {
                id: silhouette
                anchors.centerIn: parent
                width: paint.horizontal ? paint.height : paint.width
                height: paint.horizontal ? paint.width : paint.height
                rotation: paint.placement.side === "left" ? 90 : paint.placement.side === "right" ? -90 : 0
                preferredRendererType: Shape.CurveRenderer
                layer.enabled: GraphicsInfo.api !== GraphicsInfo.Unknown && GraphicsInfo.api !== GraphicsInfo.Null
                    && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.OpenVG
                layer.effect: OverlayShadowEffect {}
                transform: Scale { origin.y: silhouette.height / 2; yScale: paint.placement.side === "above" ? -1 : 1 }
                ShapePath {
                    fillColor: Theme.tokens.bubble
                    strokeColor: "transparent"
                    PathSvg {
                        path: HelpBubble.helpBubbleGeometry(silhouette.width, silhouette.height,
                            Math.max(0, paint.placement.side === "right" ? paint.height - paint.placement.tail : paint.placement.tail),
                            Metrics.space4 + Metrics.space1, paint.tailHeight, Metrics.radiusPopover).path || "M 0 0"
                    }
                }
            }
            PentadText {
                id: label
                objectName: "passive-hint-label"
                x: paint.inset + (paint.placement.side === "right" ? paint.tailHeight : 0)
                y: paint.inset + (paint.placement.side === "below" ? paint.tailHeight : 0)
                width: Math.max(1, paint.bodyWidth - 2 * paint.inset)
                leftPadding: paint.inset
                rightPadding: paint.inset
                topPadding: Metrics.space1
                bottomPadding: Metrics.space1
                text: hint.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                color: Theme.tokens.onBubble
                Accessible.ignored: true
            }
        }
    }
}
