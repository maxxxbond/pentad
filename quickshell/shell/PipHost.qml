pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../features/pip" as PictureInPicture

// One small layer window per picture in picture (services/PictureInPicture.qml), above application
// windows and below Pentad's own overlays. A fullscreen window covers the Top layer, so on its
// output the pictures move to the Overlay one. What it shows: features/pip/PipView.qml.
Variants {
    id: host
    required property var services
    readonly property var store: services.pip
    readonly property var fullscreenOutputs: services.hyprland && Array.isArray(services.hyprland.fullscreenOutputs) ? services.hyprland.fullscreenOutputs : []
    // Addresses only: a moved or resized picture keeps its window.
    model: store.pips.map(item => item.address)

    PanelWindow {
        id: window
        required property string modelData
        readonly property var pip: host.store.pips.find(item => item.address === modelData) || null
        readonly property var output: Quickshell.screens.find(item => pip && item.name === pip.output) || null
        screen: output
        visible: !!pip && !!output
        anchors {
            top: true
            left: true
        }
        margins {
            left: Math.round(view.placeX) - view.room
            top: Math.round(view.placeY) - view.room
        }
        implicitWidth: view.implicitWidth
        implicitHeight: view.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        color: 'transparent'
        WlrLayershell.namespace: 'pentad-pip'
        WlrLayershell.layer: pip && host.fullscreenOutputs.indexOf(pip.output) >= 0 ? WlrLayer.Overlay : WlrLayer.Top
        // A click goes to the real window and its keyboard; the picture takes keys only when asked.
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        mask: Region {
            item: view.frame
        }

        PictureInPicture.PipView {
            id: view
            anchors.fill: parent
            services: host.services
            store: host.store
            pip: window.pip
        }
    }
}
