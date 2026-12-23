pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtQml.Models
import Quickshell.Io
import "../logic/game-adapters.mjs" as Rules
import "../logic/game-identification.mjs" as Identification

// Game adapters (logic/game-adapters.mjs, tools/pentad_game_adapters.py, packages/game-adapters/v1/README.md).
//
// The list in Settings → Games comes from here, and so do installing from a link, updating (which
// asks again when the permissions grow), going back a version, turning one off and removing it.
// While a game is open, the adapter for it runs: Pentad listens and reads for it and `moment` brings
// each moment it finds to the game hub, which decides about a clip. When the shell starts, every
// enabled adapter's game config is checked once, only for games that are closed.
//
// Nothing runs in preview or safe mode.
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false
    // The open games: [{ key, windowClass }] (GameHub.adapterGames).
    property var openGames: []
    // Whether moments are wanted at all: instant replay on and automatic highlights not off.
    property bool wanted: false

    readonly property bool live: !preview && !safeMode
    readonly property string helper: config && config.helperPath
        ? String(config.helperPath).replace(/[^\/]*$/, "pentad_game_adapters.py") : ""
    // [{ id, name, version, games, enabled, local, url, commit, permissions, problem, previous, setup }]
    property var adapters: []
    property bool loaded: false
    // The adapters running now, by id, and what stopped one (id → reason such as 'port-busy').
    property var running: []
    property var runProblems: ({})
    // The event as JSON text: a JS object through a signal reaches other files as a QVariant.
    signal moment(string event)
    // The numbers each adapter keeps for the game it runs for (adapter id → { items, card }), from the
    // start of the game until it is started again, so the summary after it can still show them.
    property var stats: ({})
    function setStats(id, value) {
        const next = Object.assign({}, stats);
        if (value) next[id] = value;
        else delete next[id];
        stats = next;
    }
    // The stats of the adapter for an open game, or null (logic/game-adapters.mjs statsForGame).
    function statsFor(key, windowClass) {
        return Rules.statsForGame(adapters, stats, key, windowClass);
    }

    function request(payload, done) {
        const finish = typeof done === "function" ? done : function() {};
        if (!live || !helper) {
            Qt.callLater(function() { finish({ ok: false, reason: "unavailable" }); });
            return;
        }
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: helper, payload: payload, timeout: 120000 }) : null;
        if (!worker) {
            Qt.callLater(function() { finish({ ok: false, reason: "unavailable" }); });
            return;
        }
        worker.finished.connect(function(reply) {
            let result = null;
            try {
                result = JSON.parse(reply);
            } catch (error) {
                result = null;
            }
            finish(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }
    function refresh(done) {
        request({ operation: "list" }, function(reply) {
            if (reply.ok && Array.isArray(reply.adapters)) {
                root.adapters = reply.adapters;
                root.loaded = true;
            }
            if (typeof done === "function") done(reply);
        });
    }
    function after(done) {
        return function(reply) {
            root.refresh();
            if (typeof done === "function") done(reply);
        };
    }
    // { ok, token, commit, url, manifest, permissions, hash, installed? }
    function inspect(url, ref, done) { request({ operation: "inspect", url: url, ref: ref || "" }, done); }
    // `hash` is the one of the permissions shown: anything else is refused.
    function install(token, hash, replace, done) { request({ operation: "install", token: token, hash: hash, replace: !!replace }, after(done)); }
    // { changed } or { needsConsent, token, hash, permissions, added, removed } for install() after a yes.
    function update(id, done) { request({ operation: "update", id: id }, after(done)); }
    function rollback(id, done) { request({ operation: "rollback", id: id }, after(done)); }
    function setEnabled(id, enabled, done) { request({ operation: "enable", id: id, enabled: !!enabled }, after(done)); }
    function remove(id, done) { request({ operation: "remove", id: id }, after(done)); }

    // ---- setup at start ----

    property bool checkedOnce: false
    onLoadedChanged: if (loaded && !checkedOnce) {
        checkedOnce = true;
        const open = openGames;
        const queue = adapters.filter(adapter => adapter.enabled && !adapter.problem && !adapter.local
            && !open.some(game => Rules.adapterFits(adapter, game.key, game.windowClass))).map(adapter => adapter.id);
        prepareNext(queue);
    }
    function prepareNext(queue) {
        if (!queue.length) {
            refresh();
            return;
        }
        request({ operation: "prepare", id: queue[0] }, function() { root.prepareNext(queue.slice(1)); });
    }

    // ---- running ----

    onAdaptersChanged: {
        Identification.configureAdapterGames(Rules.windowPrefixes(adapters));
        syncRunning();
    }
    onOpenGamesChanged: syncRunning()
    onWantedChanged: syncRunning()
    onLiveChanged: syncRunning()
    function syncRunning() {
        const next = live && wanted && loaded && helper ? Rules.runningAdapters(adapters, openGames) : [];
        if (JSON.stringify(next) !== JSON.stringify(running)) running = next;
        if (!next.length && Object.keys(runProblems).length) runProblems = ({});
    }
    function setProblem(id, reason) {
        const next = Object.assign({}, runProblems);
        next[id] = reason;
        runProblems = next;
    }
    property Instantiator runners: Instantiator {
        model: root.running
        delegate: QtObject {
            id: runner
            required property var modelData
            property Process process: Process {
                command: ["python3", root.helper, "run", String(runner.modelData)]
                running: true
                stdout: SplitParser {
                    onRead: function(line) {
                        const parsed = Rules.parseRunLine(line);
                        if (!parsed) return;
                        if (parsed.event) root.moment(JSON.stringify(parsed.event));
                        else if (parsed.stats) root.setStats(String(runner.modelData), parsed.stats);
                        else if (parsed.problem) root.setProblem(String(runner.modelData), parsed.problem);
                    }
                }
                stderr: SplitParser {}
            }
            // A new game session starts its numbers again.
            Component.onCompleted: root.setStats(String(modelData), null)
            Component.onDestruction: process.running = false
        }
    }

    Component.onCompleted: if (live) Qt.callLater(refresh)
}
