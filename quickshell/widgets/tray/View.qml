import QtQuick
import qs.features.bar
import qs.theme

// The tray icons of running apps. A dot after them parts the tray from what follows, while the tray
// has anything to show.
Row {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller
    signal actionRequested(string action)
    readonly property var layout: services.config.documents.layout || ({})
    spacing: Metrics.statusGap
    TrayWidget {
        id: tray
        objectName: "bar-tray-widget"
        services: root.services
        outputId: root.context.outputId || ""
        mode: root.layout.trayIcons || "soft"
        anchors.verticalCenter: parent.verticalCenter
    }
    Item {
        objectName: "tray-status-divider"
        width: 10
        height: Metrics.panelControl
        visible: tray.trayItems.length > 0
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.centerIn: parent
            width: 4; height: 4; radius: width / 2
            color: Theme.tokens.textMuted
            opacity: 0.9
        }
    }
}
