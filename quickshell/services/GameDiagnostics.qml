pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/game-hub.mjs" as Hub
import "../logic/game-diagnostics.mjs" as Rules

// Game diagnostics (logic/game-diagnostics.mjs): why a game crashed or stuttered.
//
//   watching   while a game is open, tools/pentad_game_diag.py samples what loads the computer and
//              the errors the game prints (one process per game, started by the game hub's sync());
//              what the shell itself does meanwhile (a saved clip, a recording) is told to it (note());
//   report     when the game closes (finish()) the helper reads the samples, MangoHud's frame log
//              and the game's own log, and answers with a crash and its likely cause and with every
//              stutter and what was busy then (`reported`). It also writes a text file for a bug
//              report and marks for the replay timeline;
//   cards      a crash, or more than a few stutters, stays on the island until dismissed (`cards`);
//   launches   a game that ended before it ever had a window is noticed through the file the launch
//              option writes when a game exits (`pentad play`).
//
// Nothing runs in preview or safe mode, and nothing leaves the computer.
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool enabled: !preview && !safeMode && Hub.hubSettings(documentValue).diagnostics && helpersDir !== ""
    readonly property string helpersDir: config && config.helperPath ? String(config.helperPath).replace(/\/[^\/]*$/, "") : ""
    readonly property string stateFolder: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/pentad"
    property bool exitFileMade: false

    // What the island shows: logic/game-diagnostics.mjs reportCards.
    property var cards: []
    // A game's report is in: `address` is its window ("" for a launch that never had one).
    signal reported(string address, var report)

    // ---- watching ----

    // Window address → the sampler's Process.
    property var watchers: ({})
    // Sessions seen, newest last, so a launch that had a window is not reported twice: { since, ended }.
    property var tracked: []
    // `games`: [{ address, pid, since, key }] for every open game.
    function sync(games) {
        if (!enabled) return;
        for (const game of Array.isArray(games) ? games : []) {
            if (watchers[game.address]) continue;
            const command = Rules.watchCommand(helpersDir, game.pid, game.since, game.key);
            if (!command) continue;
            const watcher = watcherComponent.createObject(root, { command: command });
            if (!watcher) continue;
            watchers[game.address] = watcher;
            tracked = tracked.concat([{ address: game.address, since: Number(game.since), ended: 0 }]).slice(-20);
            watcher.running = true;
        }
    }
    function watching(address) { return !!watchers[address]; }
    // Tells every sampler what the shell just did (logic/game-diagnostics.mjs EVENTS).
    function note(event) {
        const text = Rules.eventLine(event);
        if (!text) return;
        for (const address of Object.keys(watchers)) {
            const watcher = watchers[address];
            if (watcher && watcher.running) watcher.write(text);
        }
    }
    property Component watcherComponent: Component {
        Process {
            stdinEnabled: true
            stdout: StdioCollector {}
            stderr: StdioCollector {}
        }
    }

    // ---- report ----

    // Reports being made: window address → true. The game hub holds its summary for them.
    property var pending: ({})
    function finish(address, since, key, title) {
        const watcher = watchers[address];
        if (!watcher) return false;
        delete watchers[address];
        // SIGTERM: the sampler writes its last line and ends.
        if (watcher.running) watcher.signal(15);
        watcher.destroy(5000);
        const now = Date.now();
        tracked = tracked.map(session => session.address === address ? Object.assign({}, session, { ended: now }) : session);
        return report(address, since, now, key, title);
    }
    function report(address, since, ended, key, title) {
        const command = enabled ? Rules.reportCommand(helpersDir, since, ended, key, title) : null;
        const reporter = command ? reportComponent.createObject(root, { address: address, title: String(title || ""), command: command }) : null;
        if (!reporter) return false;
        pending = Object.assign({}, pending, { [address]: true });
        reporter.running = true;
        return true;
    }
    property Component reportComponent: Component {
        Process {
            id: reporter
            property string address: ""
            property string title: ""
            property bool done: false
            stdout: StdioCollector { id: reportOut }
            stderr: StdioCollector {}
            onRunningChanged: if (!running && !reporter.done) {
                reporter.done = true;
                const report = Rules.parseReport(String(reportOut.text || ""));
                const next = Object.assign({}, root.pending);
                delete next[reporter.address];
                root.pending = next;
                if (report) root.cards = Rules.withCards(root.cards, Rules.reportCards(report, reporter.title));
                root.reported(reporter.address, report);
                reporter.destroy();
            }
        }
    }

    // ---- cards ----

    function dismiss(card) {
        if (card) cards = Rules.withoutCard(cards, card.kind, card.id);
    }
    // The report as text on the clipboard, for a bug report. The path comes from the helper's own
    // answer and is passed as one argument.
    function copyReport(card) {
        if (!card || !card.reportPath) return false;
        Quickshell.execDetached(["sh", "-c", 'wl-copy < "$1"', "pentad", card.reportPath]);
        copied(card);
        return true;
    }
    signal copied(var card)
    function openReport(card) {
        if (!card || !card.reportPath) return false;
        Quickshell.execDetached(["xdg-open", card.reportPath]);
        return true;
    }

    // ---- launches without a window ----

    property FileView lastExit: FileView {
        path: root.enabled ? root.stateFolder + "/game-exit.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.launchEnded(root.lastExit.text())
        // A file that is not there cannot be watched: an empty one waits for the first game.
        onLoadFailed: if (root.enabled && !root.exitFileMade) {
            root.exitFileMade = true;
            root.lastExit.setText("{}");
        }
    }
    // The file is there from the last game when the shell starts: only what ends from now on counts.
    readonly property double startedAt: Date.now()
    property var endedRun: null
    property Timer launchTimer: Timer {
        // A game whose window just closed ends its launch a moment later; finish() has it by then.
        interval: 3000
        onTriggered: {
            const untracked = Rules.untrackedRun(root.endedRun, root.tracked);
            if (untracked) root.report("", untracked.since, untracked.ended, untracked.key, "");
        }
    }
    function launchEnded(text) {
        const run = Rules.parseRun(text);
        if (!enabled || !run || !(run.ended * 1000 > startedAt)) return;
        endedRun = run;
        launchTimer.restart();
    }

    onEnabledChanged: if (!enabled) stopAll()
    function stopAll() {
        for (const address of Object.keys(watchers)) {
            const watcher = watchers[address];
            if (watcher && watcher.running) watcher.signal(15);
            if (watcher) watcher.destroy(5000);
        }
        watchers = ({});
    }
    Component.onDestruction: stopAll()
}
