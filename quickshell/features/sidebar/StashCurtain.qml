pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.features.shelf
import qs.theme

// A shade within the left panel, not another window. Only implicitHeight is reserved
// by the panel's layout; the lower edge paints and takes input above the chat.
FocusScope {
    id: root
    required property var services
    required property string outputId
    required property bool available
    required property real radius
    readonly property alias dragHovered: quick.dragHovered
    readonly property bool engaged: visible && (level > 0 || grip.dragged)
    property int level: 0 // 0: strip; 1: halfway; 2: full panel.
    property real reveal: 0
    // The grip's hit area can reach into the gap below the card; only its mark
    // needs vertical space in the card itself.
    readonly property int gripReserve: Metrics.space1
    readonly property real travel: Math.max(0, height - quick.implicitHeight - gripReserve)
    readonly property real extent: Math.round(travel * reveal)
    property Item restoreItem: null
    property bool focusListWhenRevealed: false
    signal opening()
    signal closed()

    visible: available
    implicitHeight: quick.implicitHeight + gripReserve

    function rememberFocus() {
        if (restoreItem || engaged) return;
        restoreItem = root.Window.window ? root.Window.window.activeFocusItem : null;
        opening();
    }
    function settle(next, reason, focusList) {
        next = Math.max(0, Math.min(2, next));
        if (next && visible) rememberFocus();
        slide.stop();
        level = next;
        const target = level / 2;
        if (!visible || Theme.tokens.reducedMotion || reveal === target) reveal = target;
        else {
            slide.to = target;
            slide.start();
        }
        if (level && visible) {
            handle.forceActiveFocus(reason);
            focusListWhenRevealed = !!focusList;
            focusRevealedList();
        } else {
            // enabled follows engaged; all bindings must have settled before focus is
            // restored. A destroyed field (e.g. a thread deleted meanwhile) is null.
            focusListWhenRevealed = false;
            Qt.callLater(restoreFocus);
        }
    }
    function focusRevealedList() {
        const list = view.item as StashView;
        if (focusListWhenRevealed && list && list.visible) {
            focusListWhenRevealed = false;
            list.focusList();
        }
    }
    function restoreFocus() {
        if (level || grip.dragged) return;
        const old = restoreItem;
        restoreItem = null;
        if (visible) {
            if (old && old.visible && old.enabled) old.forceActiveFocus(Qt.OtherFocusReason);
            else handle.forceActiveFocus(Qt.OtherFocusReason);
        }
        closed();
    }
    onVisibleChanged: {
        if (visible) {
            if (level) Qt.callLater(function() {
                if (root.visible && root.level) handle.forceActiveFocus(Qt.OtherFocusReason);
            });
            return;
        }
        if (level === 0 && !grip?.dragged) return;
        // The native chooser temporarily parks THIS sidebar, and FilePicker brings
        // it back. Remember its snap without opening the standalone Stash.
        const request = services?.filePicker?.request;
        if (services?.filePicker?.busy && request && request.outputId === outputId) return;
        slide.stop();
        level = 0;
        reveal = 0;
        restoreItem = null;
        focusListWhenRevealed = false;
        closed();
    }
    Keys.onEscapePressed: event => {
        if (level) settle(0, Qt.ShortcutFocusReason, false);
        else event.accepted = false;
    }
    NumberAnimation {
        id: slide
        target: root
        property: 'reveal'
        duration: Motion.defaultEffects
        easing.type: Motion.easeStandard
    }

    // Only the visible sheet blocks input. Press the exposed chat to fold it back
    // without accidentally activating a chat action through the shade.
    MouseArea {
        anchors.fill: parent
        visible: root.engaged
        onClicked: root.settle(0, Qt.MouseFocusReason, false)
        onWheel: wheel => wheel.accepted = true
    }
    Item {
        id: panel
        width: root.width
        height: root.implicitHeight + root.extent
        ContinuousSurface {
            objectName: 'sidebar-stash-card'
            anchors { fill: parent; margins: -Metrics.space2 }
            fill: root.extent === 0 && quick.stripDropActive ? quick.stripDropStyle.fill : Theme.tokens.surfaceRaised
            Behavior on fill {
                enabled: !Theme.tokens.reducedMotion
                ColorAnimation { duration: Motion.state; easing.type: Motion.easeStandard }
            }
            extent: root.radius
            castsShadow: root.extent > 0
        }
        // When the curtain is expanded, only the quick strip takes the drop, not the whole
        // sheet. Keep the list's existing surface and tint the strip behind its own cue.
        ContinuousSurface {
            objectName: 'sidebar-stash-expanded-drop-fill'
            x: -Metrics.space2
            y: -Metrics.space2
            width: parent.width + 2 * Metrics.space2
            height: quick.height + Metrics.space2
            extent: root.radius
            visible: root.extent > 0 && quick.stripDropActive
            fill: quick.stripDropStyle.fill
        }
        // Blank space within the surface must not trigger the outside-press handler.
        MouseArea {
            anchors.fill: parent
            visible: root.engaged
            onWheel: wheel => wheel.accepted = true
        }
        StashQuick {
            id: quick
            objectName: 'sidebar-stash-quick'
            width: parent.width
            height: implicitHeight
            strip: true
            openInline: true
            services: root.services
            previewArea: root
            readOnly: root.services.preview === true || root.services.safeMode === true
            onExpandRequested: root.settle(2, Qt.OtherFocusReason, true)
        }

        // Tab reaches the grip before the list. Only the handle starts a resize:
        // scrolling a row, selecting text and dragging a file keep their own gestures.
        Control {
            id: handle
            objectName: 'sidebar-stash-grip'
            anchors.horizontalCenter: parent.horizontalCenter
            y: quick.height + root.extent
            width: Metrics.controlLarge * 2
            height: Metrics.controlSmall
            focusPolicy: Qt.TabFocus
            background: Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Metrics.controlLarge
                height: root.gripReserve
                radius: height / 2
                color: "transparent"
                border.width: Metrics.focusRing
                border.color: Theme.tokens.accent
                visible: handle.visualFocus
            }
            Accessible.role: Accessible.Button
            Accessible.name: root.services.text('Resize Stash')
            Accessible.description: root.services.text('Drag or use the up and down arrows. Escape closes Stash.')
            Accessible.expandable: true
            Accessible.expanded: root.level > 0
            Accessible.onPressAction: root.settle(root.level ? 0 : 1, Qt.ShortcutFocusReason, false)
            Keys.onPressed: event => {
                let next;
                switch (event.key) {
                case Qt.Key_Down: next = root.level + 1; break;
                case Qt.Key_Up: next = root.level - 1; break;
                case Qt.Key_Home: next = 0; break;
                case Qt.Key_End: next = 2; break;
                case Qt.Key_Space:
                case Qt.Key_Return:
                case Qt.Key_Enter:
                    if (event.isAutoRepeat) { event.accepted = true; return; }
                    next = root.level ? 0 : 1;
                    break;
                default: return;
                }
                root.settle(next, Qt.ShortcutFocusReason, false);
                event.accepted = true;
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round((root.gripReserve - height) / 2)
                width: Metrics.controlSmall
                height: 3
                radius: height / 2
                color: handle.visualFocus || grip.containsMouse || grip.pressed ? Theme.tokens.accent : Theme.tokens.textMuted
            }
            MouseArea {
                id: grip
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SizeVerCursor
                property real pressY: 0
                property real startReveal: 0
                property bool dragged: false
                onPressed: mouse => {
                    root.rememberFocus();
                    handle.forceActiveFocus(Qt.MouseFocusReason);
                    slide.stop();
                    startReveal = root.reveal;
                    pressY = mapToItem(root, mouse.x, mouse.y).y;
                    dragged = false;
                }
                onPositionChanged: mouse => {
                    if (!pressed || !root.travel) return;
                    const dy = mapToItem(root, mouse.x, mouse.y).y - pressY;
                    if (!dragged && Math.abs(dy) < drag.threshold) return;
                    dragged = true;
                    root.reveal = Math.max(0, Math.min(1, startReveal + dy / root.travel));
                }
                onReleased: mouse => {
                    const next = dragged ? Math.round(root.reveal * 2) : (root.level ? 0 : 1);
                    dragged = false;
                    root.settle(next, Qt.MouseFocusReason, false);
                }
                onCanceled: {
                    dragged = false;
                    root.settle(root.level, Qt.OtherFocusReason, false);
                }
            }
        }
        Item {
            y: quick.height
            width: panel.width
            height: root.extent
            clip: true
            visible: height > 0
            onVisibleChanged: if (visible) root.focusRevealedList()
            Loader {
                id: view
                objectName: 'sidebar-stash-body'
                width: parent.width
                // Reveal a clipped view, rather than crushing the form on each drag frame.
                height: Math.max(Math.min(root.travel, Metrics.controlLarge * 5), parent.height)
                active: root.visible && (root.level > 0 || root.extent > 0)
                onLoaded: root.focusRevealedList()
                sourceComponent: StashView {
                    services: root.services
                    sidebarOutput: root.outputId
                    previewArea: root
                    onCloseRequested: root.settle(0, Qt.ShortcutFocusReason, false)
                }
            }
        }
    }
}
