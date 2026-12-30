pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import "../logic/modes.mjs" as Model
import "../logic/layout-presets.mjs" as Presets
import "../logic/spotlight-apps.mjs" as Apps

// Every desktop write has a durable before/after journal (logic/modes.mjs). Config supplies
// atomic writes, revisions and 0600 state files. A conflict leaves the journal for recovery.
QtObject {
    id: root
    required property var config
    required property var wallpaper
    required property var notifications
    required property var plugins
    required property var compositor
    property var i18n: null
    property bool preview: false
    property bool safeMode: false
    readonly property var document: config.documents.modes || Model.defaults
    readonly property var items: document.items
    readonly property var state: config.documents['mode-state'] || Model.idleState()
    readonly property string activeId: state.activeId
    readonly property var activeMode: items.find(item => item.id === activeId) || null
    readonly property string activeName: activeMode ? nameOf(activeMode) : activeId
    readonly property var requiredDocuments: ['modes', 'mode-state', 'wallpaper', 'layout']
    readonly property bool loadingDocuments: requiredDocuments.some(name => config.documentStates[name]?.kind === 'loading')
    readonly property bool ready: config.settled && notifications.restoreComplete
        && requiredDocuments.every(name => config.documentStates[name]?.kind === 'ready')
    readonly property bool allowed: !preview && !safeMode && !config.preview
    readonly property bool writable: allowed && ready
    readonly property bool busy: pendingId !== '' || preparing || nativeBusy || waitingDnd || waitingForDocuments
    readonly property bool recovering: !!state.pending
    readonly property var layouts: Presets.allPresets(config.documents.layout.presets)
    // Read installed entries only when the editor or an explicit switch needs them.
    property bool editing: false
    readonly property var applications: editing ? installed([]) : []
    property string pendingId: ''
    property string pendingKind: ''
    property bool preparing: false
    property bool nativeBusy: false
    property bool waitingDnd: false
    property bool waitingForDocuments: false
    property bool startupChecked: false
    property string lastError: ''
    property var skipped: []
    property var launchPending: []
    property var queuedDnd: null
    property var workers: []
    property var runState: null
    signal commandFinished(bool ok)
    onCommandFinished: ok => {
        if (!ok || skipped.length) notifications.reportModeProblem(lastError || skippedText());
        Qt.callLater(root.drainDnd);
    }

    function t(source, args) { return i18n ? i18n.text(source, args) : source; }
    function nameOf(mode) {
        const defaults = { work: 'Work', play: 'Play', study: 'Study' };
        return defaults[mode.id] === mode.name ? t(mode.name, { context: 'mode' }) : mode.name;
    }
    function current() {
        return { wallpaper: config.documents.wallpaper, layout: config.documents.layout.widgets,
            dnd: { saved: notifications.savedDnd, policy: notifications.modeDnd } };
    }
    function installed(ids) {
        return Apps.indexApplications(DesktopEntries.applications.values, ids.map(id => 'app-' + id));
    }
    function windows() {
        if (!compositor.toplevels || !compositor.toplevels.values) return null;
        return Array.from(compositor.toplevels.values).map(window => {
            const details = window.lastIpcObject || ({});
            return { address: String(window.address || ''), class: details.class || window.appId || '',
                initialClass: details.initialClass || window.appId || '' };
        });
    }
    function request(payload, done) {
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = allowed && component.status === Component.Ready ? component.createObject(root, {
            helperPath: config.helperPath.replace(/[^/]*$/, 'pentad_modes.py'), payload, timeout: 28000 }) : null;
        if (!worker) { Qt.callLater(() => done({ ok: false })); return; }
        workers = workers.concat([worker]);
        worker.finished.connect(reply => {
            root.workers = root.workers.filter(item => item !== worker);
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result || { ok: false });
        });
        worker.running = true;
    }
    function saveState(value, kind) {
        pendingKind = kind;
        pendingId = config.save('mode-state', value);
        if (!pendingId) fail();
    }
    function fail() {
        preparing = false;
        waitingDnd = false;
        waitingForDocuments = false;
        pendingId = '';
        pendingKind = '';
        runState = null;
        launchPending = [];
        lastError = t('Could not finish switching modes. Try again.');
        commandFinished(false);
    }
    function turnOn(id) {
        if (!writable || busy || recovering) return false;
        const name = String(id).toLowerCase();
        const mode = items.find(item => item.id === id)
            || items.find(item => item.name.toLowerCase() === name || nameOf(item).toLowerCase() === name);
        if (!mode) return false;
        if (mode.id === activeId) return true;
        preparing = true;
        lastError = '';
        skipped = [];
        const plan = available => {
            if (!root.writable) { root.fail(); return; }
            const layout = root.config.documents.layout;
            const current = root.current();
            const resources = { wallpaper: available ? Object.assign({}, Model.releasedPart(root.state, 'wallpaper', current.wallpaper),
                { path: mode.wallpaper, outputs: {}, rotate: 'off' }) : null,
                layout: root.layouts.some(item => item.id === mode.layout)
                    ? Presets.applyPreset(Model.releasedPart(root.state, 'layout', current.layout), root.plugins.catalog, mode.layout, layout.presets) : null,
                apps: root.installed(mode.apps), windows: root.windows() };
            const result = Model.planOn(root.state, mode, current, resources);
            root.skipped = result.skipped;
            root.launchPending = result.apps;
            root.preparing = false;
            root.saveState(result.state, 'journal');
        };
        if (mode.wallpaper) request({ operation: 'picture', path: mode.wallpaper }, reply => plan(reply.ok === true));
        else plan(false);
        return true;
    }
    function turnOff() {
        if (!writable || busy || recovering) return false;
        if (!activeId) return true;
        lastError = '';
        skipped = [];
        launchPending = [];
        saveState(Model.planOff(state, current()), 'journal');
        return true;
    }
    function retry() {
        if (!writable || busy) return false;
        lastError = '';
        launchPending = [];
        if (state.pending) { runState = Model.parseState(state); advance(); }
        else syncPolicy();
        return true;
    }
    function syncPolicy() {
        const expected = state.set.dnd;
        notifications.applyModeDnd({ saved: notifications.savedDnd,
            policy: expected && expected.saved !== notifications.savedDnd ? 'leave' : state.policy });
    }
    // No persistent writes are retried on a timer. Startup resumes once; after a failure the
    // user gets Try again. Both a crash before an effect and a crash before its commit are safe.
    function startup() {
        if (startupChecked || !writable) return;
        startupChecked = true;
        syncPolicy();
        if (state.pending) retry();
    }
    onAllowedChanged: {
        if (!allowed) {
            for (const worker of workers) if (worker.running) worker.signal(15);
            launchPending = [];
        }
    }
    onWritableChanged: {
        if (writable) {
            Qt.callLater(root.startup);
            Qt.callLater(root.drainDnd);
        }
    }
    onLoadingDocumentsChanged: if (!loadingDocuments && waitingForDocuments) Qt.callLater(root.advance)
    Component.onCompleted: Qt.callLater(root.startup)

    function advance() {
        // Config re-reads watched documents after its own atomic renames, too.
        // Wait for that read before comparing the journal and the desktop values.
        if (allowed && loadingDocuments && runState?.pending) {
            waitingForDocuments = true;
            return;
        }
        waitingForDocuments = false;
        if (!writable || !runState?.pending) { fail(); return; }
        if (!Model.equal(state, runState)) {
            if (!state.pending) syncPolicy();
            fail();
            return;
        }
        const now = current();
        for (const step of runState.pending.steps) {
            const status = Model.stepStatus(step, now[step.part]);
            if (status === 'changed') {
                if (!skipped.some(item => item.part === step.part && item.value === 'changed'))
                    skipped = skipped.concat([{ part: step.part, value: 'changed' }]);
                continue;
            }
            if (step.part === 'dnd') {
                if (step.before.saved !== step.after.saved && config.documents.notifications.dnd !== step.after.saved) {
                    // A normal history save may still carry the previous switch. Let that
                    // writer finish before asking it to persist this edit; do not race it.
                    if (notifications.saving) { waitingDnd = true; return; }
                    pendingKind = 'dnd';
                    pendingId = notifications.persistModeDnd(step.after.saved);
                    if (!pendingId) fail();
                    return;
                }
                if (status !== 'done') notifications.applyModeDnd(step.after);
                continue;
            }
            if (status === 'done') continue;
            pendingKind = 'effect';
            // Side effects go through the services, never their files. Save only widgets so
            // other layout preferences and saved presets remain untouched.
            pendingId = step.part === 'wallpaper' ? wallpaper.save(step.after)
                : config.save('layout', Object.assign({}, config.documents.layout, { widgets: step.after }));
            if (!pendingId) fail();
            return;
        }
        saveState(Model.finish(runState, current()), 'commit');
    }
    property Connections replies: Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (root.waitingDnd) Qt.callLater(root.resumeDnd);
            if (!root.pendingId || id !== root.pendingId) return;
            const kind = root.pendingKind;
            root.pendingId = '';
            root.pendingKind = '';
            if (!result?.ok) {
                // Reload after an uncertain write (including a lost successful reply). The
                // durable journal remains the authority, and revision checks prevent clobbering.
                root.config.reload('mode-state');
                root.config.reload('layout');
                root.config.reload('wallpaper');
                if (kind === 'dnd') root.config.reload('notifications');
                root.fail();
                return;
            }
            if (kind === 'edit') { root.lastError = ''; Qt.callLater(root.drainDnd); return; }
            if (kind === 'journal') root.runState = Model.parseState(root.state);
            if (kind !== 'commit') { root.advance(); return; }
            root.runState = null;
            const apps = root.launchPending;
            root.launchPending = [];
            // The committed journal claims this activation before launch. Recovery never
            // launches again, so a restart cannot open a second copy.
            if (apps.length) {
                root.nativeBusy = true;
                root.request({ operation: 'launch', apps }, reply => {
                    root.nativeBusy = false;
                    const missed = reply.ok ? reply.skipped || [] : apps;
                    root.skipped = root.skipped.concat(missed.map(value => ({ part: 'apps', value })));
                    root.commandFinished(true);
                });
            } else root.commandFinished(true);
        }
    }
    function resumeDnd() {
        if (!waitingDnd || notifications.saving) return;
        waitingDnd = false;
        advance();
    }
    property Connections manualDnd: Connections {
        target: root.notifications
        function onManualDndRequested(enabled) {
            if (!root.allowed) return;
            root.queuedDnd = enabled;
            if (root.writable && root.recovering && !root.busy) root.retry();
            else root.drainDnd();
        }
    }
    function drainDnd() {
        if (queuedDnd === null || !writable || busy || recovering) return;
        const enabled = queuedDnd;
        queuedDnd = null;
        saveState(Model.planDndEdit(state, current(), enabled), 'journal');
    }
    function save(documentValue) {
        if (!writable || busy || recovering) return false;
        pendingKind = 'edit';
        pendingId = config.save('modes', documentValue);
        return !!pendingId;
    }
    function put(mode, duplicate) {
        try { return save(Model.withMode(document, mode, duplicate === true)); }
        catch (error) { lastError = t('Choose a unique name and up to 12 apps.'); return false; }
    }
    function remove(id) {
        if (id === activeId) return false;
        return save({ schemaVersion: 1, items: items.filter(item => item.id !== id) });
    }
    function skippedText() {
        return skipped.map(item => t('Skipped {part}: {name}', { part: t(({ wallpaper: 'Wallpaper', layout: 'Layout',
            apps: 'Apps', dnd: 'Do not disturb' })[item.part]), name: item.value === 'changed' ? t('Changed by you') : item.value })).join('\n');
    }
    Component.onDestruction: {
        for (const worker of workers) if (worker.running) worker.signal(15);
    }
}
