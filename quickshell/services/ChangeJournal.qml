import QtQuick
import "../logic/change-journal.mjs" as Journal
import "../logic/config.mjs" as Rules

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
    readonly property bool undoPending: undoBusy || !!sessionCompletion || queue.length > 0 || !!writeRequest
    property var sessionCompletion: null
    property bool sessionRolling: false
    property string sessionRequest: ''
    property var sessionRun: null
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
            if (requestId === root.sessionRequest) {
                root.sessionRequest = '';
                root.sessionResult(result);
                return;
            }
            if (requestId === root.writeRequest) {
                root.writeRequest = '';
                if (result && result.ok !== true && result.reason === 'conflict' && !root.retried) {
                    root.retried = true;
                    root.queue = root.inFlight.concat(root.queue);
                    root.config.reload('changes');
                } else if (result && result.ok === true) {
                    root.retried = false;
                    root.recorded(root.stagedEntries);
                    if (root.sessionCompletion && root.inFlight.some(item => !!item.undone))
                        root.finishSessionJournal(true);
                } else {
                    root.retried = false;
                    root.recordingFailed(root.inFlight);
                    if (root.sessionCompletion && root.inFlight.some(item => !!item.undone))
                        root.finishSessionJournal(false);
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
        if (!active || !queue.length || writeRequest || sessionRolling)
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
                if (sessionCompletion && rejected.some(item => !!item.undone)) finishSessionJournal(false);
            }
            return;
        }
        let next = config.documents.changes;
        const entries = [];
        inFlight = queue;
        queue = [];
        for (const item of inFlight) {
            if (item.undone) {
                if (item.expected && !item.expected.every(entry =>
                    next.entries?.some(current => Journal.sameValue(current, entry)))) {
                    finishSessionJournal(false);
                    continue;
                }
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

    // No implicit approval: this only projects an exact, bounded snapshot for the
    // confirmation UI. While the journal or a target is loading/saving, fail closed.
    function readyForSession(name) {
        return !!config.documentStates?.[name] && config.documentStates[name].kind === 'ready'
            && !config.writing?.[name] && !!config.revisions && name in config.revisions;
    }
    function sessionPreview(ids, sessionId) {
        if (!active || undoPending || !readyForSession('changes'))
            return { ok: false, reason: 'busy', entries: [], ids: [] };
        const plan = Journal.sessionPlan(config.documents.changes, ids, sessionId, config.documents);
        if (!plan.ok) return plan;
        const names = Array.from(new Set(['changes'].concat(plan.steps.map(step => step.document))));
        const revisions = {}, generations = {};
        for (const name of names) {
            if (!readyForSession(name)) return { ok: false, reason: 'unavailable', entries: [], ids: [] };
            revisions[name] = config.revisions[name];
            generations[name] = config.generations?.[name] || 0;
        }
        // Reject normalization or validation that could change an unrelated key.
        for (const step of plan.steps) {
            const checked = Rules.parseDocument(step.document, JSON.stringify(step.after));
            if (!checked.ok || !Journal.sameValue(checked.value, step.after))
                return { ok: false, reason: 'unavailable', entries: [], ids: [] };
        }
        return {ok: true, reason: '', sessionId, ids: plan.ids, entries: plan.entries,
            revisions, generations};
    }
    function rejectSession(token, reason, ids, conflicts) {
        Qt.callLater(() => root.undoFinished(token || '', {
            ok: false, reason, undone: [], skipped: ids || [], partial: [], conflicts: conflicts || []
        }));
        return false;
    }
    function undoSession(preview, token) {
        if (!preview || preview.ok !== true)
            return rejectSession(token, 'unavailable');
        const fresh = sessionPreview(preview.ids, preview.sessionId);
        if (!fresh.ok || !Journal.sameValue(fresh, preview))
            return rejectSession(token, fresh.reason || 'conflict', preview.ids, fresh.conflicts);
        const plan = Journal.sessionPlan(config.documents.changes, fresh.ids, fresh.sessionId, config.documents);
        const documents = {};
        for (const name of Object.keys(fresh.revisions)) documents[name] = config.documents[name];
        sessionRun = { token: token || '', preview: fresh, steps: plan.steps,
            undone: [], phase: 'read', revisions: Object.assign({}, fresh.revisions),
            generations: Object.assign({}, fresh.generations), documents, waitingSince: 0, journalCheckedFor: -1 };
        undoBusy = true;
        sessionRolling = true;
        // Re-read the on-disk journal before the first change. Config.save does an
        // exact compare-and-swap on each target document before writing it.
        sessionRequest = config.reload('changes');
        return true;
    }
    function sessionResult(result) {
        const run = sessionRun;
        if (!run) return;
        if (run.phase === 'read') {
            if (!result || result.ok !== true || !readyForSession('changes')
                || !Journal.sameValue(config.revisions.changes, run.revisions.changes)
                || !Journal.sameValue(config.documents.changes, run.documents.changes)) {
                finishSession('conflict');
                return;
            }
            run.generations.changes = config.generations?.changes || 0;
            run.journalCheckedFor = run.undone.length;
        } else {
            const step = run.steps[run.undone.length];
            if (!result || result.ok !== true) { finishSession(result?.reason || 'io'); return; }
            // The helper has confirmed the exact write; if a superseding save was
            // observed, stop here but record this completed step, not the next one.
            run.undone.push(step.id);
            run.revisions[step.document] = result.revision;
            run.documents[step.document] = step.after;
            // Atomic-renames notify the file watcher too. It may read this same
            // successful save immediately after commandFinished; allow that read
            // to settle, still requiring the exact expected document and revision.
            run.generations[step.document] = null;
            if (!readyForSession(step.document) || !Journal.sameValue(config.documents[step.document], step.after)
                || !Journal.sameValue(config.revisions[step.document], result.revision)) {
                finishSession('conflict');
                return;
            }
        }
        run.phase = 'write';
        run.waitingSince = now();
        Qt.callLater(root.sessionNext);
    }
    property Timer sessionWait: Timer {
        interval: 25
        onTriggered: root.sessionNext()
    }
    function sessionNext() {
        const run = sessionRun;
        if (!run) return;
        if (!active || queue.some(item => item.meta?.source !== 'undo'
            || item.meta?.label !== 'session:' + run.preview.sessionId)) {
            finishSession('conflict');
            return;
        }
        // Every still-relevant snapshot must match. Do not retry on conflict.
        for (const name of Object.keys(run.revisions)) {
            if (run.generations[name] === null && config.documentStates?.[name]?.kind === 'loading'
                && !config.writing?.[name] && now() - run.waitingSince < 3000) {
                sessionWait.restart();
                return;
            }
            if (!readyForSession(name)
                || run.generations[name] !== null && (config.generations?.[name] || 0) !== run.generations[name]
                || !Journal.sameValue(config.revisions[name], run.revisions[name])
                || !Journal.sameValue(config.documents[name], run.documents[name])) {
                finishSession('conflict');
                return;
            }
            if (run.generations[name] === null) run.generations[name] = config.generations?.[name] || 0;
        }
        if (run.undone.length === run.steps.length) {
            finishSession('');
            return;
        }
        if (run.journalCheckedFor !== run.undone.length) {
            run.phase = 'read';
            sessionRequest = config.reload('changes');
            return;
        }
        const step = run.steps[run.undone.length];
        if (!Journal.sameValue(config.documents[step.document], step.before)) {
            finishSession('conflict');
            return;
        }
        sessionRequest = config.save(step.document, step.after, run.revisions[step.document],
            { source: 'undo', label: 'session:' + run.preview.sessionId });
    }
    function finishSession(reason) {
        const run = sessionRun;
        sessionWait.stop();
        sessionRun = null;
        sessionRolling = false;
        undoBusy = false;
        const result = { ok: !reason, reason, undone: run.undone.slice(), conflicts: [],
            skipped: run.preview.ids.filter(id => !run.undone.includes(id)),
            partial: reason ? run.undone.slice() : [] };
        if (run.undone.length) {
            keep(run.undone);
            sessionCompletion = { token: run.token, result };
            // Mark only entries that still exactly match the confirmed visit.
            queue = queue.concat([{ undone: run.undone.slice(), at: now(), expected:
                run.preview.entries.filter(entry => run.undone.includes(entry.id)) }]);
            flushTimer.restart();
        } else {
            if (queue.length) flushTimer.restart();
            undoFinished(run.token, result);
        }
    }
    function finishSessionJournal(saved) {
        if (!sessionCompletion) return;
        const complete = sessionCompletion;
        sessionCompletion = null;
        const result = Object.assign({}, complete.result);
        if (!saved) {
            result.ok = false;
            result.reason = 'journal-io';
            result.partial = result.undone.slice();
        }
        undoFinished(complete.token, result);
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
