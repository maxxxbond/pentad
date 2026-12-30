pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/pentads.mjs" as Pentads
import "../../logic/widget-settings.mjs" as Builder
import "../../logic/settings-groups.mjs" as Groups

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

    // The page keeps at least this much beside the stand, or the stand steps aside.
    readonly property real pageMin: 480
    readonly property bool standBeside: manifest !== null && placement !== null && width - Metrics.standWidth - 2 * Metrics.space5 >= pageMin

    // Center the editor and stand as a pair. The editor keeps its own two page insets.
    readonly property var editorFrame: Groups.settingsFrame(width - Metrics.standWidth - Metrics.space5, Metrics)

    function t(source, args) { return services.text(source, args); }

    SettingsPage {
        id: inner
        objectName: "widget-settings-page"
        x: root.standBeside ? root.editorFrame.x - Metrics.space5 : 0
        width: root.standBeside ? root.editorFrame.width + 2 * Metrics.space5 : root.width
        height: root.height
        visible: root.page !== null
        services: root.services
        pageOverride: root.page
        backLabel: root.backLabel
        onBack: root.back()
    }

    // Built only while it is shown: a stand that stepped aside runs no widget.
    Loader {
        x: inner.x + inner.width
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
        x: inner.gutter
        y: Metrics.space5
        width: inner.pageFrame.width
        text: root.t("Widget not found.")
        textFormat: Text.PlainText
        color: Theme.tokens.textMuted
    }
}
