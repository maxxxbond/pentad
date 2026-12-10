import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.features.layout
import "../logic/workspaces.mjs" as Workspaces

// Edit layout, over the focused screen. The window covers the whole screen, bar included, and
// draws its drop marks over the live bar under it, which shows every change as it is saved.
// Opened from Settings → Widgets; Done or Escape closes it.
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
    visible: services.settings.layoutEditOpen
    onVisibleChanged: {
        heldScreen = visible ? screen : null;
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
    // OnDemand, not Exclusive: Exclusive kept every key even while the user clicked and worked in a
    // window on another output, and nothing there showed why typing went nowhere. OnDemand still
    // takes the keyboard when the window opens and on a click inside it, and gives it back to the
    // window the user clicks.
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    LayoutEditView {
        id: editor
        anchors.fill: parent
        services: window.services
        active: window.visible
        focus: true
        // Both windows start at the screen's top left corner, so the bar's window coordinates are
        // this window's too.
        barProbe: function () {
            const bar = window.screen ? window.services.settings.layoutBars[window.screen.name] : null;
            return bar ? bar.layoutProbe() : null;
        }
        barGaps: function (slots) {
            window.services.settings.layoutGaps = slots && window.screen ? {
                output: window.screen.name,
                slots: slots
            } : null;
        }
        onDone: window.services.settings.closeLayoutEdit()
    }
}
