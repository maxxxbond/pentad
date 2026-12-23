import QtQuick
import QtQml

// One optimistic layout per editor, but the write queue belongs to Settings and outlives its window.
QtObject {
    id: root
    required property var config
    property bool readOnly: false
    readonly property var stored: config ? config.documents.layout : null
    readonly property var layout: draft || stored
    readonly property bool writable: !!stored && !readOnly && !config.preview && reloadId === ''
        && (pendingId !== '' || !config.documentStates?.layout || config.documentStates.layout.kind === 'ready')
    property var draft: null
    // The widgets lists before each change, newest last, for Undo. The editor and `pentad layout` share it.
    property var history: []
    property bool queued: false
    property string pendingId: ''
    property string reloadId: ''
    signal saveFailed()

    function submit(document) {
        if (!writable)
            return false;
        draft = document;
        if (pendingId) {
            queued = true;
            return true;
        }
        return write(document);
    }

    // Saves a new widgets list and remembers the old one for Undo.
    function apply(widgets) {
        const current = layout;
        if (!current || widgets === current.widgets)
            return false;
        if (!submit(Object.assign({}, current, { widgets: widgets })))
            return false;
        history = history.concat([current.widgets]);
        return true;
    }

    // Walks back one change. Returns false when there is nothing to undo or the layout cannot be written.
    function undo() {
        const current = layout;
        if (!history.length || !current)
            return false;
        if (!submit(Object.assign({}, current, { widgets: history[history.length - 1] })))
            return false;
        history = history.slice(0, -1);
        return true;
    }

    function write(document, revision) {
        const id = config.save('layout', document, revision);
        if (typeof id === 'string' && id !== '') {
            pendingId = id;
            return true;
        }
        discard('');
        return false;
    }

    function discard(reason) {
        if (reason === 'conflict')
            reloadId = config.reload('layout');
        pendingId = '';
        queued = false;
        draft = null;
        history = [];
        saveFailed();
    }

    property Connections configEvents: Connections {
        target: root.config
        function onCommandFinished(requestId, result) {
            if (root.reloadId && requestId === root.reloadId) {
                root.reloadId = '';
                return;
            }
            if (!root.pendingId || requestId !== root.pendingId)
                return;
            if (!result || !result.ok) {
                root.discard(result ? result.reason : '');
                return;
            }
            if (root.queued) {
                if (root.readOnly || root.config.preview) {
                    root.discard('');
                    return;
                }
                root.queued = false;
                // The next snapshot builds on this write, not whatever another writer put there since.
                if (typeof result.revision === 'string' && result.revision !== '')
                    root.write(root.draft, result.revision);
                else
                    root.discard('conflict');
                return;
            }
            root.pendingId = '';
            root.queued = false;
            root.draft = null;
        }
    }
}
