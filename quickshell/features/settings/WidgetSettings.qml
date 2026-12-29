pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/pentads.mjs" as Pentads
import "../../logic/widget-settings.mjs" as Builder
import "../../logic/settings-layout.mjs" as Frames

// Settings of one widget instance, built from its manifest: General (fields + Frame) and Placement.
// The page is rendered by SettingsPage, so it shares its header, tabs, Reset and Saved/Undo.
// The host (settings window) shows it instead of a catalog page and listens to `back`.
// Beside the page, while the window has room for both, a live stand shows the widget itself in
// one of its sections, so an edit of its size, frame or settings shows at once.
Item {
    id: root
    required property var services
    property string instanceId: ""
    property alias tabId: inner.tabId
    property string backLabel: t("Widgets")
    signal back()

    readonly property var documents: services.config.documents
    readonly property var widgets: documents.layout && documents.layout.widgets ? documents.layout.widgets : []
    readonly property int index: widgets.findIndex(function(entry) { return entry.instanceId === root.instanceId; })
    readonly property var placement: index >= 0 ? widgets[index] : null
    readonly property var entry: placement && services.plugins ? services.plugins.catalog[placement.moduleId] || null : null
    readonly property var manifest: entry ? entry.manifest : null
    // The page is rebuilt only when the set of active sections changes, not on every value edit.
    readonly property string zonesKey: manifest && placement
        ? Pentads.resolvePlacement(manifest, placement.settings, placement.slot).zones.join(",") : ""
    readonly property var page: {
        if (!manifest || !placement) return null;
        return Builder.widgetSettingsPage(manifest, { pathPrefix: "widgets." + index + ".settings",
            settings: zonesKey ? { _zones: zonesKey.split(",") } : ({}), slot: placement.slot, framePreview: !standBeside });
    }

    // The stand takes the page frame's last column while the frame has two or more, or steps aside.
    readonly property bool standBeside: manifest !== null && placement !== null && Frames.pageFrame(width).columns >= 2

    function t(source, args) { return services.text(source, args); }

    SettingsPage {
        id: inner
        objectName: "widget-settings-page"
        width: root.width
        aside: root.standBeside
        height: root.height
        visible: root.page !== null
        services: root.services
        pageOverride: root.page
        backLabel: root.backLabel
        onBack: root.back()
    }

    // Built only while it is shown: a stand that stepped aside runs no widget.
    Loader {
        x: inner.asideX + Math.round((Frames.CARD_WIDTH - Metrics.standWidth) / 2)
        y: inner.bodyTop
        width: Metrics.standWidth
        active: root.standBeside
        sourceComponent: SettingsWidgetStand {
            services: root.services
            placement: root.placement
            manifest: root.manifest
        }
    }

    PentadText {
        objectName: "widget-settings-missing"
        visible: root.page === null
        x: 24
        y: 24
        text: root.t("Widget not found.")
        textFormat: Text.PlainText
        color: Theme.tokens.textMuted
    }
}
