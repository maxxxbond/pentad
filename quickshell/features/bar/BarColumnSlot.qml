pragma ComponentBehavior: Bound
import QtQuick
import qs.plugins
import qs.theme
import '../../logic/placement.mjs' as Placement

// The widgets of one bar slot on a side bar, under each other (BarSlot is the same for a row). A
// widget is told that it stands in a column (`context.vertical`). One that is still wider than the
// bar is left out instead of being cut: docs/development/bar-edges.md.
Column {
    id: root
    required property var services
    required property string slot
    required property string outputId
    signal activated(string action, string instanceId)
    spacing: Metrics.space2
    readonly property real wideLimit: width - 4
    readonly property var placements: Placement.placementsForSlot(services.config.documents.layout.widgets,
        services.plugins ? services.plugins.catalog : null, root.slot)
    // The loaded view of the first widget of `moduleId` in this slot, or null (BarSlot.viewFor).
    function viewFor(moduleId) {
        for (let i = 0; i < views.count; i++) {
            const placement = views.itemAt(i);
            if (placement && placement.modelData.moduleId === moduleId && placement.visible)
                return placement.hostView;
        }
        return null;
    }
    Repeater {
        id: views
        model: root.placements
        delegate: Item {
            id: placement
            required property var modelData
            readonly property var hostView: host.view
            readonly property bool fits: host.implicitWidth > 0 && host.implicitHeight > 0 && host.implicitWidth <= root.wideLimit
            visible: fits
            width: root.width
            height: fits ? host.implicitHeight : 0
            WidgetSurface {
                kind: placement.modelData.frame.background
                x: 2
                width: parent.width - 4
                height: parent.height
                radius: Metrics.radiusMedium
            }
            PluginHost {
                id: host
                width: implicitWidth
                height: implicitHeight
                anchors.centerIn: parent
                instanceId: placement.modelData.instanceId
                moduleId: placement.modelData.moduleId
                settings: placement.modelData.settings
                context: ({ slot: root.slot, outputId: root.outputId, compact: false, vertical: true, preview: root.services.preview,
                    placementZone: placement.modelData.zone, placementSize: placement.modelData.size })
                services: root.services
                registry: root.services.plugins
                onActionRequested: function(action) { root.activated(action, instanceId) }
            }
        }
    }
}
