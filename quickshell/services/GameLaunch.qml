pragma ComponentBehavior: Bound
import QtQuick
import QtQml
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
QtObject {
    id: root

    property var config
    property string helperPath: ""
    readonly property string sourcesPath: helperPath.replace(/pentad_play\.py$/, "pentad_sources.py")
    property var games: []
    readonly property bool loadingGames: gameReader.running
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
}
