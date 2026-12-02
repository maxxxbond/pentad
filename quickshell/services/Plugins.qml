pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtQml.Models
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import '../logic/plugin-manifest.mjs' as Rules

QtObject {
    id: registry
    property bool safeMode: false
    property var services: null
    property string pluginsRoot: (Quickshell.env('XDG_CONFIG_HOME') || Quickshell.env('HOME') + '/.config') + '/pentad/plugins'
    property var catalog: ({})
    property var errors: ({})
    property var controllers: ({})
    property int revision: 0
    property var builtinEntries: []
    signal changed()
    signal pluginLoadFailed(string id, string message)
    function registerManifest(manifest, baseUrl, builtin) {
        var result = Rules.validateManifest(manifest);
        if (!result.ok) return result;
        if (safeMode && !builtin) return { ok: false, errors: ['Safe mode excludes external plugins'] };
        var existing = catalog[manifest.id];
        if (existing && existing.builtin && !builtin) return { ok: false, errors: ['External plugin cannot replace a built-in ID'] };
        if (existing && existing.manifest.controller !== manifest.controller)
            return { ok: false, errors: ['Controller entry changed; restart required'] };
        catalog = Object.assign({}, catalog, { [manifest.id]: { manifest: manifest, baseUrl: baseUrl, builtin: builtin } });
        revision++;
        changeNotice.restart();
        return { ok: true };
    }
    // Manifests load one file at a time; changed() fires once after a burst of them, so the
    // placements are reconciled once at startup instead of once per manifest.
    property Timer changeNotice: Timer {
        interval: 50
        onTriggered: registry.changed()
    }
    function loadText(text, baseUrl, builtin) {
        try {
            var manifest = JSON.parse(text);
            var result = registerManifest(manifest, baseUrl, builtin);
            if (!result.ok) throw new Error(result.errors.join('; '));
            if (Object.prototype.hasOwnProperty.call(errors, baseUrl)) {
                const remaining = Object.assign({}, errors);
                delete remaining[baseUrl];
                errors = remaining;
            }
        } catch (error) {
            errors = Object.assign({}, errors, { [baseUrl]: error.message });
            pluginLoadFailed(baseUrl, error.message);
        }
    }
    function entryFor(id, slot) {
        var entry = catalog[id];
        if (!entry) return null;
        if (!Rules.validateManifest(entry.manifest, { slot: slot }).ok) return null;
        return entry;
    }
    function reconcile(placements) {
        var retained = {};
        placements.forEach(function(placement) {
            if (!placement.enabled) return;
            var entry = entryFor(placement.moduleId, placement.slot);
            if (!entry || !entry.manifest.controller) return;
            var result = Rules.validateSettings(entry.manifest, placement.settings);
            if (!result.ok) return;
            var controller = controllers[placement.instanceId];
            if (controller && controller.moduleId !== placement.moduleId) { controller.destroy(); controller = null; }
            if (!controller) {
                var component = Qt.createComponent('../plugins/PlacementController.qml');
                if (component.status !== Component.Ready) return;
                controller = component.createObject(registry, { instanceId: placement.instanceId, moduleId: placement.moduleId,
                    settings: result.settings, services: services, entry: entry });
            } else controller.settings = result.settings;
            retained[placement.instanceId] = controller;
        });
        Object.keys(controllers).forEach(function(id) { if (!retained[id]) controllers[id].destroy(); });
        controllers = retained;
    }
    // ---- widgets installed from a git link (tools/pentad_widgets.py) ----
    // [{ id, url, ref, path, commit, installedAt }]
    property var sources: []
    property bool sourcesBusy: false
    readonly property string widgetsHelper: services && services.config && services.config.helperPath
        ? services.config.helperPath.replace(/pentad-files\.py$/, 'pentad_widgets.py') : ''
    function sourceRequest(payload, done) {
        const finish = typeof done === 'function' ? done : function() {};
        if (safeMode || !widgetsHelper || (services && services.preview)) {
            Qt.callLater(function() { finish({ ok: false, reason: 'unavailable' }); });
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(registry, { helperPath: widgetsHelper, payload: payload, timeout: 90000 }) : null;
        if (!worker) { Qt.callLater(function() { finish({ ok: false, reason: 'unavailable' }); }); return; }
        worker.finished.connect(function(reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            finish(result && typeof result === 'object' ? result : { ok: false, reason: 'io' });
        });
        worker.running = true;
    }
    function refreshSources() {
        sourceRequest({ operation: 'list' }, function(reply) {
            registry.sources = reply.ok && Array.isArray(reply.widgets) ? reply.widgets : [];
        });
    }
    function inspectSource(url, ref, done) { sourceRequest({ operation: 'inspect', url: url, ref: ref || '' }, done); }
    // A new widget's folder appears in the plugins folder and is discovered right away; a replaced
    // one keeps its loaded QML until the shell restarts.
    function installSource(token, path, replace, done) {
        sourceRequest({ operation: 'install', token: token, path: path, replace: !!replace }, function(reply) {
            refreshSources();
            if (typeof done === 'function') done(reply);
        });
    }
    function updateSource(id, done) {
        sourceRequest({ operation: 'update', id: id }, function(reply) {
            refreshSources();
            if (typeof done === 'function') done(reply);
        });
    }
    // The widget leaves the catalog now; its placements stay in the layout and show nothing.
    function removeSource(id, done) {
        sourceRequest({ operation: 'remove', id: id }, function(reply) {
            if (reply.ok && catalog[id] && !catalog[id].builtin) {
                const next = Object.assign({}, catalog);
                delete next[id];
                catalog = next;
                revision++;
                changeNotice.restart();
            }
            refreshSources();
            if (typeof done === 'function') done(reply);
        });
    }
    property FileView bundled: FileView {
        path: Qt.resolvedUrl('../builtin-registry.json')
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { registry.builtinEntries = JSON.parse(text()); }
            catch (error) { registry.pluginLoadFailed('builtins', error.message); }
        }
    }
    property Variants builtinReaders: Variants {
        model: registry.builtinEntries
        delegate: Component {
            FileView {
                required property var modelData
                path: Qt.resolvedUrl('../' + modelData.path)
                watchChanges: true
                onFileChanged: reload()
                onLoaded: registry.loadText(text(), Qt.resolvedUrl('../' + modelData.path.replace(/[^/]+$/, '')), true)
            }
        }
    }
    property FolderListModel externalFolders: FolderListModel {
        folder: registry.safeMode ? '' : 'file://' + registry.pluginsRoot
        showDirs: true
        showFiles: false
        showDotAndDotDot: false
        showHidden: false
    }
    property Instantiator externalReaders: Instantiator {
        model: registry.safeMode ? null : registry.externalFolders
        delegate: FileView {
            required property url fileUrl
            path: fileUrl + '/manifest.json'
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: registry.loadText(text(), fileUrl + '/', false)
        }
    }
}
