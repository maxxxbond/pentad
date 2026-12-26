import QtQuick
import Quickshell
import qs.services
import qs.features.settings
import qs.features.layout
import "../logic/layout-edit.mjs" as Edit

ShellRoot {
    id: root
    property Config store: Config { preview: false }
    property Shelf shelf: Shelf { config: root.store }
    property var activityStore: null
    property int phase: 0
    property string pendingId: ''
    property string checkpointId: ''
    property var checks: []
    property string originalWidgets: ''
    property string savedWidgets: ''
    // This fixture checks persistence, not widget rendering. These are three identities
    // the default right section orders; the layout-edit scenario exercises the rendered previews.
    readonly property var catalog: ({
        'pentad.focus': { manifest: { name: 'Focus', allowedSlots: ['system'] } },
        'pentad.work': { manifest: { name: 'Work', allowedSlots: ['system'] } },
        'pentad.clock': { manifest: { name: 'Clock', allowedSlots: ['system'] } },
    })
    property LayoutEditSession layoutSession: LayoutEditSession { config: root.store }
    property LayoutEditView layoutEditor: LayoutEditView {
        width: 1280
        height: 800
        visible: false
        active: false
        services: ({
            settings: { layoutEditSession: root.layoutSession },
            plugins: { catalog: root.catalog },
        })
    }
    property AppearanceSettings appearance: AppearanceSettings {
        services: ({ config: root.store })
    }
    Component.onCompleted: {
        const component = Qt.createComponent('services/Activities.qml');
        if (component.status === Component.Ready)
            activityStore = component.createObject(root, { config: store });
    }

    function record(name, passed, detail) {
        checks.push({ name: name, passed: passed, detail: detail || '' });
    }

    function withoutRightOrder(widgets) {
        return JSON.stringify(widgets.map(function(widget) {
            const settings = Object.assign({}, widget.settings);
            delete settings['_order_right'];
            return Object.assign({}, widget, { settings: settings });
        }));
    }

    function finish() {
        var passed = checks.length === 13 && checks.every(function(check) { return check.passed; });
        console.log('PENTAD_TEST ' + JSON.stringify({ status: passed ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
    }

    Connections {
        target: root.store
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingId) return;
            if (root.phase === 1) {
                root.record('initial-read', result.ok && result.revision === null,
                    result.reason || 'Expected an absent document in the disposable config root');
                root.phase = 2;
                root.pendingId = root.store.save('theme', { schemaVersion: 1, accent: '#123456' });
            } else if (root.phase === 2) {
                root.record('save', result.ok, result.reason || '');
                if (!result.ok) { root.finish(); return; }
                root.phase = 3;
                root.pendingId = root.store.checkpoint('theme');
            } else if (root.phase === 3) {
                root.checkpointId = result.checkpointId || '';
                root.record('checkpoint', result.ok && !!root.checkpointId, result.reason || '');
                if (!result.ok) { root.finish(); return; }
                root.phase = 4;
                root.pendingId = root.store.save('theme', { schemaVersion: 1, accent: '#654321' });
            } else if (root.phase === 4) {
                root.record('update-before-restore', result.ok, result.reason || '');
                if (!result.ok) { root.finish(); return; }
                root.phase = 5;
                root.pendingId = root.store.request({
                    operation: 'write', name: 'theme', text: '{}', expectedRevision: 'stale-revision'
                });
            } else if (root.phase === 5) {
                root.record('stale-write-conflict', !result.ok && result.reason === 'conflict', result.reason || '');
                root.phase = 6;
                root.pendingId = root.store.restore('theme', root.checkpointId);
            } else if (root.phase === 6) {
                var recovered = false;
                try {
                    var restored = JSON.parse(result.text);
                    recovered = result.ok && restored.accent === '#123456'
                        && root.store.documents.theme.accent === '#123456';
                } catch (error) {}
                root.record('recovery-read', recovered, recovered ? '' : (result.reason || 'Recovered value did not match checkpoint'));
                root.originalWidgets = root.withoutRightOrder(root.store.documents.layout.widgets);
                root.phase = 7;
                root.layoutEditor.choose('work-main', 'right');
                root.layoutEditor.nudge(-1, false);
                root.pendingId = root.layoutSession.pendingId;
                if (!root.pendingId) {
                    root.record('layout-save', false, 'The layout editor did not submit the move');
                    root.finish();
                }
            } else if (root.phase === 7) {
                root.record('layout-save', result.ok, result.reason || '');
                if (!result.ok) { root.finish(); return; }
                root.phase = 8;
                // Reread through the file helper, not the editor's optimistic draft.
                Qt.callLater(function() { root.pendingId = root.store.reload('layout'); });
            } else if (root.phase === 8) {
                var widgets = root.store.documents.layout.widgets;
                var weather = widgets.find(function(widget) { return widget.instanceId === 'weather-main'; });
                var clock = widgets.find(function(widget) { return widget.instanceId === 'clock-main'; });
                var order = Edit.sectionEntries(widgets, root.catalog, 'right').map(function(widget) { return widget.instanceId; });
                root.record('layout-reorder-preserves-ids-and-settings', result.ok && typeof result.text === 'string'
                    && JSON.stringify(order) === JSON.stringify(['tools-main', 'pinned-tiles-main', 'tray-main', 'status-main', 'work-main', 'focus-main', 'clock-main'])
                    && root.withoutRightOrder(widgets) === root.originalWidgets
                    && !!weather && weather.settings.units === 'celsius' && weather.settings.city === ''
                    && !!clock && clock.settings.defaultDurationSeconds === 1500,
                    result.reason || JSON.stringify(order));
                root.savedWidgets = JSON.stringify(widgets);
                root.record('appearance-form-rejects-invalid-color', !root.appearance.themeEditor.change('accent', 'invalid-color')
                    && !root.appearance.pendingId && root.store.documents.theme.accent === '#123456');
                root.phase = 9;
                root.appearance.themeEditor.change('accent', '#234567');
                root.pendingId = root.appearance.pendingId;
            } else if (root.phase === 9) {
                root.record('appearance-form-persists-confirmed-theme', result.ok
                    && root.store.documents.theme.accent === '#234567'
                    && root.store.documents.theme.fontFamily === 'Geist');
                root.phase = 10;
                Qt.callLater(function() {
                    root.appearance.barEditor.change('showSeconds', true);
                    root.pendingId = root.appearance.pendingId;
                });
            } else if (root.phase === 10) {
                root.record('bar-form-preserves-widget-settings', result.ok
                    && root.store.documents.layout.showSeconds === true
                    && JSON.stringify(root.store.documents.layout.widgets) === root.savedWidgets);
                root.finish();
            }
        }
    }

    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: {
            if (root.phase !== 0 || !root.store.settled) return;
            root.record('one-startup-read-per-document', root.store.serial === 1 && root.store.names.every(function(name) {
                return root.store.generations[name] === 1 && root.store.documentStates[name].kind === 'ready';
            }), JSON.stringify(root.store.generations));
            root.record('missing-state-loads-from-batch', root.shelf.ready && !root.shelf.loadError && !root.shelf.entries.length
                && root.activityStore !== null && root.activityStore.ready && !root.activityStore.loadError && !root.activityStore.activities.length);
            root.phase = 1;
            root.pendingId = root.store.reload('theme');
        }
    }
}
