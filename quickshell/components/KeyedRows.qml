import QtQuick
import "../logic/live-lists.mjs" as LiveLists

// Rows for a Repeater that survive list updates. Give it `items` (an array of objects with an id);
// use `model` as the Repeater's model and, in the delegate, `required property string key` with
// `readonly property var modelData: rows.item(key)`. A row is created when its key appears and
// destroyed when it goes; a row whose data changed only updates its bindings, so hover, press and
// running animations stay with it. See logic/live-lists.mjs.
QtObject {
    id: root
    property var items: []
    // The field that names an item; string items are their own key.
    property string keyField: "id"
    property var lookup: ({})
    readonly property int count: rows.count
    property ListModel model: ListModel { id: rows }

    function item(key) {
        return Object.prototype.hasOwnProperty.call(lookup, key) ? lookup[key] : null;
    }
    function sync() {
        const next = LiveLists.uniqueKeys(items, keyField);
        const current = [];
        for (let i = 0; i < rows.count; i++) current.push(rows.get(i).key);
        // The data first, so rows that stay read their new values when the list moves around them.
        lookup = LiveLists.byKey(items, keyField);
        const steps = LiveLists.keyedSteps(current, next);
        for (let i = 0; i < steps.length; i++) {
            const step = steps[i];
            if (step.op === "remove") rows.remove(step.index, 1);
            else if (step.op === "move") rows.move(step.from, step.to, 1);
            else rows.insert(step.index, { key: step.key });
        }
    }
    onItemsChanged: sync()
    onKeyFieldChanged: { rows.clear(); sync(); }
    Component.onCompleted: sync()
}
