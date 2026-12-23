import QtQuick
import qs.features.bar
import qs.theme
import "../../logic/placement.mjs" as Placement

// The status row: keyboard layout, updates, the network, sound and battery icons that open the
// control center, then the next meeting. A dot parts the icons from the clock when the clock
// follows in the same slot.
Row {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller
    signal actionRequested(string action)
    spacing: Metrics.statusGap
    // The bar's keyboard stops find these by name (BarFace).
    readonly property alias statusCluster: cluster
    readonly property alias meetingChip: meeting
    readonly property alias meetingMenu: menu
    readonly property bool clockFollows: {
        const catalog = services.plugins ? services.plugins.catalog : null;
        const list = Placement.placementsForSlot(services.config.documents.layout.widgets, catalog, context.slot || "");
        const own = list.findIndex(item => item.instanceId === root.instanceId);
        return own >= 0 && list.slice(own + 1).some(item => item.moduleId === "pentad.clock");
    }
    KeyboardLayoutIndicator {
        objectName: "bar-keyboard-indicator"
        services: root.services
        ink: Theme.tokens.textStrong
        anchors.verticalCenter: parent.verticalCenter
    }
    UpdatesIndicator { services: root.services; anchors.verticalCenter: parent.verticalCenter }
    StatusCluster {
        id: cluster
        objectName: "bar-status-cluster"
        services: root.services
        anchors.verticalCenter: parent.verticalCenter
        onActivated: root.actionRequested("right")
    }
    Item {
        objectName: "clock-status-divider"
        width: 10; height: Metrics.panelControl
        visible: root.clockFollows
        anchors.verticalCenter: parent.verticalCenter
        Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: width / 2; color: Theme.tokens.textMuted; opacity: 0.9 }
    }
    MeetingChip {
        id: meeting
        objectName: "bar-meeting-chip"
        services: root.services
        anchors.verticalCenter: parent.verticalCenter
        onMenuRequested: menu.open(false)
        MeetingMenu { id: menu; services: root.services; anchorItem: meeting; onCalendarRequested: root.actionRequested("right") }
    }
}
