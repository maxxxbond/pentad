import QtQuick
import "../logic/change-journal.mjs" as Journal

// Keeps the `changes` journal: every settings save, whoever made it, lands here with its old and
// new values (logic/change-journal.mjs), and any entry can be rolled back. Writes are batched; a
// write that meets a file changed elsewhere reads it again and retries once. Risky changes can be
// held for a few seconds and roll back by themselves unless kept (`hold` / `keep`).
QtObject {
    id: root
    required property bool preview
    required property bool safeMode
    property var config: null
    readonly property bool active: !preview && !safeMode && !!config
    readonly property var journal: config ? Journal.parseChanges(config.documents.changes) : Journal.changesDefaults
    // Records waiting for the next write: [{ name, before, after, meta, at }]
    property var queue: []
    property string writeRequest: ''
    property bool retried: false
    property var inFlight: []
    property var stagedEntries: []
    property bool undoBusy: false
    readonly property bool undoPending: undoBusy || queue.length > 0 || !!writeRequest
    signal recordingFailed(var records)
    // config requestId -> handler(result), for undo writes.
    property var undoWrites: ({})
    // Held changes: entryId -> deadline (ms). They roll back unless kept in time.
    property var held: ({})
    // Entries recorded by the last flush, so a caller can name what its own save produced.
    signal recorded(var entries)
    // result: { ok, undone: [ids], conflicts, skipped }
    signal undoFinished(string token, var result)

    function now() {
        return Date.now();
    }

    property Connections saves: Connections {
        target: root.config
        ignoreUnknownSignals: true
        function onDocumentSaved(name, before, after, meta) {
            if (!root.active || Journal.journaledDocuments.indexOf(name) < 0)
                return;
            root.queue = root.queue.concat([
                {
                    name: name,
                    before: before,
                    after: after,
                    meta: meta,
                    at: root.now()
                }
            ]);
            flushTimer.restart();
        }
        function onCommandFinished(requestId, result) {
            if (requestId === root.writeRequest) {
                root.writeRequest = '';
                if (result && result.ok !== true && result.reason === 'conflict' && !root.retried) {
                    root.retried = true;
                    root.queue = root.inFlight.concat(root.queue);
                    root.config.reload('changes');
                } else if (result && result.ok === true) {
                    root.retried = false;
                    root.recorded(root.stagedEntries);
                } else {
                    root.retried = false;
                    root.recordingFailed(root.inFlight);
                }
                root.inFlight = [];
                root.stagedEntries = [];
                if (root.queue.length)
                    flushTimer.restart();
                return;
            }
            const handler = root.undoWrites[requestId];
            if (!handler)
                return;
            const next = Object.assign({}, root.undoWrites);
            delete next[requestId];
            root.undoWrites = next;
            handler(result);
        }
    }
    property Timer flushTimer: Timer {
        id: flushTimer
        interval: 400
        onTriggered: root.flush()
    }
    function flush() {
        if (!active || !queue.length || writeRequest)
            return;
        const state = config.documentStates ? config.documentStates.changes : null;
        // Never replace a journal that could not be read.
        if (state && state.kind !== 'ready') {
            if (state.kind === 'loading')
                flushTimer.restart();
            else {
                const rejected = queue;
                queue = [];
                retried = false;
                recordingFailed(rejected);
            }
            return;
        }
        let next = config.documents.changes;
        const entries = [];
        inFlight = queue;
        queue = [];
        for (const item of inFlight) {
            if (item.undone) {
                next = Journal.markUndone(next, item.undone, item.at);
                continue;
            }
            const result = Journal.recordSave(next, item.name, item.before, item.after, item.meta, item.at);
            next = result.journal;
            if (result.entry)
                entries.push(result.entry);
        }
        if (!entries.length && !inFlight.some(item => item.undone)) {
            inFlight = [];
            return;
        }
        stagedEntries = entries;
        writeRequest = config.save('changes', next);
    }

    // Rolls entries back. done(result) is optional; undoFinished(token, result) fires as well.
    function undo(ids, token, options) {
        const label = token || '';
        if (!active) {
            Qt.callLater(() => root.undoFinished(label, {
                    ok: false,
                    reason: preview ? 'preview' : 'safe-mode'
                }));
            return false;
        }
        if (undoPending) {
            Qt.callLater(() => root.undoFinished(label, { ok: false, reason: 'busy', undone: [] }));
            return false;
        }
        const plan = Journal.undoPlan(config.documents.changes, ids, config.documents, options);
        const names = Object.keys(plan.writes);
        if (!names.length) {
            Qt.callLater(() => root.undoFinished(label, {
                    ok: plan.conflicts.length === 0,
                    reason: plan.conflicts.length ? 'conflict' : 'nothing',
                    undone: [],
                    conflicts: plan.conflicts,
                    skipped: plan.skipped
                }));
            return false;
        }
        undoBusy = true;
        let pending = names.length;
        const succeeded = new Set();
        let failed = null;
        for (const name of names) {
            const requestId = config.save(name, plan.writes[name], undefined, {
                source: 'undo',
                label: label
            });
            const next = Object.assign({}, undoWrites);
            next[requestId] = function (result) {
                if (!result || result.ok !== true)
                    failed = result || {
                        ok: false,
                        reason: 'io'
                    };
                else
                    succeeded.add(name);
                if (--pending > 0)
                    return;
                const applied = plan.undone.filter(id => root.journal.entries.some(entry => entry.id === id && succeeded.has(entry.document)));
                if (applied.length) {
                    root.keep(applied);
                    root.markUndone(applied);
                }
                root.undoBusy = false;
                root.undoFinished(label, {
                    ok: !failed && plan.conflicts.length === 0,
                    reason: failed ? failed.reason || 'io' : plan.conflicts.length ? 'conflict' : '',
                    undone: applied,
                    partial: plan.partial.filter(id => applied.includes(id)),
                    conflicts: plan.conflicts,
                    skipped: plan.skipped
                });
            };
            undoWrites = next;
        }
        return true;
    }
    function markUndone(ids) {
        if (!ids.length)
            return;
        queue = queue.concat([{ undone: ids, at: now() }]);
        flushTimer.restart();
    }
    function undoConversation(conversation) {
        const ids = Journal.conversationEntries(config ? config.documents.changes : null, conversation).map(entry => entry.id);
        return undo(ids, 'conversation:' + conversation);
    }

    // Holds entries for `seconds`; unless keep() is called they roll back by themselves.
    function hold(ids, seconds) {
        const next = Object.assign({}, held);
        const deadline = now() + Math.max(5, Math.min(60, seconds || 15)) * 1000;
        for (const id of ids)
            next[id] = deadline;
        held = next;
        holdTimer.restart();
    }
    function keep(ids) {
        const next = Object.assign({}, held);
        for (const id of ids)
            delete next[id];
        held = next;
    }
    function secondsLeft(id) {
        return held[id] ? Math.max(0, Math.ceil((held[id] - now()) / 1000)) : 0;
    }
    property Timer holdTimer: Timer {
        id: holdTimer
        interval: 250
        repeat: true
        running: Object.keys(root.held).length > 0
        onTriggered: {
            const due = Object.keys(root.held).filter(id => root.held[id] <= root.now());
            if (!due.length || root.undoPending)
                return;
            root.keep(due);
            root.undo(due, 'timeout');
        }
    }
}
