pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/game-graphics.mjs" as Graphics

// Keeps Pentad's launch option in the game launchers (tools/pentad_play.py hook).
//
// FSR upscaling, the frame limit and low latency take effect when a game starts through
// `pentad play -- %command%`, because Gamescope has to start the game; so does MangoHud's hidden log
// of frame times for the summary after a game. While Settings → Games asks for
// any of them the option is added to every game of Steam, Heroic and Lutris; when nothing does, it is
// taken out. A launcher that is open is changed later: the helper reports it as "waiting" and this
// service asks again every minute until it is closed. `launchers` holds the last report for Settings.
// `games` lists the installed games for the per-game profiles (Spotlight's games source), read when
// Settings asks for it with loadGames().
// `epic` is whether Epic's own launcher is installed (tools/pentad_epic.py), so the hub can offer to
// install it (installEpic); `anticheat` is what Easy Anti-Cheat for Linux finds missing on this PC
// (tools/pentad_anticheat.py), so the hub can say why Fortnite would not start. Both are read with
// the games and again after an install. `stores` says which of Steam, Heroic and Lutris are installed
// and how this PC would install the others (tools/pentad_stores.py); installStore(id) opens a terminal
// for it, since pacman needs the person's password, and reads the stores again once it closes.
QtObject {
    id: root

    property var config
    property string helperPath: ""
    readonly property string sourcesPath: helperPath.replace(/pentad_play\.py$/, "pentad_sources.py")
    property var games: []
    readonly property bool loadingGames: gameReader.running
    readonly property string epicPath: helperPath.replace(/pentad_play\.py$/, "pentad_epic.py")
    readonly property string anticheatPath: helperPath.replace(/pentad_play\.py$/, "pentad_anticheat.py")
    readonly property string storesPath: helperPath.replace(/pentad_play\.py$/, "pentad_stores.py")
    // [] while unknown, else [{ id: "steam"|"heroic"|"lutris", installed, way: "pacman"|"aur"|"flatpak"|"" }].
    property var stores: []
    // The store whose install terminal is open, "" when none.
    readonly property string installingStore: storeInstaller.running ? storeInstaller.store : ""
    // Why the last store install could not start: "no-way", "no-terminal", "failed"; "" after none.
    property string storeError: ""
    // null while unknown, else { installed, ours, path }.
    property var epic: null
    // null while unknown, else { ready, guide, checks: [{ id, state, label, detail }] }.
    property var anticheat: null
    readonly property bool installingEpic: epicInstaller.running
    // 0–1 while the download runs, -1 when its size is unknown.
    property real epicProgress: 0
    // Why the last install failed: "network", "size", "not-appimage", "disk", "failed"; "" after none.
    property string epicError: ""
    property var i18n: null
    function text(source, args) {
        return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source;
    }
    property bool settled: true
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var settings: Graphics.graphicsSettings(documentValue)
    // The frame rate in the summary after a game also needs the option, but only where MangoHud is
    // installed; the helper decides that part ("sync").
    readonly property bool frameStats: documentValue.gameFrameStats !== false
    readonly property bool wanted: Graphics.launchHookWanted(settings) || frameStats
    readonly property bool active: !preview && !safeMode && settled && helperPath !== ""
    property var launchers: []
    property string launchOption: ""
    property string reason: ""
    readonly property bool busy: runner.running
    readonly property bool waiting: launchers.some(launcher => launcher.state === "waiting")
    // Whether this session has asked for the option once: taking it out is needed only after that.
    property bool asked: false

    function sync() {
        if (!root.active || (!root.wanted && !root.asked))
            return;
        if (runner.running) {
            runner.again = true;
            return;
        }
        runner.command = ["python3", root.helperPath, "hook", !root.wanted ? "remove" : Graphics.launchHookWanted(root.settings) ? "apply" : "sync"];
        runner.running = true;
        root.asked = true;
    }

    function loadGames() {
        if (root.preview || root.helperPath === "" || gameReader.running)
            return;
        gameReader.running = true;
        if (!epicReader.running && !epicInstaller.running)
            epicReader.running = true;
        if (!anticheatReader.running)
            anticheatReader.running = true;
        if (!storesReader.running && !storeInstaller.running)
            storesReader.running = true;
    }

    function installStore(id) {
        if (root.preview || root.safeMode || root.helperPath === "" || storeInstaller.running)
            return;
        root.storeError = "";
        storeInstaller.store = id;
        storeInstaller.command = ["python3", root.storesPath, "install", id];
        storeInstaller.running = true;
    }

    function installEpic() {
        if (root.preview || root.safeMode || root.helperPath === "" || epicInstaller.running)
            return;
        root.epicError = "";
        root.epicProgress = 0;
        epicInstaller.running = true;
    }

    // A notice when a game that Easy Anti-Cheat guards is started on a PC it would refuse; the game
    // still starts, since the check cannot see everything (the kernel's signature needs root).
    function warnAnticheat(problem) {
        if (!problem || root.preview || root.safeMode)
            return;
        const guide = root.anticheat && typeof root.anticheat.guide === "string" ? root.anticheat.guide : "";
        Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=dialog-warning", "--", problem, root.text("Easy Anti-Cheat closes it at start. Run pentad doctor to see each step.") + (guide ? "\n" + guide : "")]);
    }

    onWantedChanged: debounce.restart()
    onActiveChanged: if (active)
        debounce.restart()
    // At login the launchers are left to start first; the first look waits a little.
    Component.onCompleted: startup.start()

    property Timer startup: Timer {
        interval: 15000
        onTriggered: root.sync()
    }
    property Timer debounce: Timer {
        interval: 1500
        onTriggered: root.sync()
    }
    property Timer retry: Timer {
        interval: 60000
        repeat: true
        running: root.active && root.waiting
        onTriggered: root.sync()
    }
    property Process runner: Process {
        property bool again: false
        stdout: StdioCollector {
            id: out
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            let report = null;
            try {
                report = code === 0 ? JSON.parse(out.text) : null;
            } catch (error) {
                report = null;
            }
            root.launchers = report && Array.isArray(report.launchers) ? report.launchers : [];
            root.launchOption = report && typeof report.command === "string" ? report.command : "";
            root.reason = report && typeof report.reason === "string" ? report.reason : (code === 0 ? "" : "failed");
            if (runner.again) {
                runner.again = false;
                Qt.callLater(root.sync);
            }
        }
    }
    property Process gameReader: Process {
        command: ["python3", root.sourcesPath, "games"]
        stdout: StdioCollector {
            id: gamesOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            let found = [];
            try {
                found = code === 0 ? JSON.parse(gamesOut.text) : [];
            } catch (error) {
                found = [];
            }
            root.games = Array.isArray(found) ? found : [];
        }
    }
    property Process epicReader: Process {
        command: ["python3", root.epicPath, "status"]
        stdout: StdioCollector {
            id: epicOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            try {
                const found = code === 0 ? JSON.parse(epicOut.text) : null;
                root.epic = found && typeof found.installed === "boolean" ? found : null;
            } catch (error) {
                root.epic = null;
            }
        }
    }
    property Process anticheatReader: Process {
        command: ["python3", root.anticheatPath, "--json"]
        stdout: StdioCollector {
            id: anticheatOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            try {
                const found = code === 0 ? JSON.parse(anticheatOut.text) : null;
                root.anticheat = found && Array.isArray(found.checks) ? found : null;
            } catch (error) {
                root.anticheat = null;
            }
        }
    }
    // One JSON line per step (tools/pentad_epic.py install).
    property Process epicInstaller: Process {
        property string outcome: ""
        command: ["python3", root.epicPath, "install"]
        onStarted: outcome = ""
        stdout: SplitParser {
            onRead: function (line) {
                let step = null;
                try {
                    step = JSON.parse(line);
                } catch (error) {
                    return;
                }
                if (!step || typeof step.step !== "string")
                    return;
                if (step.step === "download")
                    root.epicProgress = step.total > 0 ? Math.min(1, step.done / step.total) : -1;
                else if (step.step === "menu")
                    root.epicProgress = 1;
                else if (step.step === "failed")
                    epicInstaller.outcome = typeof step.reason === "string" ? step.reason : "failed";
                else if (step.step === "done")
                    epicInstaller.outcome = "done";
            }
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            root.epicError = code === 0 && outcome === "done" ? "" : (outcome && outcome !== "done" ? outcome : "failed");
            epicReader.running = true;
            if (root.epicError === "")
                Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=applications-games", "--", root.text("Epic Games Launcher is installed"), root.text("Sign in there and install Fortnite or any Epic game.")]);
        }
    }
    property Process storesReader: Process {
        command: ["python3", root.storesPath, "status"]
        stdout: StdioCollector {
            id: storesOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            try {
                const found = code === 0 ? JSON.parse(storesOut.text) : null;
                root.stores = found && Array.isArray(found.stores) ? found.stores : [];
            } catch (error) {
                root.stores = [];
            }
        }
    }
    // Runs while the install terminal is open; replies { ok, reason?, installed } when it closes.
    property Process storeInstaller: Process {
        property string store: ""
        stdout: StdioCollector {
            id: storeOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            let reply = null;
            try {
                reply = code === 0 ? JSON.parse(storeOut.text) : null;
            } catch (error) {
                reply = null;
            }
            root.storeError = reply && reply.ok === true ? "" : (reply && typeof reply.reason === "string" ? reply.reason : "failed");
            storesReader.running = true;
            if (reply && reply.installed === true && !gameReader.running)
                gameReader.running = true;
        }
    }
}
