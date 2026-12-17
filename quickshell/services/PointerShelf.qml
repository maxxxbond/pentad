pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/pointer-shelf.mjs" as Model
import "../logic/shelf.mjs" as ShelfLogic

// The shelf at the pointer (logic/pointer-shelf.mjs): whether it is open, which face it shows and
// what it has collected since it opened. shell/ShelfHost.qml shows it; its key is the `shelf`
// action of the hotkey registry. What is dropped on it is kept in the Stash (services/Shelf.qml),
// so nothing is lost when the shelf closes.
QtObject {
    id: root
    required property var shelf
    property bool preview: false
    property bool safeMode: false

    property bool visible: false
    // 'probe' | 'target' | 'stack' | 'list'
    property string mode: 'probe'
    // 'stash' | 'clipboard'
    property string tab: 'stash'
    // The ids the Stash held when the shelf opened.
    property var baseline: []
    readonly property var entries: root.shelf ? root.shelf.entries || [] : []
    readonly property var collected: root.visible ? Model.collected(root.entries, root.baseline) : []
    readonly property var metadata: root.shelf && root.shelf.files ? root.shelf.files.metadata || ({}) : ({})
    // What dragging the stack out carries.
    readonly property var dragUris: Model.dragUris(root.collected, entry => ShelfLogic.shelfDragUri(entry, root.metadata[ShelfLogic.shelfLocalUri(entry)]))
    // The stack is being dragged out; the window lets the pointer through meanwhile.
    property bool dragging: false

    onCollectedChanged: if (root.visible && root.collected.length > 0 && root.mode !== 'stack')
        root.mode = Model.next(root.mode, 'kept')

    function open(tab) {
        root.baseline = root.entries.map(entry => entry.id);
        root.tab = tab === 'clipboard' ? 'clipboard' : 'stash';
        root.mode = 'probe';
        root.dragging = false;
        root.visible = true;
    }
    function close() {
        root.visible = false;
        root.dragging = false;
    }
    function toggle() {
        if (root.visible)
            root.close();
        else
            root.open();
    }
    function event(name) {
        root.mode = Model.next(root.mode, name);
    }
}
