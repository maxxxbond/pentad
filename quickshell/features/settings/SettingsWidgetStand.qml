pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.layout
import qs.plugins
import qs.theme
import "../../logic/pentads.mjs" as Pentads
import "../../logic/placement.mjs" as Placement
import "../../logic/welcome.mjs" as Welcome

// The live stand beside a widget's settings: the widget's own view, drawn as the shell draws it in
// one of its sections, with that section's size and the widget's frame, on a strip of the bar or a
// menu's sheet. Every edit on the page shows here at once. Its sections and, for a widget that
// draws them, the states "Active", "Unavailable" and "Error" are picked under the stage.
Item {
    id: root
    required property var services
    required property var placement
    required property var manifest

    readonly property var documents: services.config.documents
    readonly property var layout: documents.layout || ({})
    readonly property var places: Placement.standPlaces(manifest, placement)
    property string zone: ""
    readonly property var place: {
        for (let i = 0; i < places.length; ++i)
            if (places[i].zone === zone)
                return places[i];
        return places.length ? places[0] : null;
    }
    readonly property bool menu: !!place && place.kind === "menu"
    readonly property var meta: Welcome.widgetMeta(manifest)
    readonly property real frameInset: place ? place.frame.margin + place.frame.padding : 0

    function t(source, args) {
        return services.text(source, args);
    }

    implicitWidth: stand.implicitWidth
    implicitHeight: stand.implicitHeight
    visible: place !== null

    PentadStand {
        id: stand
        objectName: "settings-widget-stand"
        width: root.width
        surface: root.menu ? "menu" : "bar"
        align: !root.place ? "left" : root.place.zone === "center" ? "center" : root.place.zone === "right" ? "right" : "left"
        barHeight: Number(root.layout.barHeight) || 40
        barTransparent: root.layout.barTransparent === true
        sectionChoices: root.places.map(function (entry) {
            const found = Pentads.zoneOf(entry.zone);
            return {
                value: entry.zone,
                label: root.t(found ? found.label : entry.zone)
            };
        })
        section: root.place ? root.place.zone : ""
        onSectionChanged: root.zone = section
        sectionsName: root.t("Section")
        stateChoices: preview.showsStates ? [
            {
                value: "ready",
                label: root.t("Active")
            },
            {
                value: "unavailable",
                label: root.t("Unavailable")
            },
            {
                value: "error",
                label: root.t("Error")
            }
        ] : []
        statesName: root.t("State")

        // The widget in its frame, as BarSlot and the menus place it.
        Item {
            id: framed
            width: root.menu ? stand.menuContentWidth : preview.implicitWidth + 2 * root.frameInset
            height: root.menu ? preview.implicitHeight + 2 * root.frameInset : stand.barHeight
            WidgetSurface {
                kind: root.place ? root.place.frame.background : "none"
                x: root.place ? root.place.frame.margin : 0
                y: root.place ? root.place.frame.margin : 0
                width: parent.width - 2 * x
                height: parent.height - 2 * y
                radius: root.menu ? Metrics.radiusCard : Metrics.radiusMedium
            }
            WidgetPreview {
                id: preview
                x: root.frameInset
                y: root.menu ? root.frameInset : (parent.height - height) / 2
                width: root.menu ? parent.width - 2 * root.frameInset : implicitWidth
                height: implicitHeight
                services: root.services
                moduleId: root.placement ? root.placement.moduleId : ""
                instanceId: root.placement ? root.placement.instanceId : ""
                settings: root.placement && root.placement.settings ? root.placement.settings : ({})
                zone: root.place ? root.place.zone : ""
                slot: root.place ? root.place.slot : ""
                size: root.place && root.place.size ? root.place.size : ""
                faceSize: size
                previewState: stand.previewState
                name: root.manifest ? root.t(root.manifest.name) : ""
                iconSource: root.meta && root.meta.icon ? Qt.resolvedUrl("../../assets/icons/" + root.meta.icon) : ""
            }
        }
    }
}
