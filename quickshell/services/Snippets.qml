pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import "../logic/snippets.mjs" as Model

// Text snippets at runtime (logic/snippets.mjs): the `snippets` document and the helper that expands
// keywords while typing (tools/pentad_snippets.py). The helper runs only while there is something to
// expand; preview and safe mode never start it. It answers with states alone, never with typed text.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false
    readonly property bool writable: !preview && !safeMode && !config.preview
    readonly property var document: config.documents.snippets || Model.defaults
    readonly property var items: Model.itemsOf(document)
    readonly property bool wanted: writable && config.settled && document.enabled !== false && items.length > 0
    readonly property string helper: config.helperPath.replace(/[^/]*$/, 'pentad_snippets.py')

    // '' while off or starting, 'ready', 'busy' (another input method has the seat),
    // 'unsupported' (the desktop offers no input methods) or 'failed'.
    property string status: ''
    property int failures: 0
    property string pendingSave: ''
    property string lastError: ''

    onWantedChanged: root.restart()
    onItemsChanged: if (expander.running)
        root.hand()
    Component.onCompleted: root.restart()
    Component.onDestruction: expander.running = false

    // Starts over; also after another input method was closed (Settings has a button for it).
    function restart() {
        root.failures = 0;
        root.status = '';
        retry.stop();
        expander.running = root.wanted;
    }
    function hand() {
        expander.write(JSON.stringify({
            snippets: root.items
        }) + '\n');
    }

    property Process process: Process {
        id: expander
        command: ['python3', '-I', root.helper]
        stdinEnabled: true
        onStarted: root.hand()
        stdout: SplitParser {
            onRead: line => {
                let reply = null;
                try {
                    reply = JSON.parse(line);
                } catch (error) {
                    return;
                }
                if (root.wanted && reply && ['ready', 'busy', 'unsupported', 'failed'].indexOf(reply.status) >= 0)
                    root.status = reply.status;
            }
        }
        onExited: {
            if (!root.wanted || root.status === 'busy' || root.status === 'unsupported')
                return;
            root.status = 'failed';
            if (root.failures < 3) {
                root.failures++;
                retry.restart();
            }
        }
    }
    property Timer retryTimer: Timer {
        id: retry
        interval: 10000
        onTriggered: if (root.wanted)
            expander.running = true
    }

    // ---- the editor ----

    function save(doc) {
        if (!root.writable)
            return false;
        root.pendingSave = root.config.save('snippets', doc);
        return root.pendingSave !== '';
    }
    // The reason it cannot be saved, or ''. `index` is -1 for a new snippet.
    function put(index, keyword, text) {
        const reason = Model.problem(root.items, index, keyword, text);
        if (reason)
            return reason;
        return root.save(Model.withSnippet(root.document, index, keyword, text)) ? '' : 'failed';
    }
    function remove(index) {
        return root.save(Model.withoutSnippet(root.document, index));
    }
    property Connections saved: Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (id !== root.pendingSave)
                return;
            root.pendingSave = '';
            root.lastError = result && result.ok ? '' : (result && (result.message || result.reason)) || 'failed';
        }
    }
}
