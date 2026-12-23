pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtQml.Models
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import '../logic/i18n.mjs' as Languages
import '../logic/plugin-manifest.mjs' as Rules
import '../logic/widget-catalog.mjs' as Catalogs
import '../logic/widget-requires.mjs' as Requires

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
    // Translations external widgets ship with themselves (logic/widget-catalog.mjs): the catalog
    // for the interface language of each widget folder, by the folder's URL.
    property var widgetCatalogs: ({})
    readonly property string language: services && services.i18n ? services.i18n.language : Languages.sourceLanguage
    function setWidgetCatalog(baseUrl, parsed) {
        if (!parsed && !widgetCatalogs[baseUrl]) return;
        const next = Object.assign({}, widgetCatalogs);
        if (parsed) next[baseUrl] = parsed;
        else delete next[baseUrl];
        widgetCatalogs = next;
        const id = Object.keys(catalog).find(key => catalog[key].baseUrl === baseUrl && !catalog[key].builtin);
        if (!id) return;
        const entry = catalog[id];
        catalog = Object.assign({}, catalog, { [id]: Object.assign({}, entry, {
            manifest: Catalogs.localizeManifest(entry.source || entry.manifest, parsed || null), catalog: parsed || null }) });
        revision++;
        changeNotice.restart();
    }
    signal changed()
    signal pluginLoadFailed(string id, string message)
    function registerManifest(manifest, baseUrl, builtin) {
        var result = Rules.validateManifest(manifest);
        if (!result.ok) return result;
        if (safeMode && !builtin) return { ok: false, errors: ['Safe mode excludes external plugins'] };
        const existing = Object.prototype.hasOwnProperty.call(catalog, manifest.id) ? catalog[manifest.id] : null;
        // Index and manifest readers finish independently. Reserve known built-in
        // ids even before their manifest loads; a late built-in always wins.
        if (!builtin && ((existing && existing.builtin) || builtinEntries.some(item => item.id === manifest.id)))
            return { ok: false, errors: ['External plugin cannot replace a built-in ID'] };
        if (existing && existing.builtin === builtin && existing.manifest.controller !== manifest.controller)
            return { ok: false, errors: ['Controller entry changed; restart required'] };
        // `manifest` is what the host shows (an external widget's own catalog already applied);
        // `source` is the file as written.
        const own = builtin ? null : widgetCatalogs[baseUrl] || null;
        const next = Object.assign({}, catalog);
        // One manifest per external folder. Retire its old id only after the
        // replacement passes validation, in the same catalog notification.
        if (!builtin) {
            for (const id of Object.keys(next))
                if (id !== manifest.id && !next[id].builtin && next[id].baseUrl === baseUrl) delete next[id];
        }
        next[manifest.id] = {
            manifest: Catalogs.localizeManifest(manifest, own), source: manifest, baseUrl: baseUrl, builtin: builtin, catalog: own };
        catalog = next;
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
            // The only place a widget author sees why a folder was not accepted: `pentad logs`.
            if (!builtin) console.warn('Widget manifest ' + baseUrl + 'manifest.json: ' + error.message);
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
            var controller = Object.prototype.hasOwnProperty.call(controllers, placement.instanceId) ? controllers[placement.instanceId] : null;
            if (controller && (controller.moduleId !== placement.moduleId || String(controller.entry.baseUrl) !== String(entry.baseUrl)
                    || controller.entry.builtin !== entry.builtin)) controller = null;
            if (!controller) {
                var component = Qt.createComponent('../plugins/PlacementController.qml');
                if (component.status !== Component.Ready) return;
                controller = component.createObject(registry, { instanceId: placement.instanceId, moduleId: placement.moduleId,
                    settings: result.settings, services: services, entry: entry });
            } else controller.settings = result.settings;
            if (controller) retained[placement.instanceId] = controller;
        });
        // Retire each previous object exactly once, including when creating
        // its replacement failed or the same instance id changed owners.
        Object.keys(controllers).forEach(function(id) {
            if (controllers[id] && controllers[id] !== retained[id]) controllers[id].destroy();
        });
        controllers = retained;
    }
    // ---- widgets installed from a git link (tools/pentad_widgets.py) ----
    // [{ id, url, ref, path, commit, installedAt }]
    property var sources: []
    readonly property string widgetsHelper: services && services.config && services.config.helperPath
        ? services.config.helperPath.replace(/pentad-files\.py$/, 'pentad_widgets.py') : ''
    function sourceRequest(payload, done, timeout) {
        const finish = typeof done === 'function' ? done : function() {};
        if (safeMode || !widgetsHelper || (services && services.preview)) {
            Qt.callLater(function() { finish({ ok: false, reason: 'unavailable' }); });
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(registry, { helperPath: widgetsHelper, payload: payload, timeout: timeout || 90000 }) : null;
        if (!worker) { Qt.callLater(function() { finish({ ok: false, reason: 'unavailable' }); }); return; }
        worker.finished.connect(function(reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            finish(result && typeof result === 'object' ? result : { ok: false, reason: 'io' });
        });
        worker.running = true;
    }
    property int sourceRevision: 0
    function refreshSources() {
        const request = ++registry.sourceRevision;
        sourceRequest({ operation: 'list' }, function(reply) {
            if (request !== registry.sourceRevision) return;
            // A timeout isn't a successful empty list. Keep the last known
            // sources until a newer snapshot arrives.
            if (registry.safeMode || (registry.services && registry.services.preview)) registry.sources = [];
            else if (reply.ok && Array.isArray(reply.widgets)) registry.sources = reply.widgets;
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
            if (reply.ok) sources = sources.filter(source => source.id !== id);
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
    // ---- programs widgets need (manifest `requires`, logic/widget-requires.mjs) ----
    // { command: bool } from the last lookup; a command not in it has not been looked up.
    property var commandsPresent: ({})
    property int commandsRevision: 0
    function refreshCommands(done) {
        const names = Requires.commandsToCheck(catalog);
        const request = ++registry.commandsRevision;
        if (!names.length) {
            commandsPresent = {};
            if (typeof done === 'function') Qt.callLater(done);
            return;
        }
        sourceRequest({ operation: 'commands', commands: names }, function(reply) {
            if (request === registry.commandsRevision && reply.ok && reply.present && typeof reply.present === 'object')
                registry.commandsPresent = reply.present;
            if (typeof done === 'function') done();
        });
    }
    // Asks for the password through polkit and runs pacman; only after the user pressed Install.
    function installPackages(packages, done) {
        sourceRequest({ operation: 'install-packages', packages: packages }, function(reply) {
            refreshCommands(function() { if (typeof done === 'function') done(reply); });
        }, 620000);
    }
    property FileView bundled: FileView {
        path: Qt.resolvedUrl('../builtin-registry.json')
        printErrors: false
        // The built-in widgets are part of the installed shell and change only together with it, and
        // every watched file costs one of the user's inotify instances (128 on a stock kernel).
        watchChanges: false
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
                watchChanges: false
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
        delegate: QtObject {
            id: external
            required property url fileUrl
            readonly property string baseUrl: fileUrl + '/'
            property FileView manifestFile: FileView {
                path: external.baseUrl + 'manifest.json'
                watchChanges: true
                printErrors: false
                onFileChanged: reload()
                onLoaded: registry.loadText(text(), external.baseUrl, false)
            }
            // The widget's own translations for the interface language, when it ships them.
            property FileView catalogFile: FileView {
                path: Catalogs.catalogPath(external.baseUrl, registry.language)
                printErrors: false
                onPathChanged: if (path === '') registry.setWidgetCatalog(external.baseUrl, null)
                onLoaded: registry.setWidgetCatalog(external.baseUrl, Languages.parseCatalog(registry.language, text()))
                onLoadFailed: registry.setWidgetCatalog(external.baseUrl, null)
            }
        }
    }
}
