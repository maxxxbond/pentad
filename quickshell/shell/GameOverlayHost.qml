pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.gamecapture
import "../logic/workspaces.mjs" as Workspaces

// The game hub (Alt+Z or the gamepad's guide button, features/gamecapture/GameHubView.qml) over the
// whole focused output while services.instantReplay.overlayOpen; closed, it has no window. It takes
// the keyboard, and closes on Esc or B, on a click on another output and before a screenshot.
Loader {
    id: host
    required property var services
    readonly property var capture: services.instantReplay || null

    active: !!capture && capture.overlayOpen
    sourceComponent: Component {
        PanelWindow {
            id: window
            readonly property var services: host.services
            readonly property alias frame: view
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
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
                window.screen = Workspaces.focusedScreen(window.services.hyprland?.state, Quickshell.screens);
            }

            // The game shows through faintly, so the hub reads as a layer over it; on Now, over the game that
            // runs, the sheet goes and the view shades only what it stands on. The surface color is
            // made solid first: a translucent theme surface would let the windows behind read through.
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Theme.tokens.surface, 1)
                opacity: 0.97 * reveal.value * sheet
                property real sheet: view.overGame ? 0 : 1
                Behavior on sheet {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                        easing.type: Motion.easeStandard
                    }
                }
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
            GameHubView {
                id: view
                objectName: 'game-overlay-frame'
                width: parent.width
                height: parent.height
                y: Math.round((1 - reveal.value) * Metrics.space3)
                opacity: reveal.value
                services: window.services
                presented: window.visible
                focus: true
                onCloseRequested: host.capture.closeOverlay()
            }
            OutsideGrab {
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
