pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/backup.mjs" as Rules
import "../logic/config.mjs" as ConfigRules

// Moving Pentad to a new computer (tools/pentad_backup.py): `exportAll` saves the settings, the
// wallpapers and the list of apps into one file in the home folder; `choose` asks for such a file
// and reads what it holds; `restore` keeps a copy of the current settings first, copies the
// wallpapers, and saves every document through the config store, parsed (and so migrated) like a
// document read at startup. `installApps` opens a terminal for the apps the file lists. Preview and
// safe mode run nothing.
QtObject {
    id: root
    property var config
    property var filePicker: null
    property bool preview: false
    property bool safeMode: false
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_backup.py') : ''
    readonly property bool active: !preview && !safeMode && helperPath !== ''

    // 'export', 'choose', 'inspect', 'restore' or 'apps' while that runs, else ''.
    property string busy: ''
    property var exported: null
    property string chosenPath: ''
    property var chosen: null
    property var restored: null
    property var appsReply: null
    property string error: ''
    property var waiting: ({})

    function request(payload, timeout, done) {
        if (!root.active) {
            Qt.callLater(() => done({ ok: false, reason: root.preview ? 'preview' : 'safe-mode' }));
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: timeout }) : null;
        if (!worker) {
            Qt.callLater(() => done({ ok: false, reason: 'unavailable' }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === 'object' ? result : { ok: false, reason: 'io' });
        });
        worker.running = true;
    }
    function begin(step) {
        if (root.busy !== '') return false;
        root.busy = step;
        root.error = '';
        return true;
    }

    function exportAll() {
        if (!begin('export')) return;
        root.exported = null;
        // Wallpapers can be large: allow a few minutes to pack them.
        request({ operation: 'export' }, 10 * 60 * 1000, function (reply) {
            root.busy = '';
            if (reply.ok === true) root.exported = reply;
            else root.error = reply.reason || 'io';
        });
    }

    function choose() {
        if (!root.filePicker || !begin('choose')) return;
        root.restored = null;
        root.appsReply = null;
        const started = root.filePicker.pick({ title: 'Choose a Pentad backup', multiple: false,
            filters: ['Pentad backups (*.tar.gz)'],
            done: function (result) {
                root.busy = '';
                if (result.ok && result.uris && result.uris.length) {
                    root.inspect(decodeURIComponent(String(result.uris[0]).replace(/^file:\/\//, '')));
                } else if (!result.ok && !result.cancelled) root.error = 'chooser';
            } });
        if (!started) root.busy = '';
    }

    function inspect(path) {
        if (!begin('inspect')) return;
        root.chosen = null;
        root.chosenPath = '';
        request({ operation: 'inspect', path: path }, 60000, function (reply) {
            root.busy = '';
            if (reply.ok === true) {
                root.chosen = reply;
                root.chosenPath = path;
            } else root.error = reply.reason || 'io';
        });
    }

    function forget() {
        root.chosen = null;
        root.chosenPath = '';
        root.restored = null;
        root.appsReply = null;
    }

    function restore() {
        if (!root.chosen || !begin('restore')) return;
        const path = root.chosenPath;
        const documents = root.chosen.documents;
        request({ operation: 'export', safety: true }, 60000, function (safety) {
            if (safety.ok !== true) {
                root.busy = '';
                root.error = safety.reason || 'io';
                return;
            }
            root.request({ operation: 'restore-wallpapers', path: path }, 10 * 60 * 1000, function (wallpapers) {
                const moved = wallpapers.ok === true ? wallpapers.moved : {};
                const plan = Rules.restorePlan(documents, moved, ConfigRules.parseDocument);
                const ids = {};
                plan.save.forEach(function (entry) {
                    ids[root.config.save(entry.name, entry.value, undefined, { source: 'settings', label: 'Restored from a backup' })] = entry.name;
                });
                root.waiting = ids;
                root.restored = { safety: safety.path, saved: [], failed: [], skipped: plan.skipped.map(entry => entry.name),
                    wallpapers: wallpapers.ok === true ? Object.keys(moved).length : 0,
                    wallpapersFailed: wallpapers.ok === true ? wallpapers.failed.length : 0 };
                if (plan.save.length === 0) root.busy = '';
            });
        });
    }

    property Connections saves: Connections {
        target: root.config
        function onCommandFinished(requestId, result) {
            const name = root.waiting[requestId];
            if (name === undefined) return;
            const next = Object.assign({}, root.waiting);
            delete next[requestId];
            root.waiting = next;
            const done = Object.assign({}, root.restored);
            if (result.ok) done.saved = done.saved.concat([name]);
            else done.failed = done.failed.concat([name]);
            root.restored = done;
            if (Object.keys(next).length === 0) root.busy = '';
        }
    }

    function installApps() {
        if (!root.chosenPath || !begin('apps')) return;
        request({ operation: 'install-apps', path: root.chosenPath }, 120000, function (reply) {
            root.busy = '';
            if (reply.ok === true) root.appsReply = reply;
            else root.error = reply.reason || 'io';
        });
    }
}
