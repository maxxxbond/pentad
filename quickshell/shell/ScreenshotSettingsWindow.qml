import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../features/settings"
import "../logic/workspaces.mjs" as Workspaces

PanelWindow {
    id: window
    required property var services
    // Opens on the focused output and stays there while open, even when the pointer and the focus
    // move to another output.
    property var heldScreen: null
    screen: {
        if (heldScreen && Quickshell.screens.indexOf(heldScreen) >= 0)
            return heldScreen;
        const focused = Workspaces.focusedOutput(services.hyprland.state);
        return Quickshell.screens.find(output => focused && output.name === focused.name) || Quickshell.screens[0] || null;
    }
    visible: services.screenshot.settingsOpen
    onVisibleChanged: {
        heldScreen = visible ? screen : null;
        services.popups.hostVisibility('screenshot-settings', visible);
        if (visible) card.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility('screenshot-settings', false)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: 'transparent'
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-screenshot-settings'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible && !services.screenshot.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    Rectangle {
        anchors.fill: parent
        color: Theme.tokens.scrim
        MouseArea {
            anchors.fill: parent
            onClicked: card.forceActiveFocus()
        }
    }
    ContinuousSurface {
        id: card
        anchors.centerIn: parent
        width: Math.max(1, Math.min(640, parent.width - 32))
        height: Math.max(1, Math.min(720, parent.height - 32))
        fill: Theme.tokens.surface
        extent: Metrics.radiusPopover
        focus: true
        Keys.onEscapePressed: window.services.screenshot.closeSettings()
        ScreenshotSettings {
            anchors.fill: parent
            services: window.services
            ownerVisible: window.visible
            onCloseRequested: window.services.screenshot.closeSettings()
        }
    }
    Component.onCompleted: card.forceActiveFocus()
}
