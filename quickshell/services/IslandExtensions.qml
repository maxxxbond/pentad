import QtQuick
import "../logic/island-extensions.mjs" as Rules

// The widgets' activities for the Live Island (services.island as the host keeps it). Each widget's
// facade (plugins/IslandFacade.qml) publishes under a key of its own; the island shows the activity
// published most recently and hands clicks back to the facade that owns it.
QtObject {
    id: root
    property var entries: ({})
    property var owners: ({})
    property int order: 0
    property int tokens: 0
    readonly property var current: Rules.currentActivity(entries)

    function nextToken() {
        return String(++tokens);
    }
    function publish(key, owner, activity) {
        if (typeof key !== 'string' || key === '' || !activity) return false;
        const known = entries[key];
        const next = Object.assign({}, entries);
        // A widget updating what it already shows keeps its place; a new activity goes on top.
        next[key] = { activity: activity, order: known ? known.order : ++order };
        const holders = Object.assign({}, owners);
        holders[key] = owner;
        owners = holders;
        entries = next;
        return true;
    }
    function withdraw(key) {
        if (!Object.prototype.hasOwnProperty.call(entries, key)) return;
        const next = Object.assign({}, entries);
        delete next[key];
        const holders = Object.assign({}, owners);
        delete holders[key];
        entries = next;
        owners = holders;
    }
    // Called by the island for a click the activity asked for.
    function activate(key, button) {
        const entry = entries[key];
        const owner = owners[key];
        if (!entry || !owner || entry.activity.buttons.indexOf(button) < 0) return;
        owner.activated(button);
    }
}
