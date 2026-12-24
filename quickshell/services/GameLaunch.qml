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
// `gamingSet` is everything for games in one install (installStore("set")). Where CachyOS's eac-setup is
// installed, takeAnticheatStep(action) runs the next step of its setup: "setup" in a terminal, "restart" into
// the Easy Anti-Cheat kernel, "firmware" into the firmware settings; the last two restart the computer.
// `art` and `achievements` are what the hub's Games page shows for a game (tools/pentad_game_art.py),
// asked for one game at a time with requestArt(game): the characters of its wide art cut out (by a
// model the person downloads once, installCutouts()) and its Steam achievements from Steam's cache.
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
    readonly property string artPath: helperPath.replace(/pentad_play\.py$/, "pentad_game_art.py")
    readonly property string advicePath: helperPath.replace(/pentad_play\.py$/, "pentad_launch_advice.py")
    // Picture path → { cutout: "/cache/….png" | "", reason: "missing"|"poor"|"failed"|"" }.
    property var art: ({})
    // Steam app id → { total, unlocked, progress: [{ name, value, max }] } or {}.
    property var achievements: ({})
    // How each Steam game starts (tools/pentad_launch_advice.py): appid → { tool, toolDefault, options, rating }.
    property var advice: ({})
    // Whether the cut-out model is downloaded; null while unknown.
    property var cutoutsReady: null
    readonly property bool installingCutouts: cutoutInstaller.running
    property real cutoutProgress: 0
    // Why the last download failed: "network", "failed"; "" after none.
    property string cutoutError: ""
    // What is still to be asked: [{ kind: "cutout"|"achievements", value }].
    property var artQueue: []
    // [] while unknown, else [{ id: "steam"|"heroic"|"lutris", installed, way: "pacman"|"aur"|"flatpak"|"" }].
    property var stores: []
    // null while unknown or where it cannot be installed, else { installed, missing: [package], cachyos }.
    property var gamingSet: null
    // The step that is running ("setup", "restart", "firmware"), "" when none.
    readonly property string anticheatStep: anticheatRunner.running ? anticheatRunner.action : ""
    // Why the last step did not run: "unavailable", "no-terminal", "failed"; "" after none.
    property string anticheatError: ""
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
    // The crash catcher keeps the game's output and exit status through the same launch option.
    readonly property bool diagnostics: documentValue.gameDiagnostics !== false
    // So does the save backup before the first start after an update.
    readonly property bool saveBackups: documentValue.gameSaveBackups !== false
    readonly property bool wanted: Graphics.launchHookWanted(settings) || frameStats || diagnostics || saveBackups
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

    function takeAnticheatStep(action) {
        if (root.preview || root.safeMode || root.helperPath === "" || anticheatRunner.running || ["setup", "restart", "firmware"].indexOf(action) < 0)
            return;
        root.anticheatError = "";
        anticheatRunner.action = action;
        anticheatRunner.command = ["python3", root.anticheatPath, action];
        anticheatRunner.running = true;
    }

    function installEpic() {
        if (root.preview || root.safeMode || root.helperPath === "" || epicInstaller.running)
            return;
        root.epicError = "";
        root.epicProgress = 0;
        epicInstaller.running = true;
    }

    // The art and achievements of the game the hub shows; each is asked once per session.
    function requestArt(game, cutouts) {
        if (root.preview || root.safeMode || root.helperPath === "" || !game)
            return;
        const queue = root.artQueue.slice();
        const hero = typeof game.hero === "string" ? game.hero : "";
        if (cutouts && hero.startsWith("/") && root.art[hero] === undefined && !queue.some(entry => entry.value === hero))
            queue.push({ kind: "cutout", value: hero });
        const match = /^steam-(\d{1,12})$/.exec(String(game.key || ""));
        if (match && root.achievements[match[1]] === undefined && !queue.some(entry => entry.kind === "achievements" && entry.value === match[1]))
            queue.unshift({ kind: "achievements", value: match[1] });
        if (match && root.advice[match[1]] === undefined && !queue.some(entry => entry.kind === "advice" && entry.value === match[1]))
            queue.push({ kind: "advice", value: match[1] });
        root.artQueue = queue;
        root.nextArt();
    }
    function nextArt() {
        if (artReader.running || root.artQueue.length === 0)
            return;
        const entry = root.artQueue[0];
        root.artQueue = root.artQueue.slice(1);
        artReader.entry = entry;
        artReader.command = entry.kind === "advice" ? ["python3", root.advicePath, entry.value] : ["python3", root.artPath, entry.kind, entry.value];
        artReader.running = true;
    }
    function checkCutouts() {
        if (root.preview || root.helperPath === "" || cutoutStatus.running || cutoutInstaller.running)
            return;
        cutoutStatus.running = true;
    }
    function installCutouts() {
        if (root.preview || root.safeMode || root.helperPath === "" || cutoutInstaller.running)
            return;
        root.cutoutError = "";
        root.cutoutProgress = 0;
        cutoutInstaller.running = true;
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
    // Runs while the setup terminal is open, or until the computer restarts; replies { ok, reason? }.
    property Process anticheatRunner: Process {
        property string action: ""
        stdout: StdioCollector {
            id: anticheatStepOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            let reply = null;
            try {
                reply = code === 0 ? JSON.parse(anticheatStepOut.text) : null;
            } catch (error) {
                reply = null;
            }
            root.anticheatError = reply && reply.ok === true ? "" : (reply && typeof reply.reason === "string" ? reply.reason : "failed");
            if (!anticheatReader.running)
                anticheatReader.running = true;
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
                root.gamingSet = found && found.set && Array.isArray(found.set.missing) ? found.set : null;
            } catch (error) {
                root.stores = [];
                root.gamingSet = null;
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

    property Process artReader: Process {
        property var entry: null
        stdout: StdioCollector {
            id: artOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            let reply = null;
            try {
                reply = code === 0 ? JSON.parse(artOut.text) : null;
            } catch (error) {
                reply = null;
            }
            const asked = artReader.entry;
            if (asked && asked.kind === "cutout") {
                const result = reply && typeof reply.cutout === "string" ? { cutout: reply.cutout, reason: String(reply.reason || "") } : { cutout: "", reason: "failed" };
                // A missing model is asked again once it is downloaded.
                root.art = Object.assign({}, root.art, { [asked.value]: result });
            } else if (asked && asked.kind === "advice") {
                root.advice = Object.assign({}, root.advice, { [asked.value]: reply && typeof reply === "object" ? reply : {} });
            } else if (asked) {
                root.achievements = Object.assign({}, root.achievements, { [asked.value]: reply && typeof reply === "object" ? reply : {} });
            }
            Qt.callLater(root.nextArt);
        }
    }
    property Process cutoutStatus: Process {
        command: ["python3", root.artPath, "status"]
        stdout: StdioCollector {
            id: statusOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            try {
                const reply = code === 0 ? JSON.parse(statusOut.text) : null;
                root.cutoutsReady = !!reply && reply.cutouts === true;
            } catch (error) {
                root.cutoutsReady = false;
            }
        }
    }
    property Process cutoutInstaller: Process {
        property string outcome: ""
        command: ["python3", root.artPath, "setup"]
        onStarted: outcome = ""
        stdout: SplitParser {
            onRead: function (line) {
                let step = null;
                try {
                    step = JSON.parse(line);
                } catch (error) {
                    return;
                }
                if (!step)
                    return;
                if (typeof step.progress === "number")
                    root.cutoutProgress = Math.max(0, Math.min(1, step.progress));
                if (step.done === true)
                    cutoutInstaller.outcome = "done";
                else if (step.done === false)
                    cutoutInstaller.outcome = typeof step.error === "string" ? step.error : "failed";
            }
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            root.cutoutError = code === 0 && outcome === "done" ? "" : (outcome && outcome !== "done" ? outcome : "failed");
            root.cutoutsReady = root.cutoutError === "";
            // Pictures that waited for the model are cut out the next time the hub shows them.
            if (root.cutoutsReady) {
                const kept = {};
                for (const path in root.art)
                    if (root.art[path].reason !== "missing")
                        kept[path] = root.art[path];
                root.art = kept;
            }
        }
    }
}
