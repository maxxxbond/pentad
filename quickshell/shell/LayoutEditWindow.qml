import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.features.layout
import "../logic/workspaces.mjs" as Workspaces

// Edit layout, over the focused screen. The window covers the whole screen but leaves the bar's
// strip clear, so the bar under it shows every change as it is saved. Opened from Settings →
// Widgets; Done or Escape closes it.
PanelWindow {
    id: window
    required property var services
    screen: {
        const focused = Workspaces.focusedOutput(services.hyprland.state);
        return Quickshell.screens.find(output => focused && output.name === focused.name) || Quickshell.screens[0] || null;
    }
    visible: services.settings.layoutEditOpen
    onVisibleChanged: {
        services.popups.hostVisibility('layout-edit', visible);
        if (visible)
            editor.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility('layout-edit', false)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: 'transparent'
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-layout-edit'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    LayoutEditView {
        id: editor
        anchors.fill: parent
        services: window.services
        focus: true
        onDone: window.services.settings.closeLayoutEdit()
    }
}
