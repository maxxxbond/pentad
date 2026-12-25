import QtQuick
import qs.features.bar

Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var controller
    required property var services
    signal actionRequested(string action)
    readonly property bool vertical: !!context && context.vertical === true
    // The bar's own island, or on a side bar its disc.
    readonly property Item island: vertical ? column.item : row.item
    implicitWidth: island ? island.implicitWidth : 0
    implicitHeight: island ? island.implicitHeight : 0
    readonly property real renderedHeight: island && island.renderedHeight !== undefined ? island.renderedHeight : implicitHeight
    readonly property var inputRegion: island && island.inputRegion ? island.inputRegion : null
    visible: !!controller
    Loader {
        id: row
        anchors.fill: parent
        active: !root.vertical
        sourceComponent: LiveIsland {
            services: root.controller ? root.controller.serviceFacade : root.services
            outputId: root.context.outputId
            consumerId: 'island:' + root.context.outputId + ':' + root.instanceId
            onActivated: root.actionRequested('activity')
        }
    }
    Loader {
        id: column
        anchors.fill: parent
        active: root.vertical
        sourceComponent: IslandColumn {
            services: root.controller ? root.controller.serviceFacade : root.services
            outputId: root.context.outputId
            onActivated: root.actionRequested('activity')
        }
    }
}
