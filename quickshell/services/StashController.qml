import QtQuick
import QtQml

// Every piece of Stash UI state lives here, not in a window, so the Stash can switch between
// the layer-shell overlay and a normal toplevel without losing the search, the filter, the
// selection, an unsent draft or the scroll position. Views and window frames only bind to it.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false

    readonly property bool writable: !preview && !safeMode && !config.preview
    // 'overlay' (centered layer-shell panel) or 'window' (tiling toplevel), from interface.stashWindow.
    readonly property string mode: config.documents && config.documents.interface
        && config.documents.interface.stashWindow === 'window' ? 'window' : 'overlay'

    property bool visible: false
    property string query: ''
    // 'all' | 'file' | 'photo' | 'link' | 'text'
    property string filter: 'all'
    // Entry ids; always reassign the array so bindings see the change.
    property var selectedIds: []
    property string selectionAnchor: ''
    property string draft: ''
    property int draftRevision: 0
    onDraftChanged: draftRevision++
    property int submittedRevision: -1
    property string draftRequest: ''
    property var commandShelf: null
    property var dropRequests: ({})
    readonly property bool dropPending: Object.keys(dropRequests).length > 0
    property var failedDrops: []
    property int dropAdded: 0
    property string dropNotice: ''
    property real contentY: 0
    // Section ids whose photo strip is expanded into a grid.
    property var expandedDays: []
    // True from the moment a row or photo starts a drag-out until it ends: the Stash's own drop
    // targets then neither invite nor take the drag.
    property bool exporting: false
    // True only while the compositor holds that drag; the overlay lets input through until it ends.
    property bool dragging: false

    // show() was called while a toplevel window is already open: raise and focus it.
    signal focusRequested

    // The draft and its receipt must survive moving between the sidebar, overlay and window.
    function submitDraft(shelf) {
        if (!draft.trim() || draftRequest) return false;
        const revision = draftRevision;
        commandShelf = shelf;
        const id = shelf.addNote(draft);
        if (!id) return false;
        submittedRevision = revision;
        draftRequest = id;
        return true;
    }

    function queueDrop(shelf, request) {
        if (!request) return false;
        commandShelf = shelf;
        const id = request.method === 'addUris' ? shelf.addUris(request.uris)
            : request.method === 'addOffer' ? shelf.addOffer(request.offer) : '';
        if (!id) return false;
        if (!dropPending) dropAdded = 0;
        dropNotice = '';
        noticeTimer.stop();
        dropRequests = Object.assign({}, dropRequests, { [id]: request });
        return true;
    }

    function retryDrops(shelf) {
        if (!failedDrops.length || dropPending) return false;
        const retry = failedDrops;
        failedDrops = [];
        for (const request of retry)
            if (!queueDrop(shelf, request)) failedDrops = failedDrops.concat([request]);
        return dropPending;
    }

    property Connections shelfReceipts: Connections {
        target: root.commandShelf
        function onCommandFinished(id, result) {
            if (id === root.draftRequest) {
                if (result?.ok && root.draftRevision === root.submittedRevision) root.draft = '';
                root.draftRequest = '';
                root.submittedRevision = -1;
            }
            if (!Object.prototype.hasOwnProperty.call(root.dropRequests, id)) return;
            const request = root.dropRequests[id];
            const remaining = Object.assign({}, root.dropRequests);
            delete remaining[id];
            if (result?.ok) root.dropAdded += (result.added || []).length;
            else root.failedDrops = root.failedDrops.concat([request]);
            root.dropRequests = remaining;
            if (!root.dropPending && !root.failedDrops.length) {
                root.dropNotice = root.dropAdded ? 'added' : 'present';
                root.noticeTimer.restart();
            }
        }
    }

    property Timer noticeTimer: Timer {
        interval: 1400
        onTriggered: root.dropNotice = ''
    }

    function show() {
        if (root.visible) {
            if (root.mode === 'window')
                root.focusRequested();
            return;
        }
        root.visible = true;
    }

    function hide() {
        root.visible = false;
        root.exporting = false;
        root.dragging = false;
    }

    // An open toplevel window is focused, not hidden: in 'window' mode the shortcut raises it.
    function toggle() {
        if (root.visible && root.mode === 'window')
            root.focusRequested();
        else if (root.visible)
            root.hide();
        else
            root.show();
    }

    // Saves the whole interface document with the new mode. The window frame follows `mode`
    // once the config store confirms the write; `visible` and the rest of the state stay as they are.
    function setMode(next) {
        if (!root.writable || (next !== 'overlay' && next !== 'window'))
            return false;
        if (next === root.mode)
            return true;
        const current = root.config.documents.interface || {};
        return root.config.save('interface', Object.assign({}, current, {
            stashWindow: next
        })) !== '';
    }

    function selectOnly(id) {
        const value = id === undefined || id === null ? '' : String(id);
        root.selectedIds = value ? [value] : [];
        root.selectionAnchor = value;
    }

    function clearSelection() {
        root.selectedIds = [];
        root.selectionAnchor = '';
    }
}
