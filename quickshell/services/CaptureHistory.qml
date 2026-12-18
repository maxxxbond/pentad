pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import '../logic/capture-history.mjs' as History
import '../logic/bar-tools.mjs' as Tools

// Saved captures and the text recognised in each, kept in $XDG_STATE_HOME/pentad/captures.json.
// Every saved screenshot is recorded here; its text is read in the resident worker afterwards, one
// capture at a time. The list never leaves the machine.
QtObject {
    id: root
    required property var services
    property var history: History.emptyHistory()
    property bool loaded: false
    property var checkedEntries: []
    // Path being read now, and paths that failed in this session and are not retried until the next.
    property string recognizing: ''
    property var failed: ({})
    readonly property bool enabled: !services.preview && !services.safeMode
    // Checking old captures and reading their text waits until the shell has settled.
    readonly property bool settled: services.config.settled !== false
    onSettledChanged: refresh()
    readonly property string stateRoot: (Quickshell.env('XDG_STATE_HOME') || Quickshell.env('HOME') + '/.local/state') + '/pentad'
    readonly property string languages: {
        const layout = services.config.documents.layout;
        const ocr = layout && layout.barTools && layout.barTools.ocr;
        return ocr && ocr.languages ? ocr.languages : Tools.barToolsDefaults.ocr.languages;
    }

    function search(query, radius) { return History.searchHistory(history, query, radius > 0 ? radius : 40); }

    function record(path, width, height) {
        if (!enabled || !path) return;
        const next = History.addEntry(history, { path: path, time: Date.now(), width: width, height: height });
        if (next === history) return;
        history = next;
        save();
        recognizeNext();
    }

    function forget(path) {
        const next = History.removeEntry(history, path);
        if (next === history) return;
        history = next;
        save();
    }

    function save() {
        if (!enabled || !loaded) return;
        file.setText(JSON.stringify(history));
    }

    // Copy a capture back to the clipboard, or open it in the default viewer.
    function copy(path) {
        if (!enabled || !history.entries.some(item => item.path === path)) return false;
        Quickshell.execDetached(['sh', '-c', 'wl-copy --type image/png < "$1"', 'pentad', path]);
        return true;
    }
    function openFile(path) {
        if (!enabled || !history.entries.some(item => item.path === path)) return false;
        Quickshell.execDetached(['xdg-open', path]);
        return true;
    }

    // Drop the captures whose files are gone, then read the ones that still have no text.
    function refresh() {
        if (!enabled || !loaded || !settled || existing.running) return;
        if (!history.entries.length) return;
        checkedEntries = history.entries;
        // Print indices, not file names: a valid local path can contain a newline.
        existing.command = ['sh', '-c', 'i=0; for f; do [ -f "$f" ] || printf \'%d\\n\' "$i"; i=$((i+1)); done', 'pentad']
            .concat(checkedEntries.map(item => item.path));
        existing.running = true;
    }

    function recognizeNext() {
        if (!enabled || !loaded || recognizing) return;
        const worker = services.worker;
        if (!worker || !worker.accepts('image.ocr')) return;
        const path = History.pendingText(history).find(item => !failed[item]);
        if (!path) return;
        recognizing = path;
        worker.request('image.ocr', { uri: Tools.fileUri(path), language: languages, psm: 6, filterInstalled: true }, {
            timeoutMs: 100000,
            onResult: function(answer) { root.recognized(path, answer); }
        });
    }

    function recognized(path, answer) {
        recognizing = '';
        if (answer && answer.ok === true) {
            const text = Tools.clipUtf8(String(answer.value && answer.value.text || '').trim(), History.MAX_TEXT_LENGTH);
            history = History.setText(history, path, text);
            save();
        } else {
            const next = Object.assign({}, failed);
            next[path] = true;
            failed = next;
            // A worker that is down stays down for this pass; the next save or refresh tries again.
            const reason = answer && answer.reason ? answer.reason : '';
            if (['unavailable', 'service-stopped', 'service-missing', 'busy', 'preview'].indexOf(reason) >= 0) return;
        }
        recognizeNext();
    }

    property FileView file: FileView {
        path: root.enabled ? root.stateRoot + '/captures.json' : ''
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            let parsed = null;
            try { parsed = JSON.parse(root.file.text()); } catch (error) { parsed = null; }
            root.history = History.parseHistory(parsed);
            root.loaded = true;
            root.refresh();
        }
        // No file yet: start empty.
        onLoadFailed: root.loaded = true
    }

    property Process existing: Process {
        stdout: StdioCollector { id: probeOutput }
        onExited: function(code, status) {
            const checked = root.checkedEntries;
            root.checkedEntries = [];
            // Partial output on failure says nothing about unchecked files.
            if (code === 0 && status === 0 && root.enabled) {
                const next = History.pruneMissing(root.history, checked, probeOutput.text);
                if (next !== root.history) {
                    root.history = next;
                    root.save();
                }
            }
            root.recognizeNext();
        }
    }

    property Connections saves: Connections {
        target: root.services.screenshot
        function onExported(closeAfter) {
            const result = root.services.screenshot.lastExport;
            if (result && result.saved && result.path) root.record(result.path, result.width || 0, result.height || 0);
        }
    }
}
