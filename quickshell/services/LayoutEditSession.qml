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
