import QtQuick
import QtQml
import Quickshell.Io
import "../logic/catalog.mjs" as Rules
import "../logic/change-journal.mjs" as Journal

// Page-owned: opening the page is the only refresh trigger. No timer or startup work.
QtObject {
    id: root
    required property var services
    property bool active: false
    readonly property bool locked: !services || services.preview || services.safeMode
    property var entries: []
    property var installed: []
    property bool loading: false
    property bool busy: false
    property bool offline: false
    property string problem: ""
    property var requests: []
    property var undoLook: null
    property var undoAfter: null
    property var undoRevision: null
    property var pendingAfter: null
    property string pendingSave: ""
    property var pendingPrevious: null
    property bool undoing: false
    property bool savingLanguage: false
    readonly property string helper: services && services.config && services.config.helperPath ? String(services.config.helperPath).replace(/[^/]*$/, "pentad_catalog.py") : ""

    function request(payload, done) {
        if (locked || !active || !helper) {
            Qt.callLater(function () {
                done({
                    ok: false,
                    reason: "unavailable"
                });
            });
            return;
        }
        const component = Qt.createComponent("SystemRequest.qml");
        // Keep the request alive long enough to handle SIGTERM and reap Git when this page
        // is destroyed. SystemRequest destroys itself on completion or its bounded deadline.
        const worker = component.status === Component.Ready ? component.createObject(root.services.config, {
            helperPath: helper,
            payload: payload,
            timeout: 420000
        }) : null;
        if (!worker) {
            done({
                ok: false,
                reason: "unavailable"
            });
            return;
        }
        const callback = function (text) {
            root.requests = root.requests.filter(item => item.worker !== worker);
            let reply;
            try {
                reply = JSON.parse(text);
            } catch (_) {
                reply = {
                    ok: false,
                    reason: "io"
                };
            }
            done(reply);
        };
        requests = requests.concat([
            {
                worker: worker,
                callback: callback
            }
        ]);
        worker.finished.connect(callback);
        worker.running = true;
    }
    function loadInstalled() {
        if (!active || locked)
            return;
        request({
            operation: "list"
        }, function (reply) {
            if (reply.ok)
                root.installed = reply.installed;
        });
    }
    function cancelInspection() {
        requests.forEach(function (item) {
            const worker = item.worker;
            if (worker.payload.operation === "inspect" && worker.running)
                worker.signal(15);
        });
    }
    function cancelRequests() {
        requests.forEach(function (item) {
            if (item.worker.running)
                item.worker.signal(15);
        });
    }
    function refresh() {
        if (locked || !active || loading)
            return;
        loading = true;
        request({
            operation: "refresh"
        }, function (reply) {
            root.loading = false;
            if (reply.ok) {
                root.entries = reply.entries;
                root.offline = reply.offline;
            } else {
                root.offline = true;
            }
            root.loadInstalled();
        });
    }
    function inspect(entry, done) {
        if (busy)
            return;
        busy = true;
        problem = "";
        request({
            operation: "inspect",
            entry: entry
        }, function (reply) {
            root.busy = false;
            if (reply.ok && entry.kind === "widget") {
                const permissions = Rules.widgetPermissions(reply.manifest);
                const existing = root.services.plugins && root.services.plugins.catalog[entry.id];
                if (!permissions || reply.manifest.id !== entry.id || (existing && existing.builtin))
                    reply = {
                        ok: false,
                        reason: "invalid-manifest"
                    };
                else
                    reply.lines = permissions;
            }
            if (!reply.ok)
                root.problem = reply.reason || "io";
            done(reply);
        });
    }
    function install(candidate, done) {
        if (busy)
            return;
        busy = true;
        problem = "";
        request({
            operation: "install",
            token: candidate.token,
            kind: candidate.entry.kind,
            consent: candidate.consent,
            hash: candidate.hash || ""
        }, function (reply) {
            root.busy = false;
            if (!reply.ok)
                root.problem = reply.reason || "io";
            if (reply.ok && root.active) {
                root.loadInstalled();
                if (candidate.entry.kind === "widget" && root.services.plugins)
                    root.services.plugins.refreshSources();
                if (candidate.entry.kind === "adapter" && root.services.gameAdapters)
                    root.services.gameAdapters.refresh();
            }
            done(reply);
        });
    }
    function remove(entry, done) {
        if (busy)
            return;
        busy = true;
        request({
            operation: "remove",
            entry: entry
        }, function (reply) {
            root.busy = false;
            root.problem = reply.ok ? "" : reply.reason;
            root.loadInstalled();
            if (reply.ok && root.active && entry.kind === "widget" && root.services.plugins)
                root.services.plugins.refreshSources();
            if (reply.ok && root.active && entry.kind === "adapter" && root.services.gameAdapters)
                root.services.gameAdapters.refresh();
            done(reply);
        });
    }
    function applyTheme(document) {
        if (locked || pendingSave)
            return;
        problem = "";
        const config = services.config;
        const parsed = Rules.themeLook(document, config.documents.theme, Qt.fontFamilies());
        if (!parsed.ok) {
            problem = "invalid-theme";
            return;
        }
        const previous = {};
        Rules.lookKeys.concat(["ownAccent"]).forEach(key => previous[key] = config.documents.theme[key]);
        pendingPrevious = previous;
        pendingAfter = parsed.value;
        undoing = false;
        savingLanguage = false;
        pendingSave = config.save("theme", parsed.value, undefined, {
            source: "settings"
        });
    }
    function undo() {
        if (locked || !undoLook || pendingSave)
            return;
        // An undo of a catalog theme must not clobber any intervening write.
        if (services.config.revisions?.theme !== undoRevision || !Journal.sameValue(services.config.documents.theme, undoAfter)) {
            problem = "conflict";
            return;
        }
        problem = "";
        undoing = true;
        savingLanguage = false;
        pendingSave = services.config.save("theme", Object.assign({}, services.config.documents.theme, undoLook), undoRevision, {
            source: "undo"
        });
    }
    function switchLanguage(code) {
        if (locked || pendingSave)
            return;
        pendingPrevious = null;
        savingLanguage = true;
        pendingSave = services.config.save("interface", Object.assign({}, services.config.documents.interface, {
            language: code
        }));
    }
    property Connections saves: Connections {
        target: root.services ? root.services.config : null
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingSave)
                return;
            root.pendingSave = "";
            if (result.ok && !root.savingLanguage) {
                if (root.undoing) {
                    root.undoLook = null; root.undoAfter = null; root.undoRevision = null;
                } else if (typeof result.revision === "string" && root.services.config.revisions?.theme === result.revision
                        && Journal.sameValue(root.services.config.documents.theme, root.pendingAfter)) {
                    root.undoLook = root.pendingPrevious; root.undoAfter = root.pendingAfter; root.undoRevision = result.revision;
                } else { root.undoLook = null; root.undoAfter = null; root.undoRevision = null; }
            } else if (!result.ok)
                root.problem = result.reason || "io";
            root.pendingPrevious = null;
            root.pendingAfter = null;
        }
    }
    property FileView bundle: FileView {
        path: root.active ? Qt.resolvedUrl("../packages/catalog/v1/index.json") : ""
        printErrors: false
        blockLoading: true
        onLoaded: {
            const parsed = Rules.parseIndex(text());
            if (parsed.ok && !root.entries.length)
                root.entries = parsed.entries;
        }
    }
    onActiveChanged: {
        if (active)
            refresh();
        else
            cancelRequests();
    }
    onLockedChanged: {
        if (locked)
            cancelRequests();
        else if (active)
            refresh();
    }
    Component.onDestruction: requests.forEach(function (item) {
        const worker = item.worker;
        worker.finished.disconnect(item.callback);
        if (worker.running)
            worker.signal(15);
    })
}
