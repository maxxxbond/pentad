pragma ComponentBehavior: Bound
import QtQuick

// The Ring's window exists only while the ring is open (services/Ring.qml).
Loader {
    id: host
    required property var services
    active: !!host.services.ring && host.services.ring.visible
    Connections {
        target: host.services.compositor
        function onRawEvent(event) {
            if (event && event.name === 'custom' && event.data === 'pentad:drag-ring')
                host.services.ring.openDrop();
        }
    }
    sourceComponent: Component {
        RingWindow {
            services: host.services
        }
    }
}
