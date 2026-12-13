pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../features/screenshot" as Screenshot

// One small layer window per pinned capture (services/CapturePins.qml), above application windows
// and below Pentad's own overlays. What it shows and how it moves: features/screenshot/CapturePinView.qml.
Variants {
    id: host
    required property var services
    readonly property var store: services.capturePins
    // Ids only: a moved or zoomed pin keeps its window.
    model: store ? store.pins.map(pin => pin.id) : []

    PanelWindow {
        id: window
        required property string modelData
        readonly property var pin: host.store.pins.find(item => item.id === modelData) || null
        readonly property int room: view.room
        screen: Quickshell.screens.find(item => pin && item.name === pin.output) || null
        visible: !!pin && !!screen
        anchors {
            top: true
            left: true
        }
        margins {
            left: Math.round(view.placeX) - window.room
            top: Math.round(view.placeY) - window.room
        }
        implicitWidth: view.implicitWidth
        implicitHeight: view.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        color: 'transparent'
        WlrLayershell.namespace: 'pentad-pin'
        WlrLayershell.layer: WlrLayer.Top
        // A click on the pin gives it the keyboard (CapturePinView's keys); it never takes it alone.
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        mask: Region {
            item: view.frame
        }

        Screenshot.CapturePinView {
            id: view
            anchors.fill: parent
            services: host.services
            store: host.store
            pin: window.pin
        }
    }
}
