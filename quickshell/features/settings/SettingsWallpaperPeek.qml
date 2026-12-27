pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import qs.components
import qs.theme

// Only direct input holds the preview open. Opacity changes in Settings never destroy the
// button (so Qt can deliver release); cancellation also handles loss of its window or key focus.
PentadButton {
    id: eye
    required property var controller
    objectName: "settings-page-peek"
    variant: "quiet"
    width: Metrics.controlSmall
    controlHeight: Metrics.controlSmall
    iconSource: Qt.resolvedUrl("../../assets/icons/material/window/visibility-symbolic.svg")
    iconSize: Metrics.panelIcon
    onPressedChanged: if (controller) controller.peeking = pressed && visible && enabled
    onVisibleChanged: if (!visible) cancelPreview()
    onEnabledChanged: if (!enabled) cancelPreview()
    onActiveFocusChanged: if (!activeFocus) cancelPreview()
    onCanceled: cancelPreview()
    Component.onDestruction: cancelPreview()
    function cancelPreview() {
        if (controller && controller.peeking) controller.peeking = false;
    }
    Keys.onEscapePressed: event => {
        if (controller && controller.peeking) {
            cancelPreview();
            event.accepted = true;
        } else event.accepted = false;
    }
    readonly property var hostWindow: Window.window
    Connections {
        target: eye.hostWindow
        function onActiveChanged() { if (!eye.hostWindow.active) eye.cancelPreview(); }
        function onVisibleChanged() { if (!eye.hostWindow.visible) eye.cancelPreview(); }
    }
    PentadHint { shown: (eye.hovered || eye.visualFocus) && !eye.pressed; text: eye.accessibleName }
}
