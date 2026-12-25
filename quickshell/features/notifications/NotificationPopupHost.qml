pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell
import qs.components
import qs.theme
import "../../logic/bar-edge.mjs" as BarEdge
import "../../logic/notifications.mjs" as Policy
import "../../logic/workspaces.mjs" as Workspaces

Item {
    id: root
    required property var services
    required property var barWindow
    required property string outputId
    property var routes: ({})
    property alias popupWindow: popup
    property alias cardColumn: popupColumn
    readonly property var outputs: services.hyprland.state.kind === "ready" ? services.hyprland.state.value.outputs.map(function (output) {
        return {
            id: output.name,
            name: output.name
        };
    }) : []
    // Cards start under the bar, or at the top edge while game mode hides the bar (BarWindow.belowBar).
    readonly property real belowBar: barWindow.belowBar !== undefined ? barWindow.belowBar : services.config.documents.layout.barHeight
    readonly property string focusedOutputId: {
        const focused = Workspaces.focusedOutput(services.hyprland.state);
        return focused ? focused.name : "";
    }
    function refreshRoutes() {
        if (!services || !services.notifications) return;
        const records = services.notifications.state.popups || [];
        const previous = new Map(Object.keys(routes).map(function (key) {
            return [key, routes[key]];
        }));
        const mapped = Policy.routeNotifications(records, outputs, focusedOutputId, previous);
        const next = {};
        mapped.forEach(function (output, key) {
            next[key] = output;
        });
        routes = next;
    }
    readonly property var localRecords: (services.notifications.state.popups || []).filter(function (record) {
        return routes[record.key] === outputId;
    }).slice(0, 3)
    property Connections notificationChanges: Connections {
        target: root.services.notifications
        function onStateChanged() {
            root.refreshRoutes();
        }
    }
    property Connections outputChanges: Connections {
        target: root.services.hyprland
        function onStateChanged() {
            root.refreshRoutes();
        }
    }
    onOutputIdChanged: refreshRoutes()
    Component.onCompleted: refreshRoutes()
    // Where the cards are, in the output's physical pixels, so a clip saved while they showed can be
    // blurred there (services/GameHub.qml, "Blur notifications in clips"). Generous on purpose: the
    // whole corner from the top edge down to the last card.
    // Off the top edge the cards keep the same corner, clear of a bar on the right or at the bottom.
    readonly property real outputWidth: !BarPlace.top && barWindow.screen ? barWindow.screen.width - BarPlace.insets.right
        : barWindow.screen ? Math.min(barWindow.width, barWindow.screen.width) : barWindow.width
    readonly property var barOrigin: BarPlace.top || !barWindow.screen ? ({ x: 0, y: 0 })
        : BarEdge.barOrigin(BarPlace.edge, BarPlace.size, barWindow.screen)
    readonly property var frame: Policy.notificationPopupFrame(outputWidth,
        (barWindow.screen ? barWindow.screen.height : 800) - BarPlace.insets.bottom, belowBar, expandedHeight,
        Metrics.overlayShadowRoom, barWindow.screen ? barWindow.screen.devicePixelRatio : 1)
    readonly property var privacyBox: count && barWindow.screen
        ? Object.assign({ output: outputId }, frame.privacy) : null
    onPrivacyBoxChanged: if (services.gameHub && typeof services.gameHub.report === "function")
        services.gameHub.report("popups:" + outputId, privacyBox)
    Component.onDestruction: if (services.gameHub && typeof services.gameHub.report === "function")
        services.gameHub.report("popups:" + outputId, null)
    objectName: "notification-popup-host"
    // Notification stack: with several toasts the front card sits at full size and two edges peek out
    // behind it (scale -5% per level); hovering the pile fans it out. Timing follows Kokonut UI's
    // Notification stack (MIT): 300 ms, cubic-bezier(0.23, 1, 0.32, 1), 10 px peek, 8 px gap.
    readonly property int peek: 10
    readonly property int gap: 8
    readonly property int stackDuration: Motion.reducedMotion ? 0 : 300
    readonly property var stackCurve: [0.23, 1, 0.32, 1, 1, 1]
    property int layoutRev: 0
    readonly property int count: localRecords.length
    readonly property bool stacked: count > 1 && !stackHover.hovered && !stackBox.activeFocus
    function slotHeight(index) {
        const slot = stackRepeater.itemAt(index);
        return slot ? slot.height : 0;
    }
    function offsetOf(index) {
        layoutRev;
        let y = 0;
        for (let i = 0; i < index; i++)
            y += slotHeight(i) + gap;
        return y;
    }
    readonly property real frontHeight: {
        layoutRev;
        return slotHeight(0);
    }
    readonly property real expandedHeight: {
        layoutRev;
        return count > 0 ? offsetOf(count - 1) + slotHeight(count - 1) : 0;
    }
    readonly property real stackedHeight: frontHeight + Math.max(0, Math.min(count, 3) - 1) * peek
    property real now: Date.now()
    Timer {
        interval: 30000
        repeat: true
        triggeredOnStart: true
        running: popup.visible
        onTriggered: root.now = Date.now()
    }
    PopupWindow {
        id: popup
        objectName: "notification-popup-window"
        visible: root.localRecords.length > 0
        grabFocus: false
        color: "transparent"
        implicitWidth: root.frame.width
        implicitHeight: root.frame.height
        anchor.window: root.barWindow
        anchor.rect.x: root.frame.x - root.barOrigin.x
        anchor.rect.y: root.frame.y - root.barOrigin.y
        anchor.rect.width: 1
        anchor.rect.height: 1
        anchor.edges: Edges.Top | Edges.Right
        anchor.gravity: Edges.Bottom | Edges.Right
        anchor.adjustment: PopupAdjustment.SlideX | PopupAdjustment.ResizeY
        mask: Region {
            item: stackBox
        }
        // The window always has room for the expanded list, so the stack grows and shrinks without
        // resizing a surface every frame; only the masked box follows the animation.
        Item {
            id: popupColumn
            objectName: "notification-popup-cards"
            anchors.fill: parent
            anchors.leftMargin: root.frame.side
            anchors.rightMargin: root.frame.side
            anchors.topMargin: root.frame.top
            anchors.bottomMargin: root.frame.bottom
            implicitHeight: root.expandedHeight
            FocusScope {
                id: stackBox
                width: parent.width
                height: Math.min(Math.max(0, popupColumn.height), root.stacked ? root.stackedHeight : root.expandedHeight)
                Behavior on height {
                    enabled: root.stackDuration > 0
                    NumberAnimation {
                        duration: root.stackDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.stackCurve
                    }
                }
                HoverHandler {
                    id: stackHover
                }
                Flickable {
                    id: viewport
                    objectName: "notification-popup-viewport"
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: root.stacked ? height : root.expandedHeight
                    readonly property real limit: Math.max(0, contentHeight - height)
                    interactive: !root.stacked && limit > 0
                    clip: interactive || (root.stacked && root.stackedHeight > height)
                    flickableDirection: Flickable.VerticalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    function move(to) {
                        cancelFlick();
                        contentY = Math.max(0, Math.min(to, limit));
                    }
                    function reveal(row) {
                        if (row.y < contentY) move(row.y);
                        else if (row.y + row.height > contentY + height)
                            move(row.height > height ? row.y : row.y + row.height - height);
                    }
                    onLimitChanged: if (contentY > limit) move(limit)
                    Keys.onPressed: function(event) {
                        if (!interactive) return;
                        switch (event.key) {
                        case Qt.Key_PageUp: move(contentY - height); break;
                        case Qt.Key_PageDown: move(contentY + height); break;
                        case Qt.Key_Home: move(0); break;
                        case Qt.Key_End: move(limit); break;
                        default: return;
                        }
                        event.accepted = true;
                    }
                    Controls.ScrollBar.vertical: Controls.ScrollBar {
                        width: Metrics.space1
                        padding: 0
                        visible: viewport.interactive
                        policy: Controls.ScrollBar.AsNeeded
                        focusPolicy: Qt.NoFocus
                        background: null
                        contentItem: Rectangle {
                            implicitWidth: Metrics.space1
                            radius: width / 2
                            color: Theme.tokens.textMuted
                            opacity: 0.65
                        }
                    }
                    // Cards are kept by notification: a new one arriving does not rebuild (and re-reveal)
                    // the cards already shown or the one under the pointer (components/KeyedRows.qml).
                    KeyedRows { id: popupRows; items: root.localRecords; keyField: "key" }
                    Repeater {
                        id: stackRepeater
                        model: popupRows.model
                        onItemAdded: root.layoutRev++
                        onItemRemoved: root.layoutRev++
                        delegate: Item {
                            id: slot
                            required property string key
                            required property int index
                            readonly property var modelData: popupRows.item(key) || ({ key: key })
                            property real reveal: 0
                            // Cards behind the front one show only their edge.
                            readonly property bool muted: root.stacked && index > 0
                            readonly property real depthScale: root.stacked ? 1 - index * 0.05 : 1
                            width: stackBox.width
                            height: card.implicitHeight
                            z: root.count - index
                            transformOrigin: Item.Top
                            scale: depthScale
                            y: root.stacked ? root.frontHeight + index * root.peek - height * depthScale : root.offsetOf(index)
                            Behavior on scale {
                                enabled: root.stackDuration > 0
                                NumberAnimation {
                                    duration: root.stackDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: root.stackCurve
                                }
                            }
                            Behavior on y {
                                enabled: root.stackDuration > 0
                                NumberAnimation {
                                    duration: root.stackDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: root.stackCurve
                                }
                            }
                            onHeightChanged: root.layoutRev++
                            NotificationCard {
                                id: card
                                width: parent.width
                                enabled: !slot.muted
                                services: root.services
                                record: slot.modelData
                                outputId: root.outputId
                                now: root.now
                                popup: true
                                onActiveFocusChanged: if (activeFocus) Qt.callLater(function() {
                                    if (card.activeFocus) viewport.reveal(slot);
                                })
                                // Slides in from the screen edge; the slot keeps its height so the stack never jumps.
                                opacity: slot.reveal
                                transform: Translate {
                                    x: (1 - slot.reveal) * 32
                                }
                            }
                            Rectangle {
                                objectName: "notification-stack-veil"
                                anchors.fill: parent
                                radius: Metrics.radiusCard
                                color: Theme.tokens.surfaceRaised
                                opacity: slot.muted ? 1 : 0
                                visible: opacity > 0
                                Behavior on opacity {
                                    enabled: root.stackDuration > 0
                                    NumberAnimation {
                                        duration: root.stackDuration
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: root.stackCurve
                                    }
                                }
                            }
                            PentadSpatialAnimation on reveal {
                                from: 0
                                to: 1
                            }
                            HoverHandler {
                                enabled: !slot.muted
                                onHoveredChanged: root.services.notifications.setHovered(slot.modelData.key, hovered)
                            }
                            Component.onCompleted: Qt.callLater(function () {
                                root.services.notifications.setPresented(slot.modelData.key, true);
                            })
                        }
                    }
                }
            }
        }
    }
}
