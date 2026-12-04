pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.theme
import qs.components
import qs.features.gamecapture
import "../logic/workspaces.mjs" as Workspaces

// The game overlay (Alt+Z, features/gamecapture/GameOverlay.qml) as a card near the top of the
// focused output, over a dimmed game, while services.instantReplay.overlayOpen; closed, it has no
// window. It takes the keyboard, and closes on Esc, on a press beside the card, on a click on
// another output and before a screenshot, like the cheatsheet.
Loader {
    id: host
    required property var services
    readonly property var capture: services.instantReplay || null

    active: !!capture && capture.overlayOpen
    sourceComponent: Component {
        PanelWindow {
            id: window
            readonly property var services: host.services
            readonly property alias frame: card
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusiveZone: 0
            exclusionMode: ExclusionMode.Ignore
            color: 'transparent'
            WlrLayershell.namespace: 'pentad-game-overlay'
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            onClosed: host.capture.closeOverlay()
            Component.onCompleted: {
                const services = window.services;
                if (services.popups && typeof services.popups.close === 'function')
                    services.popups.close();
                if (services.navigation && services.navigation.active)
                    services.navigation.cancel();
                if (services.spotlight && services.spotlight.visible)
                    services.spotlight.close();
                window.screen = window.focusedScreen();
            }

            function focusedScreen() {
                const focused = Workspaces.focusedOutput(window.services.hyprland ? window.services.hyprland.state : null);
                return Quickshell.screens.find(screen => !!focused && screen.name === focused.name) || null;
            }

            // The game stays visible, a step darker.
            Rectangle {
                anchors.fill: parent
                color: Theme.tokens.scrim
                opacity: reveal.value
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: host.capture.closeOverlay()
            }
            QtObject {
                id: reveal
                property real value: 0
                Component.onCompleted: value = 1
                Behavior on value {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                        easing.type: Motion.easeEnter
                    }
                }
            }
            Item {
                id: card
                objectName: 'game-overlay-frame'
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(Math.max(Metrics.space6, window.height * 0.12) + (1 - reveal.value) * Metrics.space3)
                width: Math.min(720, window.width - 2 * Metrics.space4)
                height: Math.max(1, view.implicitHeight)
                opacity: reveal.value
                // Presses inside the card never reach the closing area behind it.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }
                ContinuousSurface {
                    anchors.fill: parent
                    fill: Theme.tokens.surface
                    extent: Metrics.radiusPopover
                    castsShadow: true
                    clipContent: false
                }
                GameOverlay {
                    id: view
                    anchors.fill: parent
                    services: window.services
                    focus: true
                    onCloseRequested: host.capture.closeOverlay()
                }
            }
            HyprlandFocusGrab {
                active: window.visible
                windows: [window]
                onCleared: if (window.visible)
                    host.capture.closeOverlay()
            }
            Connections {
                target: window.services.popups || null
                ignoreUnknownSignals: true
                function onCapturePreparing() {
                    host.capture.closeOverlay();
                }
            }
        }
    }
}
