import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.features.welcome
import "../logic/welcome.mjs" as Welcome

// The welcome tour over a scrim, on the focused screen. It opens by itself once, on a fresh start
// (Welcome.shouldWelcome), and again from Settings → About. Finishing or skipping writes
// interface.welcomed, so it does not come back.
PanelWindow {
    id: window
    required property var services
    screen: {
        const state = services.hyprland.state;
        const outputs = state.kind === 'ready' ? state.value.outputs : [];
        const focused = outputs.find(output => state.kind === 'ready' && output.id === state.value.focusedOutputId);
        return Quickshell.screens.find(output => focused && output.name === focused.name) || Quickshell.screens[0] || null;
    }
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
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-welcome'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.5)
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
