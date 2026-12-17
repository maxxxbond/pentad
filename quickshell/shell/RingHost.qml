pragma ComponentBehavior: Bound
import QtQuick

// The Ring's window exists only while the ring is open (services/Ring.qml).
Loader {
    id: host
    required property var services
    active: !!host.services.ring && host.services.ring.visible
    sourceComponent: Component {
        RingWindow {
            services: host.services
        }
    }
}
