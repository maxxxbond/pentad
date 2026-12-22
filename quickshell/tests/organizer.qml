import QtQuick
import Quickshell
import "../services"
import '../logic/organizer.mjs' as OrganizerLogic

ShellRoot {
    id: root
    property Services services: Services { preview: true; safeMode: true }
    property int phase: 0
    property var checks: []
    property var stableDocument: null
    property string pendingEvent: ""
    property string eventUid: ""
    property var eventReplies: ({})
    property var eventDraft: ({ title: "Lunch", start: "2026-12-21", end: "2026-12-22",
        allDay: true, repeat: "weekly", reminderMinutes: null })
    property QtObject fakeConfig: QtObject {
        property bool preview: false
        property bool failWrites: true
        property int serial: 0
        property int revision: 0
        property var documents: ({ organizer: OrganizerLogic.DEFAULT_ORGANIZER })
        property var revisions: ({ organizer: null })
        property var documentStates: ({ organizer: { kind: 'ready' } })
        signal documentChanged(string name)
        signal commandFinished(string requestId, var result)
        function save(name, value) {
            const id = 'fixture-save-' + (++serial);
            const snapshot = OrganizerLogic.parseOrganizer(value);
            Qt.callLater(function() {
                if (root.fakeConfig.failWrites) {
                    root.fakeConfig.commandFinished(id, { ok: false, reason: 'io' });
                    return;
                }
                root.fakeConfig.documents = { organizer: snapshot };
                root.fakeConfig.revisions = { organizer: 'fixture-' + (++root.fakeConfig.revision) };
                root.fakeConfig.documentChanged(name);
                root.fakeConfig.commandFinished(id, { ok: true });
            });
            return id;
        }
        function reload(name) { return 'fixture-read'; }
    }
    property Organizer organizer: Organizer {
        config: root.fakeConfig
        onCommandFinished: function (id, reply) {
            root.eventReplies = Object.assign({}, root.eventReplies, { [id]: reply });
        }
    }
    function check(name, passed) { checks = checks.concat([{ name: name, passed: passed }]); }
    function finish() {
        console.log('PENTAD_TEST ' + JSON.stringify({
            status: checks.every(function(item) { return item.passed; }) ? 'pass' : 'fail', checks: checks,
        }));
        Qt.quit();
    }

    Timer {
        interval: 30
        running: true
        repeat: true
        onTriggered: {
            if (root.phase === 1) {
                if (root.organizer.saving) return;
                root.check('organizer-save-failure-keeps-unsaved-task',
                    root.organizer.error === 'organizer-save-failed' && root.organizer.dirty
                    && root.organizer.document.tasks.length === 1);
                root.fakeConfig.documentStates = { organizer: { kind: 'ready' }, theme: { kind: 'ready' } };
                root.phase = 2;
                return;
            }
            if (root.phase === 2) {
                root.check('unrelated-config-state-preserves-save-failure', root.organizer.error === 'organizer-save-failed');
                root.fakeConfig.failWrites = false;
                root.organizer.retrySave();
                root.phase = 3;
                return;
            }
            if (root.phase === 3) {
                if (root.organizer.saving) return;
                root.check('explicit-retry-persists-task-and-clears-dirty', !root.organizer.dirty
                    && root.organizer.error === '' && root.fakeConfig.documents.organizer.tasks.length === 1);
                root.fakeConfig.failWrites = true;
                root.organizer.setDone(root.organizer.document.tasks[0].id, true);
                root.phase = 4;
                return;
            }
            if (root.phase === 4) {
                if (root.organizer.saving) return;
                root.fakeConfig.revisions = { organizer: 'external-revision' };
                root.fakeConfig.documentChanged('organizer');
                root.check('external-revision-detects-conflict-without-discarding-local-edit',
                    root.organizer.error === 'organizer-conflict' && root.organizer.persistenceDisabled
                    && root.organizer.document.tasks[0].done);
                root.fakeConfig.failWrites = false;
                root.organizer.retrySave();
                root.phase = 5;
                return;
            }
            if (root.phase === 5) {
                if (root.organizer.saving) return;
                root.check('explicit-conflict-retry-retains-local-edit', !root.organizer.dirty
                    && root.organizer.error === '' && root.fakeConfig.documents.organizer.tasks[0].done);
                root.stableDocument = root.organizer.document;
                root.fakeConfig.documentStates = { organizer: { kind: 'ready' }, theme: { kind: 'ready', revision: 'theme-2' } };
                root.phase = 6;
                return;
            }
            if (root.phase === 6) {
                root.check('unrelated-ready-state-keeps-organizer-model-identity',
                    root.organizer.document === root.stableDocument);
                const today = OrganizerLogic.dayKey(new Date());
                const tomorrow = OrganizerLogic.dayKey(new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate() + 1));
                root.organizer.calendarSources = [
                    { id: 'fixture-ok', label: 'Fixture', color: '#4FA3F7', read: function() {
                        return Promise.resolve([{ id: 'e1', title: 'Event', allDay: true, start: today, end: tomorrow }]);
                    } },
                    { id: 'fixture-broken', label: 'Broken', read: function() { throw new Error('offline'); } },
                    { id: 'fixture-junk', label: 'Junk', read: function() { return 'not a list'; } },
                ];
                root.phase = 7;
                return;
            }
            if (root.phase === 7) {
                root.check('failing-calendar-source-keeps-other-events',
                    root.organizer.events.length === 1 && root.organizer.events[0].color === '#4FA3F7'
                    && root.organizer.events[0].sourceId === 'fixture-ok'
                    && root.organizer.events[0].editable === false && !root.organizer.events[0].localUid
                    && JSON.stringify(root.organizer.sourceErrors) === JSON.stringify(['Broken']));
                root.organizer.setSelectedDay("2026-12-21");
                root.pendingEvent = root.organizer.saveLocalEvent(root.eventDraft);
                root.check("event-not-confirmed-or-published-before-storage", !root.eventReplies[root.pendingEvent]
                    && root.organizer.document.localEvents.length === 0);
                root.organizer.addTask("While the event is saving");
                root.phase = 8;
                return;
            }
            if (root.phase === 8) {
                if (root.organizer.saving || !root.eventReplies[root.pendingEvent]) return;
                const reply = root.eventReplies[root.pendingEvent];
                root.eventUid = reply.uid || "";
                root.check("event-and-concurrent-task-both-persist", reply.ok && !!root.eventUid
                    && root.fakeConfig.documents.organizer.tasks.length === 2
                    && root.fakeConfig.documents.organizer.localEvents[0].uid === root.eventUid);
                root.check("one-editable-series-with-distinct-occurrences", root.organizer.events.filter(e => e.editable).length > 1
                    && root.organizer.events.filter(e => e.editable).every(e => e.localUid === root.eventUid));
                root.fakeConfig.failWrites = true;
                root.pendingEvent = root.organizer.saveLocalEvent(Object.assign({}, root.eventDraft, { uid: root.eventUid, title: "Unsaved" }));
                root.phase = 9;
                return;
            }
            if (root.phase === 9) {
                if (!root.eventReplies[root.pendingEvent]) return;
                root.check("event-write-error-preserves-committed-series", root.eventReplies[root.pendingEvent].reason === "io"
                    && root.organizer.document.localEvents[0].title === "Lunch");
                root.fakeConfig.failWrites = false;
                root.pendingEvent = root.organizer.removeLocalEvent(root.eventUid);
                root.phase = 10;
                return;
            }
            if (root.phase === 10) {
                if (!root.eventReplies[root.pendingEvent]) return;
                root.check("removing-series-keeps-subscriptions-and-tasks", root.eventReplies[root.pendingEvent].ok
                    && root.fakeConfig.documents.organizer.localEvents.length === 0
                    && root.organizer.events.every(e => !e.editable) && root.organizer.document.tasks.length === 2);
                root.finish();
                return;
            }
            const tasks = OrganizerLogic.addTask([], 'Buy milk', 'fixture-task', 123);
            const edited = OrganizerLogic.updateTask(tasks, 'fixture-task', { text: 'Buy bread', done: true });
            root.checks = [
                { name: 'qml-services-load-organizer-config', passed:
                    root.services.config.documents.organizer.schemaVersion === 1
                    && root.services.config.documents.organizer.tasks.length === 0 },
                { name: 'qml-organizer-edit-preserves-original-and-identity', passed:
                    tasks[0].text === 'Buy milk' && !tasks[0].done
                    && edited[0].text === 'Buy bread' && edited[0].done
                    && edited[0].id === 'fixture-task' && edited[0].createdAt === 123 },
            ];
            let activations = 0;
            const countRoute = function() { ++activations; };
            root.organizer.calendarAppRouteRequested.connect(countRoute);
            const occurrence = { id: 'fixture-event', title: 'Review' };
            const day = '2026-12-21';
            root.check('calendar-window-is-lazy', !root.organizer.calendarAppOpen);
            root.check('calendar-route-opens-an-occurrence', root.organizer.openCalendarApp(day, occurrence)
                && root.organizer.calendarAppOpen && root.organizer.calendarAppDay === day
                && root.organizer.calendarAppEvent.id === occurrence.id && !root.organizer.calendarAppDayAgenda);
            root.organizer.openCalendarApp(day, null, true);
            root.check('calendar-overflow-reuses-window-in-day-agenda', activations === 2
                && root.organizer.calendarAppOpen && root.organizer.calendarAppDayAgenda && !root.organizer.calendarAppEvent);
            root.organizer.openCalendarApp(day, null);
            root.check('repeat-launch-refocuses-and-resets-view-intent', activations === 3 && !root.organizer.calendarAppDayAgenda);
            root.check('calendar-invalid-date-preserves-route', !root.organizer.openCalendarApp('2026-02-31', null)
                && root.organizer.calendarAppDay === day && activations === 3);
            root.organizer.closeCalendarApp();
            root.check('calendar-close-releases-window-without-replacing-service', !root.organizer.calendarAppOpen);
            root.organizer.calendarAppRouteRequested.disconnect(countRoute);
            root.check('organizer-is-ready-before-edit', root.organizer.initialized);
            root.organizer.setDraftText('New task');
            root.organizer.addTask(root.organizer.draftText);
            root.phase = 1;
        }
    }
    Timer { interval: 5000; running: true; onTriggered: { root.check('organizer-fixture-completes', false); root.finish(); } }
}
