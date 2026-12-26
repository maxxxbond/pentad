import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.features.welcome

// The welcome tour over a scrim, on the focused screen. It opens by itself once, on a fresh start
// (Welcome.shouldWelcome), and again from Settings → About. Finishing or skipping writes
// interface.welcomed, so it does not come back.
PanelWindow {
    id: window
    required property var services
    HeldScreen {
        id: screenHold
        outputs: Quickshell.screens.slice()
        hyprland: window.services.hyprland
        active: window.visible
    }
    screen: screenHold.target
    visible: services.settings.welcomeOpen
    onVisibleChanged: {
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
        onAppsRequested: window.services.settings.finishWelcomeAtApps()
        onFinished: openSettings => window.services.settings.finishWelcome(openSettings)
    }
}
