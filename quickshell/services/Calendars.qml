pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import "../logic/calendars.mjs" as Rules
import "../logic/organizer.mjs" as OrganizerLogic
import "../logic/meetings.mjs" as Meetings

// Calendar subscriptions from calendars.json: ICS links and CalDAV accounts.
//
// tools/pentad_calendar.py fetches every enabled source when the list changes and every 15 minutes,
// for three months back and a year ahead; `sources` hands the organizer one read-only source object
// per calendar. A CalDAV password goes straight to the desktop keyring and is never kept here.
// Reminders: a half-minute check sends a notification for each event about to start, using the
// calendar's own alarms or the default reminder; nothing is sent for moments passed while Pentad was
// not running or the computer slept. Preview mode shows sample events and never reaches the network.
QtObject {
    id: root
    property var config
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var document: config && config.documents && config.documents.calendars ? config.documents.calendars : Rules.defaults
    readonly property bool ready: preview || (!!config && !!config.documentStates && !!config.documentStates.calendars && config.documentStates.calendars.kind === 'ready')
    readonly property var enabledSources: (document.sources || []).filter(item => item.enabled)
    // id → { ok, events, reason, fetchedAt }
    property var results: ({})
    property bool fetching: false
    property string lastError: ''
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_calendar.py') : ''

    function t(source, args) {
        return root.i18n ? root.i18n.text(source, args) : String(source).replace(/\{(\w+)\}/g, (match, key) => args && key in args ? args[key] : match);
    }

    // ---- what the organizer reads ----

    property var listeners: []
    readonly property var sources: enabledSources.map(item => root.sourceObject(item))
    function sourceObject(source) {
        return {
            id: source.id,
            label: source.label,
            color: source.color,
            read: function (range) {
                const result = root.results[source.id];
                if (result && result.ok === false)
                    return Promise.reject(new Error(result.reason));
                return Promise.resolve(Rules.eventsInRange(result ? result.events : [], range));
            },
            subscribe: function (listener) {
                root.listeners = root.listeners.concat([listener]);
                return function () {
                    root.listeners = root.listeners.filter(item => item !== listener);
                };
            }
        };
    }
    function notify() {
        root.listeners.forEach(function (listener) {
            listener();
        });
    }

    // ---- fetching ----

    function request(payload, done) {
        if (root.preview || !root.helperPath) {
            Qt.callLater(() => done({
                    ok: false,
                    reason: root.preview ? 'preview' : 'unavailable'
                }));
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready ? component.createObject(root, {
            helperPath: root.helperPath,
            payload: payload
        }) : null;
        if (!worker) {
            Qt.callLater(() => done({
                    ok: false,
                    reason: 'unavailable'
                }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try {
                result = JSON.parse(reply);
            } catch (error) {}
            done(result && typeof result === 'object' ? result : {
                ok: false,
                reason: 'io'
            });
        });
        worker.running = true;
    }

    property bool fetchAgain: false
    function refresh() {
        if (!root.ready)
            return;
        if (root.preview) {
            root.results = root.sample();
            root.notify();
            return;
        }
        const list = root.enabledSources;
        if (list.length === 0) {
            root.results = {};
            root.notify();
            return;
        }
        if (root.fetching) {
            root.fetchAgain = true;
            return;
        }
        root.fetching = true;
        const window = Rules.fetchWindow(new Date());
        root.request({
            operation: 'fetch',
            start: window.start.toISOString(),
            end: window.end.toISOString(),
            sources: list.map(item => ({
                        id: item.id,
                        kind: item.kind,
                        url: item.url,
                        user: item.user
                    }))
        }, function (reply) {
            const next = {};
            const replies = reply && reply.ok && reply.sources ? reply.sources : {};
            for (const item of root.enabledSources) {
                const result = Rules.sourceResult(replies[item.id] || (reply && reply.ok === false ? reply : null));
                // A failed refresh keeps the events already shown and only reports the problem.
                const earlier = root.results[item.id];
                next[item.id] = result.ok ? Object.assign({
                    fetchedAt: Date.now()
                }, result) : Object.assign({}, earlier && earlier.ok ? earlier : {
                    events: []
                }, {
                    ok: !!(earlier && earlier.ok),
                    reason: result.reason,
                    stale: true
                });
            }
            root.results = next;
            root.fetching = false;
            root.notify();
            if (root.fetchAgain) {
                root.fetchAgain = false;
                root.refresh();
            }
        });
    }
    // Refetch only when what is fetched changes, not for a new colour or name.
    readonly property string fetchKey: JSON.stringify(enabledSources.map(item => [item.id, item.kind, item.url, item.user]))
    onFetchKeyChanged: Qt.callLater(root.refresh)
    onReadyChanged: if (ready)
        Qt.callLater(root.refresh)
    property Timer refreshTimer: Timer {
        interval: Rules.refreshMinutes * 60000
        repeat: true
        running: root.ready && !root.preview && root.enabledSources.length > 0
        onTriggered: root.refresh()
    }

    // The state of one source for Settings: "ok", "fetching", "never" or a failure reason.
    function status(id) {
        const result = root.results[id];
        if (!result)
            return root.fetching ? 'fetching' : 'never';
        if (result.reason)
            return result.reason;
        return 'ok';
    }
    function eventCount(id) {
        const result = root.results[id];
        return result && Array.isArray(result.events) ? result.events.length : 0;
    }

    // ---- editing ----

    function save(document) {
        if (root.preview || !root.config)
            return 'preview';
        return root.config.save('calendars', document);
    }
    // { url, user, password, label } → '' or a reason. The password reaches the keyring before the
    // source is saved, so the first fetch can already sign in.
    function addSource(input, done) {
        const created = Rules.newSource(root.document, input);
        const finish = typeof done === 'function' ? done : function () {};
        if (!created.ok) {
            finish(created.reason);
            return;
        }
        const keep = function () {
            const error = root.save(Rules.withSource(root.document, created.source));
            finish(error === 'preview' ? '' : error || '');
        };
        if (created.source.user && input.password) {
            root.request({
                operation: 'store-secret',
                id: created.source.id,
                value: String(input.password)
            }, function (reply) {
                if (reply && reply.ok)
                    keep();
                else
                    finish('keyring');
            });
        } else {
            keep();
        }
    }
    function removeSource(id) {
        const source = (root.document.sources || []).find(item => item.id === id);
        if (!source)
            return;
        root.save(Rules.withoutSource(root.document, id));
        if (source.user)
            root.request({
                operation: 'clear-secret',
                id: id
            }, function () {});
    }
    function setEnabled(id, enabled) {
        root.save(Rules.withSourceChange(root.document, id, {
            enabled: !!enabled
        }));
    }

    // ---- reminders ----

    // Only committed local events can notify, even if a failed editor still has a draft open.
    readonly property var localEntries: config && config.documents && config.documents.organizer
        ? config.documents.organizer.localEvents || [] : []
    readonly property string reminderDay: OrganizerLogic.dayKey(new Date(root.lastCheck))
    readonly property var localAlarms: Rules.localReminderPlan(root.localEntries, root.reminderDay)
    readonly property var feedMoments: {
        const events = [];
        for (const id in root.results)
            if (Array.isArray(root.results[id].events))
                for (const event of root.results[id].events)
                    events.push(Object.assign({
                        source: id
                    }, event));
        return Rules.reminderMoments(events, root.document.defaultReminder).map(
            moment => Object.assign({}, moment, { key: "feed:" + moment.key }));
    }
    readonly property var moments: root.feedMoments.concat(root.localAlarms.moments)
    // ---- the next meeting (the bar's chip and the island) ----

    // Every fetched event of the enabled sources, with its calendar's colour.
    readonly property var upcomingEvents: {
        const events = [];
        for (const source of root.enabledSources) {
            const result = root.results[source.id];
            if (result && Array.isArray(result.events))
                for (const event of result.events)
                    events.push(Object.assign({ source: source.id, color: source.color }, event));
        }
        return events;
    }
    property real meetingNow: Date.now()
    // Meetings put away from the chip's menu, by Meetings.meetingKey; forgotten with the shell.
    property var dismissedMeetings: []
    readonly property var meeting: {
        const found = Meetings.nextMeeting(root.upcomingEvents, root.meetingNow, root.dismissedMeetings);
        return found ? Object.assign({ color: found.event.color || '' }, found) : null;
    }
    function dismissMeeting(key) {
        if (typeof key === 'string' && key && root.dismissedMeetings.indexOf(key) < 0)
            root.dismissedMeetings = root.dismissedMeetings.concat([key]).slice(-50);
    }
    // Wakes at the next minute or the next phase change; a new interval restarts the timer.
    property Timer meetingTimer: Timer {
        interval: Meetings.nextCheck(root.upcomingEvents, root.meetingNow)
        repeat: true
        running: root.ready && !root.preview && root.upcomingEvents.length > 0
        onRunningChanged: if (running)
            root.meetingNow = Date.now()
        onTriggered: root.meetingNow = Date.now()
    }

    property real lastCheck: Date.now()
    property var fired: ({})
    property Timer reminderTimer: Timer {
        // With only distant local alarms, roll the two-day window once a day rather than polling.
        interval: {
            if (root.moments.length) return 30000;
            const checked = new Date(root.lastCheck);
            return Math.max(1000, new Date(checked.getFullYear(), checked.getMonth(), checked.getDate() + 1).getTime() - root.lastCheck);
        }
        repeat: true
        running: root.ready && !root.preview && !root.safeMode && root.document.reminders === true
            && (root.moments.length > 0 || root.localAlarms.pending)
        onRunningChanged: if (running)
            root.lastCheck = Date.now()
        onTriggered: root.remind()
    }
    function remind() {
        if (!root.ready || root.preview || root.safeMode || root.document.reminders !== true) return;
        const now = Date.now();
        const due = Rules.dueReminders(root.moments, root.lastCheck, now, new Set(Object.keys(root.fired)));
        root.lastCheck = now;
        if (due.length === 0)
            return;
        const fired = Object.assign({}, root.fired);
        for (const moment of due) {
            // The title comes from the calendar: after "--" it is never read as an option.
            fired[moment.key] = moment.start;
            Quickshell.execDetached(['notify-send', '--app-name=' + root.t('Calendar'), '--icon=x-office-calendar', '--', moment.title, Rules.reminderBody(moment, now, root.t)]);
        }
        // Forget reminders for events that ended a day ago.
        for (const key in fired)
            if (fired[key] < now - 86400000)
                delete fired[key];
        root.fired = fired;
    }

    function sample() {
        const now = new Date();
        const day = offset => new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset);
        const key = date => date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
        const at = (offset, hour) => new Date(day(offset).getTime() + hour * 3600000).toISOString();
        const result = {};
        (root.document.sources || []).forEach(function (source, index) {
            result[source.id] = index === 0 ? {
                ok: true,
                fetchedAt: now.getTime(),
                events: [
                    {
                        uid: 'a',
                        title: 'Planning',
                        start: at(0, 10),
                        end: at(0, 11),
                        allDay: false
                    },
                    {
                        uid: 'b',
                        title: 'Review',
                        start: at(2, 15),
                        end: at(2, 16),
                        allDay: false
                    }
                ]
            } : index === 1 ? {
                ok: true,
                fetchedAt: now.getTime(),
                events: [
                    {
                        uid: 'c',
                        title: 'Holiday',
                        start: key(day(4)),
                        end: key(day(5)),
                        allDay: true
                    }
                ]
            } : {
                ok: false,
                reason: 'unauthorized',
                events: []
            };
        });
        return result;
    }
}
