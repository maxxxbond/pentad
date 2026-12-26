import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import '../logic/config.mjs' as Rules

QtObject {
    id: store
    property bool preview: false
    property string configRoot: (Quickshell.env('XDG_CONFIG_HOME') || Quickshell.env('HOME') + '/.config') + '/pentad'
    property string stateRoot: (Quickshell.env('XDG_STATE_HOME') || Quickshell.env('HOME') + '/.local/state') + '/pentad'
    property string helperPath: decodeURIComponent(Qt.resolvedUrl('../helpers/pentad-files.py').toString().replace(/^file:\/\//, ''))
    property var documents: ({ theme: Rules.defaults.theme, layout: Rules.defaults.layout,
        interface: Rules.defaults.interface, spotlight: Rules.defaults.spotlight, organizer: Rules.defaults.organizer,
        notifications: Rules.defaults.notifications, screenshots: Rules.defaults.screenshots,
        wallpaper: Rules.defaults.wallpaper, models: Rules.defaults.models, displays: Rules.defaults.displays, input: Rules.defaults.input, calendars: Rules.defaults.calendars, hotkeys: Rules.defaults.hotkeys, ring: Rules.defaults.ring, snippets: Rules.defaults.snippets, modes: Rules.defaults.modes, 'mode-state': Rules.defaults['mode-state'], sound: Rules.defaults.sound,
        changes: Rules.defaults.changes, cases: Rules.defaults.cases, threads: Rules.defaults.threads })
    property var revisions: ({})
    property var generations: ({})
    property var documentStates: ({ organizer: { kind: "loading" }, notifications: { kind: "loading" } })
    property int serial: 0
    property string lastError: ''
    // Becomes true two seconds after the start-up read of every document has been applied. Reads
    // that nothing on screen needs at first (launch history, power-menu checks, phone status,
    // capture text) wait for it, so they do not compete with drawing the bars and the wallpaper.
    property bool settled: false
    property Timer settleTimer: Timer {
        interval: 2000
        onTriggered: store.settled = true
    }
    readonly property var names: ['theme', 'layout', 'interface', 'session', 'spotlight', 'plugin-state', 'screenshots', 'wallpaper', 'models', 'displays', 'input', 'calendars', 'hotkeys', 'ring', 'snippets', 'modes', 'mode-state', 'sound', 'notifications', 'shelf', 'activity', 'organizer', 'changes', 'cases', 'threads']
    readonly property var stateNames: ['mode-state', 'notifications', 'shelf', 'activity', 'organizer', 'changes', 'cases', 'threads']
    // Writes on their way per document name (a count), so a view can say a change is still being saved.
    property var writing: ({})
    function countWrite(name, step) {
        var next = Object.assign({}, writing);
        next[name] = Math.max(0, (next[name] || 0) + step);
        if (!next[name]) delete next[name];
        writing = next;
    }
    property var deferredWatchReads: ({})
    function watchChanged(name) {
        // The helper's own atomic rename can notify the watcher before its write reply.
        // Reading at that point would supersede the write and hide documentSaved from listeners.
        if (writing[name]) {
            deferredWatchReads = Object.assign({}, deferredWatchReads, { [name]: true });
            return;
        }
        reload(name);
    }
    function finishWatchRead(name) {
        if (writing[name] || !deferredWatchReads[name])
            return;
        const next = Object.assign({}, deferredWatchReads);
        delete next[name];
        deferredWatchReads = next;
        reload(name);
    }
    signal documentChanged(string name)
    // A write went through: the document before and after it, and the `meta` the caller passed to
    // save() ({ source, conversation, label }). services/ChangeJournal.qml records it.
    signal documentSaved(string name, var before, var after, var meta)
    signal commandFinished(string requestId, var result)
    function request(payload) {
        var requestId = 'file-' + (++serial);
        if (preview) {
            Qt.callLater(function() { store.commandFinished(requestId, { ok: false, reason: 'denied', message: 'Preview does not write user data' }); });
            return requestId;
        }
        var generation = (generations[payload.name] || 0) + 1;
        generations = Object.assign({}, generations, { [payload.name]: generation });
        if (payload.operation === 'read')
            documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'loading' } });
        var component = Qt.createComponent('FileRequest.qml');
        if (component.status !== Component.Ready) {
            lastError = component.errorString();
            if (payload.operation === 'read')
                documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'error', reason: 'io' } });
            Qt.callLater(function() { store.commandFinished(requestId, { ok: false, reason: 'io', message: store.lastError }); });
            return requestId;
        }
        var worker = component.createObject(store, { helperPath: helperPath, configRoot: configRoot, stateRoot: stateRoot, payload: payload });
        if (!worker) {
            if (payload.operation === 'read')
                documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'error', reason: 'io' } });
            Qt.callLater(function() { store.commandFinished(requestId, { ok: false, reason: 'io', message: 'Cannot create file helper request' }); });
            return requestId;
        }
        var writes = payload.operation === 'write';
        if (writes) countWrite(payload.name, 1);
        worker.finished.connect(function(result) {
            if (writes) store.countWrite(payload.name, -1);
            if (generations[payload.name] !== generation) {
                if (result.ok && payload.operation !== 'read' && payload.operation !== 'checkpoint')
                    store.reload(payload.name);
                commandFinished(requestId, payload.operation === 'read'
                    ? { ok: false, reason: 'conflict', message: 'Superseded read' }
                    : result);
                if (writes) store.finishWatchRead(payload.name);
                return;
            }
            if (result.ok) {
                if (payload.operation === 'read')
                    revisions = Object.assign({}, revisions, { [payload.name]: result.revision || null });
                var text = payload.operation === 'write' ? payload.text : result.text;
                if (text !== undefined) {
                    var parsed = Rules.parseDocument(payload.name, text);
                    if (parsed.ok) {
                        const previous = documents[payload.name];
                        documents = Object.assign({}, documents, { [payload.name]: parsed.value });
                        revisions = Object.assign({}, revisions, { [payload.name]: result.revision });
                        documentChanged(payload.name);
                        if (payload.operation === 'write')
                            store.documentSaved(payload.name, previous, parsed.value, payload.meta || null);
                    } else result = parsed;
                }
                if (payload.operation === 'read' && result.ok) {
                    documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'ready' } });
                } else if (payload.operation === 'read') {
                    documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'invalid', reason: result.reason || 'invalid' } });
                } else if (result.ok) {
                    documentStates = Object.assign({}, documentStates, { [payload.name]: { kind: 'ready' } });
                }
            }
            if (!result.ok && payload.operation === 'read')
                documentStates = Object.assign({}, documentStates, { [payload.name]: {
                    kind: result.reason === 'invalid' ? 'invalid' : 'error', reason: result.reason || 'io'
                } });
            if (!result.ok) lastError = result.message || result.reason;
            commandFinished(requestId, result);
            if (writes) store.finishWatchRead(payload.name);
        });
        worker.running = true;
        return requestId;
    }
    function reload(name) { return request({ operation: 'read', name: name }); }
    // Reads every document through one helper process and applies them in one change of
    // `documents`, so startup starts one interpreter instead of one per file and the shell
    // re-evaluates its config bindings once instead of once per document. A document that a
    // later reload or save has superseded keeps that newer result.
    function reloadAll() {
        var requestId = 'file-' + (++serial);
        if (preview) return requestId;
        var expected = {};
        var nextGenerations = Object.assign({}, generations);
        var loading = Object.assign({}, documentStates);
        names.forEach(function(name) {
            nextGenerations[name] = (nextGenerations[name] || 0) + 1;
            expected[name] = nextGenerations[name];
            loading[name] = { kind: 'loading' };
        });
        generations = nextGenerations;
        documentStates = loading;
        var component = Qt.createComponent('FileRequest.qml');
        var worker = component.status === Component.Ready
            ? component.createObject(store, { helperPath: helperPath, configRoot: configRoot, stateRoot: stateRoot,
                payload: { operation: 'read-many', names: names } })
            : null;
        if (!worker) {
            lastError = component.status === Component.Ready ? 'Cannot create file helper request' : component.errorString();
            Qt.callLater(function() { store.applyReads(expected, { ok: false, reason: 'io', message: store.lastError }, requestId); });
            return requestId;
        }
        worker.finished.connect(function(result) { store.applyReads(expected, result, requestId); });
        worker.running = true;
        return requestId;
    }
    function applyReads(expected, result, requestId) {
        var nextDocuments = Object.assign({}, documents);
        var nextRevisions = Object.assign({}, revisions);
        var nextStates = Object.assign({}, documentStates);
        var changed = [];
        Object.keys(expected).forEach(function(name) {
            if (generations[name] !== expected[name]) return;
            var read = result.ok && result.documents && result.documents[name]
                || { ok: false, reason: result.reason || 'io' };
            if (!read.ok) {
                nextStates[name] = { kind: read.reason === 'invalid' ? 'invalid' : 'error', reason: read.reason || 'io' };
                lastError = read.message || read.reason || 'io';
                return;
            }
            nextRevisions[name] = read.revision || null;
            if (read.text === undefined) {
                nextStates[name] = { kind: 'ready' };
                return;
            }
            var parsed = Rules.parseDocument(name, read.text);
            if (parsed.ok) {
                nextDocuments[name] = parsed.value;
                nextStates[name] = { kind: 'ready' };
                changed.push(name);
            } else {
                nextStates[name] = { kind: 'invalid', reason: parsed.reason || 'invalid' };
                lastError = parsed.message || parsed.reason;
            }
        });
        revisions = nextRevisions;
        if (changed.length) documents = nextDocuments;
        documentStates = nextStates;
        changed.forEach(function(name) { store.documentChanged(name); });
        if (!settled) settleTimer.start();
        commandFinished(requestId, result.ok ? { ok: true } : result);
    }
    function checkpoint(name) { return request({ operation: 'checkpoint', name: name }); }
    function restore(name, checkpointId) {
        return request({ operation: 'restore', name: name, checkpointId: checkpointId,
            expectedRevision: revisions[name] || null });
    }
    // expectedRevision (optional): a queued snapshot may be based on a specific successful write.
    // meta (optional): who made the change, for the change journal: { source: 'settings' |
    // 'assistant' | 'undo' | 'other', conversation, label }. It never reaches the file.
    function save(name, value, expectedRevision, meta) {
        var parsed = Rules.parseDocument(name, JSON.stringify(value));
        if (!parsed.ok) {
            var id = 'file-' + (++serial);
            Qt.callLater(function() { store.commandFinished(id, parsed); });
            return id;
        }
        // A queued snapshot may be based on a specific successful write, not the latest read.
        const revision = expectedRevision === undefined ? revisions[name] || null : expectedRevision;
        return request({ operation: 'write', name: name, text: JSON.stringify(parsed.value), expectedRevision: revision,
            meta: meta || null });
    }
    property Variants watches: Variants {
        model: store.preview ? [] : store.names
        delegate: Component {
            FileView {
                required property var modelData
                // The helper reads the document. FileView only watches for changes on disk.
                preload: false
                path: (store.stateNames.includes(modelData) ? store.stateRoot : store.configRoot) + '/' + modelData + '.json'
                watchChanges: true
                printErrors: false
                onFileChanged: store.watchChanged(modelData)
            }
        }
    }
    Component.onCompleted: { if (!preview) reloadAll(); else settleTimer.start(); }
}
