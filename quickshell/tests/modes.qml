pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import qs.services
import qs.features.settings
import qs.features.system
import qs.theme
import "../logic/config.mjs" as ConfigRules
import "../logic/modes.mjs" as Model

// Run only in the reviewer's isolated headless harness. All writes, pictures, launchers,
// installed entries and windows below are fakes; no user's files or session are accessed.
ShellRoot {
    id: root
    property var checks: []
    property int stage: 0
    property int ticks: 0
    readonly property var original: ({ wallpaper: ConfigRules.defaults.wallpaper,
        layout: ConfigRules.defaults.layout.widgets, dnd: { saved: true, policy: 'leave' } })
    function check(name, passed) { checks.push({ name, passed: passed === true }); }
    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = findNamed(child, name);
            if (found) return found;
        }
        return null;
    }
    function finish() {
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.length && checks.every(item => item.passed) ? 'pass' : 'fail', checks }));
        Qt.quit();
    }
    property Services base: Services { preview: true; safeMode: true }
    property QtObject fakeConfig: QtObject {
        id: store
        property bool preview: false
        property bool settled: true
        property string helperPath: '/fixture/pentad-files.py'
        property var documents: Object.assign({}, ConfigRules.defaults, { notifications: { dnd: true } })
        property var documentStates: ({ modes: { kind: 'ready' }, 'mode-state': { kind: 'ready' },
            wallpaper: { kind: 'ready' }, layout: { kind: 'ready' } })
        property int serial: 0
        property string failNext: ''
        property var writes: []
        signal commandFinished(string id, var result)
        function reload(name) { return ''; }
        function save(name, value) {
            const id = 'fake-' + (++serial);
            writes = writes.concat([name]);
            const failure = failNext === name;
            if (failure) failNext = '';
            Qt.callLater(() => {
                if (!failure) store.documents = Object.assign({}, store.documents, { [name]: JSON.parse(JSON.stringify(value)) });
                store.commandFinished(id, { ok: !failure, reason: failure ? 'conflict' : 'ok' });
            });
            return id;
        }
    }
    property QtObject fakeNotifications: QtObject {
        id: notices
        property bool savedDnd: true
        property string modeDnd: 'leave'
        property bool restoreComplete: true
        property bool saving: false
        signal manualDndRequested(bool enabled)
        function applyModeDnd(value) { savedDnd = value.saved; modeDnd = value.policy; }
        function persistModeDnd(enabled) { return store.save('notifications', { dnd: enabled }); }
        function reportModeProblem(message) {}
    }
    property QtObject fakeWallpaper: QtObject {
        function save(value) { return store.save('wallpaper', value); }
        property string home: '/fixture/home'
    }
    property QtObject fakePlugins: QtObject {
        property var catalog: {
            const entries = {};
            for (const widget of ConfigRules.defaults.layout.widgets) entries[widget.moduleId] = { manifest: {
                id: widget.moduleId, name: widget.moduleId, allowedSlots: [widget.slot, 'center', 'system', 'sidebar-right'],
                pentads: ['left', 'center', 'right', 'right-menu'], defaults: {} } };
            return entries;
        }
    }
    property QtObject fakeCompositor: QtObject { property var toplevels: ({ values: [] }) }
    property Modes runtime: Modes {
        config: store
        notifications: notices
        wallpaper: root.fakeWallpaper
        plugins: root.fakePlugins
        compositor: root.fakeCompositor
        i18n: root.base.i18n
        function installed(ids) { return []; }
        function request(payload, done) { Qt.callLater(() => done({ ok: true, skipped: [] })); }
    }
    property Modes guarded: Modes {
        config: store
        notifications: notices
        wallpaper: root.fakeWallpaper
        plugins: root.fakePlugins
        compositor: root.fakeCompositor
        preview: true
        safeMode: true
    }
    property QtObject viewServices: QtObject {
        property var modes: root.runtime
        property var wallpaper: root.fakeWallpaper
        property QtObject filePicker: QtObject {
            property bool busy: false
            function pick(options) { options.done({ ok: true, uris: ['file:///pictures/study.png'] }); }
        }
        function text(source, args) { return root.base.text(source, args); }
    }
    FloatingWindow {
        visible: true
        color: Theme.tokens.surface
        width: 900
        height: 900
        Flickable {
            id: viewport
            anchors.fill: parent
            contentHeight: content.implicitHeight
            clip: true
            Column {
                id: content
                width: parent.width
                spacing: Metrics.space4
                SettingsModes { id: settings; width: parent.width; services: root.viewServices }
                ModeChoices { width: parent.width; services: root.viewServices }
            }
        }
    }
    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: {
            if (++root.ticks > 90) { root.check('bounded-completion', false); root.finish(); return; }
            if (root.runtime.busy) return;
            switch (root.stage++) {
            case 0:
                root.check('defaults-editable-without-apps', root.runtime.items.length === 3 && root.runtime.writable);
                root.check('preview-safe-mode-no-effects', !root.guarded.turnOn('study') && !root.guarded.turnOff() && store.writes.length === 0);
                root.runtime.turnOn('study');
                break;
            case 1:
                root.check('snapshot-written-before-layout', store.writes[0] === 'mode-state' && store.writes[1] === 'layout');
                root.check('study-on', root.runtime.activeId === 'study' && notices.modeDnd === 'on' && notices.savedDnd);
                root.check('original-snapshot', Model.equal(root.runtime.state.snapshot, root.original));
                root.runtime.turnOn('work');
                break;
            case 2:
                root.check('switch-keeps-original', root.runtime.activeId === 'work' && Model.equal(root.runtime.state.snapshot, root.original));
                store.documents = Object.assign({}, store.documents, { layout: Object.assign({}, store.documents.layout, { widgets: [] }) });
                root.runtime.turnOff();
                break;
            case 3:
                root.check('off-keeps-hand-layout', !root.runtime.activeId && store.documents.layout.widgets.length === 0);
                root.check('off-restores-switch', notices.modeDnd === 'leave' && notices.savedDnd);
                store.documents = Object.assign({}, store.documents, { layout: ConfigRules.defaults.layout });
                store.failNext = 'layout';
                root.runtime.turnOn('study');
                break;
            case 4:
                root.check('failed-effect-keeps-journal', root.runtime.recovering && !!root.runtime.lastError);
                root.runtime.retry();
                break;
            case 5:
                root.check('retry-recovers', root.runtime.activeId === 'study' && !root.runtime.recovering);
                store.failNext = 'notifications';
                notices.manualDndRequested(false);
                break;
            case 6:
                root.check('failed-dnd-save-keeps-overlay', notices.savedDnd && notices.modeDnd === 'on' && !!store.documents['mode-state'].pending);
                root.runtime.retry();
                break;
            case 7:
                root.check('manual-dnd-durable-before-commit', !notices.savedDnd && notices.modeDnd === 'leave'
                    && store.documents.notifications.dnd === false && !root.runtime.state.set.dnd);
                // Simulate a crash after the off journal reached disk, before any effects.
                store.documents = Object.assign({}, store.documents, { 'mode-state': Model.planOff(root.runtime.state, root.runtime.current()) });
                root.runtime.startupChecked = false;
                root.runtime.startup();
                break;
            case 8:
                root.check('restart-resumes-off', !root.runtime.activeId && !root.runtime.recovering);
                root.check('manual-dnd-kept-on-off', !notices.savedDnd && notices.modeDnd === 'leave');
                settings.edited = Object.assign({}, root.runtime.items[0]);
                break;
            case 9:
                const nameField = root.findNamed(viewport, 'settings-mode-name');
                const layoutField = root.findNamed(viewport, 'settings-mode-layout');
                root.check('editor-instantiated-with-saved-name', !!nameField && nameField.text === root.runtime.items[0].name);
                root.check('editor-layout-model', !!layoutField && layoutField.count >= 5);
                root.finish();
                break;
            }
        }
    }
}
