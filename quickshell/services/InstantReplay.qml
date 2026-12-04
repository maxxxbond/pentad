pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../logic/instant-replay.mjs" as Rules

// Instant replay (logic/instant-replay.mjs).
//
// While it is on (Settings → Games, off by default) gpu-screen-recorder keeps the last 15 s to 2 min
// of the focused screen in memory: only while a game is open, or always. save() asks the recorder to
// write that memory to a clip in Videos/Clips; the recorder prints the clip's path and the island
// shows it, ready to play (Desktop.toolFinished('replay', ...)). The recorder is optional: without
// it the hotkey says which program is missing. Nothing runs while the setting is off, in preview or
// in safe mode.
QtObject {
    id: root
    property var config
    property var gameMode
    property var desktop
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var settings: Rules.replaySettings(documentValue)
    readonly property bool enabled: settings.enabled && !preview && !safeMode
    // A game counts while it is open, on screen or waiting in the background.
    readonly property bool gameOpen: !!gameMode && (gameMode.playing === true || (gameMode.games || []).length > 0)
    readonly property bool wanted: enabled && Rules.shouldRecord(settings, gameOpen)
    // Whether the buffer is filling now.
    readonly property bool active: recorder.running && started && !stopping
    property string directory: ""
    property bool available: true
    property bool failed: false
    property bool started: false
    property bool stopping: false
    property bool saving: false
    property double startedAt: 0
    property string lastError: ""
    property string runningKey: ""

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }

    onWantedChanged: { failed = false; Qt.callLater(reconcile); }
    onSettingsChanged: { failed = false; available = true; Qt.callLater(reconcile); }
    Component.onCompleted: Qt.callLater(reconcile)
    Component.onDestruction: if (recorder.running) recorder.signal(2)

    function command() {
        const monitor = Hyprland.focusedMonitor;
        return Rules.replayCommand({ output: monitor ? String(monitor.name) : "", directory: directory,
            seconds: settings.seconds, audio: settings.audio });
    }

    // Brings the recorder in line with the settings: starts it, stops it, or restarts it when the
    // length or the sound changed.
    function reconcile() {
        if (!wanted) {
            stop();
            return;
        }
        if (failed || !available || folderProbe.running || folderMaker.running) return;
        if (!directory) {
            folderProbe.running = true;
            return;
        }
        const next = command();
        if (!next) return;
        const key = JSON.stringify(next);
        if (recorder.running) {
            if (key !== runningKey) stop();
            return;
        }
        runningKey = key;
        started = false;
        stopping = false;
        lastError = "";
        recorder.command = next;
        recorder.running = true;
    }

    function stop() {
        if (!recorder.running || stopping) return;
        stopping = true;
        if (saving) finish({ ok: false, reason: "replay-off", message: "" });
        recorder.signal(2);
    }

    function finish(result) {
        saving = false;
        saveDeadline.stop();
        if (desktop && desktop.toolWorking === "replay") desktop.toolWorking = "";
        if (desktop) desktop.toolFinished("replay", result);
    }

    // The hotkey: writes the buffer to a clip, or says why it cannot.
    function save() {
        if (saving) return false;
        const state = Rules.saveState({ settings: enabled ? settings : null, gameOpen: gameOpen,
            available: available, running: active, failed: failed });
        if (state !== "save") {
            const reasons = { off: "replay-off", waiting: "replay-waiting", missing: "missing-recorder",
                starting: "replay-starting", failed: "replay-failed" };
            finish({ ok: false, reason: reasons[state] || "replay-failed", message: "" });
            return false;
        }
        saving = true;
        if (desktop) desktop.toolWorking = "replay";
        saveDeadline.restart();
        recorder.signal(10);
        return true;
    }

    function failure(message) {
        failed = true;
        Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", root.t("Instant replay stopped"),
            message || root.t("gpu-screen-recorder could not keep the screen.")]);
    }

    property Timer saveDeadline: Timer {
        interval: Rules.SAVE_TIMEOUT_MS
        onTriggered: if (root.saving) root.finish({ ok: false, reason: "timeout", message: "" })
    }

    // The Videos folder (xdg-user-dir), then Clips inside it.
    property Process folderProbe: Process {
        command: ["xdg-user-dir", "VIDEOS"]
        stdout: StdioCollector { id: folderOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const folder = Rules.clipsDirectory(code === 0 ? String(folderOut.text || "") : "", Quickshell.env("HOME") || "");
            if (!folder) return;
            folderMaker.folder = folder;
            folderMaker.command = ["mkdir", "-p", "--", folder];
            folderMaker.running = true;
        }
        onRunningChanged: if (!running && !folderMaker.running && !root.directory && !folderMaker.folder) {
            // xdg-user-dir is missing: fall back to ~/Videos/Clips.
            const folder = Rules.clipsDirectory("", Quickshell.env("HOME") || "");
            if (!folder) return;
            folderMaker.folder = folder;
            folderMaker.command = ["mkdir", "-p", "--", folder];
            folderMaker.running = true;
        }
    }
    property Process folderMaker: Process {
        property string folder: ""
        stderr: StdioCollector {}
        onExited: function(code) {
            if (code === 0) root.directory = folder;
            else root.failure(root.t("Could not create the folder {path}.", { path: folder }));
            Qt.callLater(root.reconcile);
        }
    }

    property Process recorder: Process {
        stdout: SplitParser {
            onRead: function(line) {
                const path = Rules.savedClip(line, root.directory);
                if (!path) return;
                root.finish({ ok: true, reason: "ok", message: "", path: path,
                    seconds: Rules.clipSeconds(root.settings.seconds, root.startedAt, Date.now()) });
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                const text = String(line || "").trim();
                if (text) root.lastError = text.slice(0, 300);
            }
        }
        onStarted: { root.started = true; root.startedAt = Date.now(); }
        onRunningChanged: {
            if (running) return;
            const wasStarted = root.started, wasStopping = root.stopping;
            const uptime = root.startedAt > 0 ? Date.now() - root.startedAt : 0;
            root.started = false;
            root.stopping = false;
            root.startedAt = 0;
            root.runningKey = "";
            if (root.saving) root.finish({ ok: false, reason: "replay-failed", message: "" });
            if (!wasStarted) {
                root.available = false;
                if (root.wanted) Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", root.t("Instant replay needs gpu-screen-recorder"),
                    root.t("Install it to keep the last moments of the screen.")]);
            }
            else if (!wasStopping && root.wanted && uptime < Rules.MIN_UPTIME_MS) root.failure(root.lastError);
            Qt.callLater(root.reconcile);
        }
    }
}
