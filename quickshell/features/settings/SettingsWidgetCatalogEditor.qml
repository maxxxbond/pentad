import QtQuick
import "../../logic/layout-edit.mjs" as Edit
import "../../logic/pentads.mjs" as Pentads

// Widget catalog editor for a SettingsField: maps the field's widget entries onto
// SettingsWidgetCatalog and writes reorder/remove/toggle edits back through the owner.
// `owner` is the owning SettingsField.
SettingsWidgetCatalog {
    id: widgetCatalog
    required property var owner
    enabled: !owner.blocked
    readonly property var entries: Array.isArray(owner.displayed) ? owner.displayed : []
    addLabel: owner.t("Add widget")
    configureLabel: owner.t("Settings")
    removeLabel: owner.t("Remove")
    enableLabel: owner.t("Enabled")
    offLabel: owner.t("Off")
    moveHint: owner.t("Alt + arrows reorder")
    function entryId(entry) { return String(entry.instanceId !== undefined ? entry.instanceId : entry.moduleId); }
    model: entries.map(function(entry) {
        const manifest = owner.manifestOf(entry);
        const zones = owner.zonesOf(entry, manifest);
        // A tool of the left panel: always there, so the card only opens its settings.
        const fixed = manifest !== null && !Pentads.placeableZones(manifest).length;
        return {
            id: widgetCatalog.entryId(entry),
            moduleId: String(entry.moduleId),
            label: manifest && manifest.name ? String(manifest.name) : String(entry.moduleId),
            fixed: fixed,
            enabled: fixed || entry.enabled !== false && (manifest === null || zones.length > 0),
            zones: zones,
            zoneLabel: fixed ? owner.t("Left menu") : owner.zoneLabel(zones),
            configurable: manifest !== null,
        };
    })
    onConfigure: function(id) { owner.controller.openWidget(id); }
    onAdded: owner.controller.runAction("widgets.add")
    onReordered: function(ids) {
        const byId = {};
        entries.forEach(function(entry) { byId[widgetCatalog.entryId(entry)] = entry; });
        owner.change(ids.map(function(id) { return byId[id]; }));
    }
    onRemoved: function(id) {
        owner.change(entries.filter(function(entry) { return widgetCatalog.entryId(entry) !== id; }));
    }
    onToggled: function(id, enabled) {
        const plugins = owner.services ? owner.services.plugins : null;
        owner.change(Edit.switchWidget(entries, plugins ? plugins.catalog : null, id, enabled));
    }
}
