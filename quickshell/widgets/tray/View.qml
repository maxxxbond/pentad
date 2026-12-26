import QtQuick
import qs.features.bar
import qs.theme

// The tray icons of running apps. A dot after them parts the tray from what follows, while the tray
// has anything to show.
Grid {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller
    signal actionRequested(string action)
    readonly property var layout: services.config.documents.layout || ({})
    readonly property bool vertical: !!context && context.vertical === true
    spacing: Metrics.statusGap
    rows: vertical ? -1 : 1
    columns: vertical ? 1 : -1
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    TrayWidget {
        id: tray
        objectName: "bar-tray-widget"
        services: root.services
        outputId: root.context.outputId || ""
        mode: root.layout.trayIcons || "soft"
        vertical: root.vertical
    }
    Item {
        objectName: "tray-status-divider"
        width: 10
        height: root.vertical ? 10 : Metrics.panelControl
        visible: tray.trayItems.length > 0
        Rectangle {
            anchors.centerIn: parent
            width: 4; height: 4; radius: width / 2
            color: Theme.tokens.textMuted
            opacity: 0.9
        }
    }
}
