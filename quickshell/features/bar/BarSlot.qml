pragma ComponentBehavior: Bound
import QtQuick
import qs.plugins
import qs.theme
import '../../logic/placement.mjs' as Placement

Row {
    id: root
    required property var services
    required property string slot
    required property string outputId
    // The bar shows its wing slots whole or not at all, so it never asks a widget to shrink.
    property bool compact: false
    signal activated(string action, string instanceId)
    spacing: Metrics.space2
    readonly property var inputRegions: {
        const result = [];
        for (let i = 0; i < views.count; i++) {
            const host = views.itemAt(i);
            if (host && host.inputRegion) result.push(host.inputRegion);
        }
        return result;
    }
    readonly property real visualHeight: {
        var result = height;
        for (var i = 0; i < views.count; i++) {
            var host = views.itemAt(i);
            if (host) result = Math.max(result, host.renderedHeight);
        }
        return result;
    }
    // Where each widget of this slot stands in the window, for the layout editor: it draws its
    // selection and drop places over the live bar.
    function placementRects() {
        const result = [];
        for (let i = 0; i < views.count; i++) {
            const host = views.itemAt(i);
            if (!host)
                continue;
            const origin = host.mapToItem(null, 0, 0);
            result.push({ instanceId: host.modelData.instanceId, x: origin.x + host.lead, width: host.width - host.lead });
        }
        return result;
    }
    // The loaded view of the first widget of `moduleId` in this slot, or null: the bar's keyboard
    // stops cover parts of built-in widgets (the status icons, the clock).
    function viewFor(moduleId) {
        for (let i = 0; i < views.count; i++) {
            const placement = views.itemAt(i);
            if (placement && placement.modelData.moduleId === moduleId && placement.visible)
                return placement.hostView;
        }
        return null;
    }
    // While the layout editor carries a widget, it asks the slot to part and leave room where the
    // widget may land: { instanceId: width } opens room in front of that widget, '' at the end.
    readonly property var gaps: {
        const asked = services.settings ? services.settings.layoutGaps : null;
        return asked && asked.output === root.outputId && asked.slots && asked.slots[root.slot] ? asked.slots[root.slot] : null;
    }
    function gapBefore(instanceId) {
        return gaps && gaps[instanceId] > 0 ? gaps[instanceId] : 0;
    }
    // The room that is open now: [{ slot, before, x, width }], x in the window.
    function placementGaps() {
        const result = [];
        for (let i = 0; i < views.count; i++) {
            const host = views.itemAt(i);
            if (host && host.lead > root.spacing)
                result.push({ slot: root.slot, before: host.modelData.instanceId, x: host.mapToItem(null, 0, 0).x, width: host.lead - root.spacing });
        }
        if (tail.width > 0)
            result.push({ slot: root.slot, before: '', x: tail.mapToItem(null, 0, 0).x, width: tail.width });
        return result;
    }
    readonly property var placements: {
        const catalog = services.plugins ? services.plugins.catalog : null;
        return Placement.placementsForSlot(services.config.documents.layout.widgets, catalog, root.slot);
    }
    Repeater {
        id: views
        model: root.placements
        delegate: Item {
            id: placement
            required property var modelData
            readonly property real frameInset: modelData.frame.margin + modelData.frame.padding
            // Room the layout editor asked for in front of this widget.
            readonly property real asked: root.gapBefore(modelData.instanceId)
            property real lead: asked > 0 ? asked + root.spacing : 0
            Behavior on lead { NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
            // A widget with nothing to show (no width) takes no room in the bar, its gap included.
            readonly property bool empty: host.implicitWidth <= 0 && asked <= 0
            visible: !empty
            width: empty ? 0 : lead + host.implicitWidth + 8 + 2 * frameInset
            height: root.height || host.implicitHeight
            readonly property alias widgetAttachmentPlate: widgetPlate
            WidgetSurface {
                id: widgetPlate
                kind: placement.modelData.frame.background
                x: placement.lead + placement.modelData.frame.margin
                y: placement.modelData.frame.margin
                width: parent.width - placement.lead - 2 * placement.modelData.frame.margin
                height: parent.height - 2 * placement.modelData.frame.margin
                radius: Metrics.radiusMedium
            }
            readonly property real renderedHeight: host.renderedHeight
            readonly property var inputRegion: host.inputRegion
            readonly property var hostView: host.view
            PluginHost {
                id: host
                x: placement.lead + 4 + placement.frameInset
                width: implicitWidth
                height: implicitHeight
                anchors.verticalCenter: parent.verticalCenter
                instanceId: placement.modelData.instanceId
                moduleId: placement.modelData.moduleId
                settings: placement.modelData.settings
                context: ({ slot: root.slot, outputId: root.outputId, compact: root.compact, preview: root.services.preview,
                    placementZone: placement.modelData.zone, placementSize: placement.modelData.size })
                services: root.services
                registry: root.services.plugins
                onActionRequested: function(action) { root.activated(action, instanceId) }
            }
        }
    }
    // Room at the end of the slot. A Row leaves out an item of no width, so at rest it takes none.
    Item {
        id: tail
        width: root.gapBefore('')
        height: 1
        Behavior on width { NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
    }
}
