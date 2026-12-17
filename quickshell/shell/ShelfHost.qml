pragma ComponentBehavior: Bound
import QtQuick

// The shelf at the pointer has a window only while it is open (services/PointerShelf.qml).
Loader {
    id: host
    required property var services
    active: !!host.services.pointerShelf && host.services.pointerShelf.visible
    sourceComponent: Component {
        ShelfWindow {
            services: host.services
        }
    }
}
