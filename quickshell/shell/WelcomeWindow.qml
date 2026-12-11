import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.features.welcome
import "../logic/workspaces.mjs" as Workspaces

// The welcome tour over a scrim, on the focused screen. It opens by itself once, on a fresh start
// (Welcome.shouldWelcome), and again from Settings → About. Finishing or skipping writes
// interface.welcomed, so it does not come back.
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
    visible: services.settings.welcomeOpen
    onVisibleChanged: {
        heldScreen = visible ? screen : null;
        services.popups.hostVisibility('welcome', visible);
        if (visible)
            card.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility('welcome', false)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: 'transparent'
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-welcome'
    WlrLayershell.layer: WlrLayer.Overlay
    // OnDemand, not Exclusive: Exclusive kept every key even while the user clicked and worked in a
    // window on another output, and nothing there showed why typing went nowhere. OnDemand still
    // takes the keyboard when the window opens and on a click inside it, and gives it back to the
    // window the user clicks.
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Theme.tokens.scrim
        MouseArea {
            anchors.fill: parent
            onClicked: card.forceActiveFocus()
        }
    }
    WelcomeCard {
        id: card
        anchors.centerIn: parent
        width: Math.max(1, Math.min(implicitWidth, parent.width - 2 * Metrics.space6))
        height: Math.max(1, Math.min(implicitHeight, parent.height - 2 * Metrics.space6))
        services: window.services
        focus: true
        onFinished: openSettings => window.services.settings.finishWelcome(openSettings)
    }
}
