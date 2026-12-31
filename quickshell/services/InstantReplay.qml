pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/instant-replay.mjs" as Rules
import "../logic/game-care.mjs" as Care
import "../logic/sounds.mjs" as Sounds
import "../logic/game-library.mjs" as Library
import "../logic/timeline.mjs" as Timeline

// Game capture (logic/instant-replay.mjs): instant replay, session recordings, game screenshots and
// the captures the game overlay lists.
//
// While replay is on (Settings → Games, off by default) gpu-screen-recorder keeps the last 15 s to
// 20 min of the focused screen, encoded on the graphics card at a constant bitrate: only while a game
// is open, or always. save() writes the buffer to a clip in Videos/Clips, saveLast() a fixed stretch
// of it. toggleRecording() records the whole session: on the replay recorder when it runs (one
// encoder for both), else with a recorder of its own. screenshot() keeps the focused screen with
// grim. Every result reaches the island through Desktop.toolFinished('replay' | 'game-record' |
// 'game-shot', ...). The recorder is optional: without it the keys say which program is missing.
// Nothing runs while replay is off and nothing is recorded, in preview or in safe mode.
//
// After a save, a capture made while a game is open moves into a folder named after the game, the
// folder is kept under its size limit, and the capture can make a sound and land on the clipboard;
// each of those is a setting. With game-only sound the buffer waits for the game's own sound streams
// (pactl) and records those alone; when none show up in time it records everything you hear.
//
// The game hub (services/GameHub.qml) sets the per-game replay length (gameLength), saves automatic
// highlights through saveLast(seconds, label), and, with "Blur notifications in clips", hands back the
// places where popups or a password dialog showed; deliver() blurs those in the saved file first
// (tools/pentad_redact.py).
//
// The replay timeline (logic/timeline.mjs, tools/pentad_timeline.py): placeMark() marks this moment,
// toggleNote() records a short voice note, a screenshot and an adapter's highlight mark themselves,
// and with "Mark loud moments" a shout on the microphone does too. Marks are kept by time; a clip
// reads its own when the editor opens it (marksFor), the game hub's Now tab the ones still in the
// buffer (refreshMoments).
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property var gameMode
    property var desktop
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var baseSettings: Rules.replaySettings(documentValue)
    // A game's own replay length and quality (Settings → Games → Each game, services/GameHub.qml) while
    // it is open. A length of -1 is "Don't record": the buffer stays stopped for that game, and the
    // record key still records it on purpose.
    property int gameLength: 0
    property string gameQuality: ""
    readonly property bool gameSkipped: gameLength < 0 && gameOpen
    readonly property var settings: gameOpen ? Rules.gameSettings(baseSettings, gameLength, gameQuality) : baseSettings
    // Blurs popups and password prompts out of captures (services/GameHub.qml redactionsFor()).
    property var privacy: null
    // services.sounds: a saved capture makes its sound when interface.replaySound says so.
    property var sounds: null
    readonly property string helpersDir: config && config.helperPath ? String(config.helperPath).replace(/\/[^\/]*$/, "") : ""
    // What the recorder can do on this computer (gpu-screen-recorder --info), once at start: a codec the
    // card cannot encode becomes H.264, and game-only sound needs application audio.
    property var recorderInfo: null
    readonly property var encoding: Object.assign({}, settings, {
        codec: Rules.usableCodec(settings.codec, recorderInfo ? recorderInfo.codecs : null)
    })
    readonly property bool live: !preview && !safeMode
    readonly property bool enabled: settings.enabled && live
    // A game counts while it is open, on screen or waiting in the background.
    readonly property bool gameOpen: !!gameMode && (gameMode.playing === true || (gameMode.games || []).length > 0)
    // A recording of its own holds the screen; the buffer waits until it ends.
    readonly property bool wanted: enabled && !gameSkipped && Rules.shouldRecord(settings, gameOpen) && !soloRecorder.running
    // Whether the buffer is filling now.
    readonly property bool active: recorder.running && started && !stopping
    property string directory: ""
    property bool available: true
    property bool failed: false
    property bool started: false
    property bool stopping: false
    property bool saving: false
    property int savingSeconds: 0
    // A save made to be watched at once (the killcam): where to start in it, -1 for a plain save.
    property real savingWatchFrom: -1
    // A stretch chosen on the hub's strip ({ start, end } in ms), cut out of the clip once it is saved
    // (saveRange()), and when that save was asked for: the clip ends there.
    property var savingRange: null
    property double savingAt: 0
    // What an automatic highlight caught ('3k', 'ace'…), for the island; '' for a clip saved by key.
    property string savingLabel: ""
    // The screen the buffer and a recording of its own keep, for the privacy blur.
    property string bufferOutput: ""
    property string soloOutput: ""
    property double startedAt: 0
    property string lastError: ""
    property string runningKey: ""
    // The size of the screen the buffer keeps, for the bitrate and the memory it takes.
    property int screenWidth: 0
    property int screenHeight: 0
    readonly property double bufferBytes: Rules.bufferBytes(encoding, screenWidth, screenHeight)
    readonly property string bufferStorage: Rules.bufferStorage(encoding, screenWidth, screenHeight)

    // A session recording: on the buffer's recorder, or on one of its own.
    readonly property bool recording: bufferRecording || soloRecorder.running
    property bool bufferRecording: false
    property bool recordingStopping: false
    property double recordingSince: 0
    property string soloPath: ""
    // Waiting for the folder before a key can do its work: 'record' or 'screenshot'.
    property string pendingAction: ""
    // The clips folder is the one in the home folder, because the Videos folder could not be used.
    property bool standInFolder: false
    property bool toldStandIn: false
    // The problem told last (Rules.tellsFailure).
    property string toldFailure: ""

    // The game hub (shell/GameOverlayHost.qml), its tab and the capture its editor shows.
    property bool overlayOpen: false
    // When the hub opened over the game: the strip on Now ends there (logic/timeline.mjs stripWindow).
    property double overlayOpenedAt: 0
    onOverlayOpenChanged: if (overlayOpen) overlayOpenedAt = Date.now()
    property string hubTab: "now"
    property string editing: ""
    // The newest captures in the clips folder ({ path, kind, modified, bytes }), newest first.
    property var captures: []
    // Made thumbnails by capture path.
    property var thumbnails: ({})
    readonly property string thumbnailDirectory: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/pentad/clips"
    property var thumbnailQueue: []
    // Clip lengths in seconds by path, for the editor's range when no player can tell (ffprobe).
    property var durations: ({})
    property bool cacheReady: false

    // Game-only sound: the application names of the open games' sound streams.
    property var gameApps: []
    property bool gameAppsSettled: false
    property int gameAppsTries: 0
    readonly property int gameAppsMaxTries: 10
    readonly property bool needsGameApps: settings.audio && settings.audioSource === "game" && gameOpen
        && !(recorderInfo && recorderInfo.appAudio === false)
    onGameOpenChanged: { gameApps = []; gameAppsSettled = false; gameAppsTries = 0; leaveStandIn(); }
    // What the recorder's sound track takes (Rules.soundSource): undefined for everything you hear.
    function audioApps() {
        if (!settings.audio || settings.audioSource !== "game") return undefined;
        if (recorderInfo && recorderInfo.appAudio === false) return undefined;
        if (!gameOpen) return [];
        return gameApps.length ? gameApps : undefined;
    }
    function gamePids() {
        const pids = gameMode && gameMode.pids ? gameMode.pids : ({});
        return Object.keys(pids).map(key => pids[key]);
    }
    // The game a capture belongs to: the one on screen, else the one the island shows.
    function gameTitle() {
        if (!gameMode) return "";
        if (gameMode.playing === true && gameMode.title) return String(gameMode.title);
        return gameMode.pickedGame ? String(gameMode.pickedGame.title || "") : "";
    }

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }

    onWantedChanged: {
        failed = false;
        if (wanted) leaveStandIn();
        Qt.callLater(reconcile);
    }
    onSettingsChanged: { failed = false; available = true; Qt.callLater(reconcile); }
    Component.onCompleted: {
        if (live) infoProbe.running = true;
        Qt.callLater(reconcile);
    }
    Component.onDestruction: {
        if (recorder.running) recorder.signal(Rules.SIGINT);
        if (soloRecorder.running) soloRecorder.signal(Rules.SIGINT);
    }

    function focusedScreen() {
        const monitor = root.compositor.focusedMonitor;
        if (!monitor) return null;
        const details = monitor.lastIpcObject || ({});
        return { name: String(monitor.name || ""), width: Number(monitor.width || details.width || 0),
            height: Number(monitor.height || details.height || 0), scale: Number(monitor.scale || details.scale) || 1 };
    }

    function command() {
        const screen = focusedScreen();
        if (!screen) return null;
        screenWidth = screen.width;
        screenHeight = screen.height;
        return Rules.replayCommand({ output: screen.name, directory: directory, settings: encoding,
            width: screen.width, height: screen.height, apps: audioApps() });
    }

    // The drive with the Videos folder may be back: the next ensureDirectory() looks again, unless
    // something is being recorded into the stand-in.
    function leaveStandIn() {
        if (!standInFolder || recorder.running || recording) return;
        standInFolder = false;
        directory = "";
    }

    // Finds the clips folder once; the action that waited for it runs afterwards.
    function ensureDirectory() {
        if (directory) return true;
        if (!folderProbe.running && !folderMaker.running) folderProbe.running = true;
        return false;
    }

    // Brings the recorder in line with the settings: starts it, stops it, or restarts it when the
    // length, quality or sound changed. A session recording on the buffer is never cut short by a
    // settings change; it is saved first when the buffer has to stop.
    function reconcile() {
        if (!wanted) {
            stop();
            return;
        }
        if (failed || !available) return;
        // The first start waits for what the card can encode.
        if (infoProbe.running) return;
        if (!ensureDirectory()) return;
        if (needsGameApps && !gameAppsSettled) {
            // Until the game's streams are known: a running buffer stays as it is, a new one starts
            // with everything you hear and restarts once (the first seconds of a game are loading).
            if (!appsProbe.running && !appsRetry.running) appsProbe.running = true;
            if (recorder.running) return;
        }
        const next = command();
        if (!next) return;
        const key = JSON.stringify(next);
        if (recorder.running) {
            if (key !== runningKey && !bufferRecording) stop();
            return;
        }
        runningKey = key;
        bufferOutput = focusedScreen() ? focusedScreen().name : "";
        started = false;
        stopping = false;
        lastError = "";
        recorder.audioRoles = Rules.captureAudioRoles(next);
        recorder.command = next;
        recorder.running = true;
    }

    function stop() {
        if (!recorder.running || stopping) return;
        if (bufferRecording) {
            // Saves the recording; the buffer stops once its path arrives (or the deadline passes).
            stopRecording();
            return;
        }
        stopping = true;
        if (saving) finish("replay", { ok: false, reason: "replay-off", message: "" });
        recorder.signal(Rules.SIGINT);
    }

    function finish(kind, result) {
        const watchFrom = kind === "replay" ? savingWatchFrom : -1;
        if (kind === "replay") {
            saving = false;
            savingLabel = "";
            savingWatchFrom = -1;
            savingRange = null;
            saveDeadline.stop();
        }
        if (desktop && desktop.toolWorking === kind) desktop.toolWorking = "";
        if (desktop) desktop.toolFinished(kind, result);
        if (result && result.ok && kind === "game-shot")
            writeMark("shot", "Screenshot", { detail: { path: String(result.path || "") } });
        if (result && result.ok) {
            noteMoment(result);
            afterSave(kind, result.path || "");
            refreshCaptures();
            if (watchFrom >= 0 && result.path) {
                watchCapture(result.path, "now");
                editingFrom = watchFrom;
            }
        }
    }

    // Cuts the clip just saved down to the stretch asked for, then delivers it. A clip that cannot be
    // cut (no ffmpeg) is delivered whole: too long is better than lost.
    function cutAndDeliver(result, title, span, range, savedAt) {
        const length = (range.end - range.start) / 1000;
        const command = Rules.cutCommand(helpersDir ? helpersDir + "/pentad_clip_cut.py" : "", result.path,
            { back: (savedAt - range.start) / 1000, length: length, end: range.end });
        const cutter = command ? cutterComponent.createObject(root, { command: command, result: result, title: title, span: span,
            cutSpan: Object.assign({}, span, { start: range.start, end: range.end }), seconds: length }) : null;
        if (cutter) cutter.running = true;
        else deliver("replay", result, title, span);
    }

    // A saved capture: popups and password prompts that showed while it was recorded are blurred out
    // first (`span`: { output, start, end } in ms), then it moves into its game's folder (when sorted
    // by game), then finish().
    function deliver(kind, result, title, span) {
        const boxes = result && result.ok && span && privacy && typeof privacy.redactionsFor === "function"
            ? privacy.redactionsFor(span.output, span.start, span.end) : [];
        const roles = span && span.audioRoles ? span.audioRoles : [];
        if (boxes.length && helpersDir) {
            const redactor = redactorComponent.createObject(root, { kind: kind, result: result, title: title || "", audioRoles: roles,
                command: ["python3", helpersDir + "/pentad_redact.py", result.path, JSON.stringify(boxes)] });
            if (redactor) {
                redactor.running = true;
                return;
            }
        }
        sortAndFinish(kind, result, title, roles);
    }
    function sortAndFinish(kind, result, title, roles) {
        const place = result && result.ok && settings.perGame ? Rules.sortedPlace(result.path, directory, title) : null;
        if (!place) {
            finishCapture(kind, result, roles);
            return;
        }
        const mover = moverComponent.createObject(root, { kind: kind, result: result, place: place, audioRoles: roles });
        if (mover) mover.running = true;
        else finishCapture(kind, result, roles);
    }

    // Remember roles only after redaction/moving, when the final file identity is stable. This
    // helper never changes the video; failing to store metadata must not fail the recording.
    function finishCapture(kind, result, roles) {
        if (root.live && root.helpersDir && result && result.ok && result.path && roles && roles.length) {
            const writer = roleWriterComponent.createObject(root, { kind: kind, result: result,
                command: ["python3", root.helpersDir + "/pentad_capture_audio_roles.py", result.path].concat(roles) });
            if (writer) {
                writer.running = true;
                return;
            }
        }
        finish(kind, result);
    }

    // What a game adapter caught ('3 kills'), kept by the clip's file name for the mark on its
    // vertical exports (tools/pentad_clip_brand.py).
    function noteMoment(result) {
        if (!root.live || !root.helpersDir || !result.highlight || !result.path)
            return;
        Quickshell.execDetached(["python3", root.helpersDir + "/pentad_clip_brand.py", "note", String(result.path), String(result.highlight)]);
    }

    // The sound, the clipboard and the folder limit, as the settings say.
    function afterSave(kind, path) {
        if (!path) return;
        if (settings.sound && sounds) sounds.play(Sounds.soundForGameCapture(kind), true);
        if (settings.copy && kind !== "game-shot") copyCapture(path);
        if (settings.folderLimit > 0 && directory && !pruner.running) {
            pruner.command = Rules.listCommand(directory);
            pruner.running = true;
        }
    }
    // Put image bytes or a file URI on the clipboard, ready to paste into a chat or file manager.
    // Returning true admits the request; only the job's exit confirms the copy. Automatic
    // copies after a save use the same bounded job without subscribing to its result.
    property var captureCopyJob: null
    function copyCapture(path, done) {
        if (!live || !path) return false;
        if (!captureCopyJob) captureCopyJob = Qt.createComponent("SpotlightCommand.qml");
        if (captureCopyJob.status !== Component.Ready) return false;
        const job = captureCopyJob.createObject(root, { argv: Rules.copyCommand(path) });
        if (!job) return false;
        if (typeof done === "function") job.finished.connect(done);
        job.running = true;
        return true;
    }

    // Turns the replay on from the game hub, as the switch in Settings does.
    function turnOn() {
        if (!live || enabled || !config || typeof config.save !== "function") return false;
        config.save("interface", Object.assign({}, documentValue, { replayBuffer: true }));
        return true;
    }

    // The save key: writes the whole buffer to a clip, or says why it cannot.
    function save() { return saveLast(0, ""); }

    // Writes the last `seconds` of the buffer (one of Rules.SAVE_WINDOWS), or all of it for 0. `label`
    // names an automatic highlight; it saves quietly when the buffer is not ready.
    function saveLast(seconds, label, watchFrom) {
        if (saving) return false;
        if (label && !active) return false;
        const state = gameSkipped && enabled ? "skipped" : Rules.saveState({ settings: enabled ? settings : null, gameOpen: gameOpen,
            available: available, running: active, failed: failed });
        if (state !== "save") {
            const reasons = { off: "replay-off", waiting: "replay-waiting", missing: "missing-recorder",
                starting: "replay-starting", failed: "replay-failed", skipped: "replay-game-off" };
            finish("replay", { ok: false, reason: reasons[state] || "replay-failed", message: "" });
            return false;
        }
        saving = true;
        savingLabel = label || "";
        savingWatchFrom = typeof watchFrom === "number" && watchFrom >= 0 ? watchFrom : -1;
        savingSeconds = seconds > 0 && seconds < settings.seconds ? seconds : 0;
        savingRange = null;
        savingAt = Date.now();
        if (desktop) desktop.toolWorking = "replay";
        saveDeadline.restart();
        recorder.signal(savingSeconds > 0 ? Rules.saveSignal(savingSeconds) : Rules.SIGUSR1);
        return true;
    }

    // Saves one stretch of the buffer, `start` to `end` in ms: the shortest save that reaches back to it,
    // cut to it afterwards.
    function saveRange(start, end) {
        const now = Date.now();
        if (!(end > start)) return false;
        const seconds = Timeline.saveWindowCovering((now - start) / 1000 + 1, settings.seconds);
        if (!saveLast(seconds, "")) return false;
        savingRange = { start: start, end: Math.min(end, now) };
        return true;
    }

    // The record key: starts or stops a recording of the whole game.
    function toggleRecording() {
        if (!live) return false;
        if (recording) return stopRecording();
        if (!available) {
            finish("game-record", { ok: false, reason: "missing-recorder", message: "" });
            return false;
        }
        if (!ensureDirectory()) {
            pendingAction = "record";
            return true;
        }
        if (active) {
            bufferRecording = true;
            recordingStopping = false;
            recordingSince = Date.now();
            recorder.signal(Rules.SIGRTMIN);
            return true;
        }
        const screen = focusedScreen();
        const path = directory + "/" + Rules.stampedName("Recording", new Date(), "mp4");
        const next = screen ? Rules.recordingCommand({ output: screen.name, path: path, settings: encoding,
            width: screen.width, height: screen.height, apps: audioApps() }) : null;
        if (!next) {
            finish("game-record", { ok: false, reason: "no-screen", message: "" });
            return false;
        }
        // The buffer gives the screen to the recording; it starts again when the recording ends.
        if (recorder.running) {
            stopping = true;
            recorder.signal(Rules.SIGINT);
        }
        soloPath = path;
        soloOutput = screen.name;
        lastError = "";
        soloRecorder.audioRoles = Rules.captureAudioRoles(next);
        soloRecorder.command = next;
        soloRecorder.running = true;
        return true;
    }

    function stopRecording() {
        if (bufferRecording) {
            if (recordingStopping) return true;
            recordingStopping = true;
            recordingDeadline.restart();
            recorder.signal(Rules.SIGRTMIN);
            return true;
        }
        if (soloRecorder.running) {
            soloRecorder.signal(Rules.SIGINT);
            return true;
        }
        return false;
    }

    function recordingSaved(path) {
        const since = recordingSince;
        bufferRecording = false;
        recordingStopping = false;
        recordingDeadline.stop();
        recordingSince = 0;
        deliver("game-record", path ? { ok: true, reason: "ok", message: "", path: path }
            : { ok: false, reason: "record-failed", message: "" }, gameTitle(),
            { output: bufferOutput, start: since, end: Date.now(), audioRoles: recorder.audioRoles });
        Qt.callLater(reconcile);
    }

    // The screenshot key: the focused screen as the compositor shows it, into the clips folder.
    function screenshot() {
        if (!live || shooter.running) return false;
        if (!ensureDirectory()) {
            pendingAction = "screenshot";
            return true;
        }
        const screen = focusedScreen();
        const path = directory + "/" + Rules.stampedName("Screenshot", new Date(), "png");
        const next = screen ? Rules.screenshotCommand({ output: screen.name, path: path }) : null;
        if (!next) {
            finish("game-shot", { ok: false, reason: "no-screen", message: "" });
            return false;
        }
        shooter.path = path;
        shooter.command = next;
        shooter.running = true;
        return true;
    }

    // From the overlay: it closes first, so the screenshot shows the game alone.
    function screenshotAfterOverlay() {
        closeOverlay();
        shotDelay.restart();
    }
    property Timer shotDelay: Timer {
        interval: 250
        onTriggered: root.screenshot()
    }

    function runPending() {
        const action = pendingAction;
        pendingAction = "";
        if (action === "record") toggleRecording();
        else if (action === "screenshot") screenshot();
    }

    // ---- the overlay ----

    // Alt+Z: the hub on what runs now.
    function toggleOverlay() {
        if (overlayOpen) closeOverlay();
        else openHub("now");
    }
    // The hub on a tab ('' for logic/game-library.mjs defaultTab).
    function openHub(tab) {
        hubTab = Library.hubTab(tab) || Library.defaultTab(gameOpen);
        openOverlay("");
    }
    // Opens the hub on `tab` with that tab's settings sheet out (a Settings search hit leads here).
    property bool hubSettingsRequested: false
    function openHubSettings(tab) {
        hubTab = Library.hubTab(tab) || 'now';
        hubSettingsRequested = true;
        openOverlay("");
    }
    // Whether the clip opened in the hub starts playing (Watch) or waits paused for trimming.
    property bool editingPlays: false
    // Where a clip opened to be watched starts, in seconds (the killcam's moment before a death).
    property real editingFrom: 0
    onEditingChanged: if (editing && !Rules.isPicture(Rules.captureKind(editing)) && !(durations[editing] > 0) && !prober.running) {
        prober.path = editing;
        prober.command = ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", editing];
        prober.running = true;
    }
    function openOverlay(path) {
        if (!live) return;
        editing = path || "";
        if (editing) hubTab = "replays";
        overlayOpen = true;
        leaveStandIn();
        if (ensureDirectory()) refreshCaptures();
    }
    // The island's way into the editor for a clip it just showed.
    function openEditor(path) {
        editingPlays = false;
        editingReturn = "";
        openOverlay(path);
    }
    // The hub tab to go back to when the clip or picture closes ('' stays on Replays).
    property string editingReturn: ""
    // A clip or a picture shown in the hub, a clip playing from the start (`paused`: waiting at the
    // trim handles instead); `from` is the tab to return to.
    function watchCapture(path, from, paused) {
        editingFrom = 0;
        editingPlays = !paused;
        editingReturn = from || "";
        openOverlay(path);
    }
    // Leaves the clip or picture for the tab it was opened from.
    function closeEditor() {
        editing = "";
        if (editingReturn) hubTab = editingReturn;
        editingReturn = "";
    }
    function closeOverlay() {
        overlayOpen = false;
        editing = "";
        editingReturn = "";
    }

    function refreshCaptures() {
        if (!directory || lister.running) return;
        lister.command = Rules.listCommand(directory);
        lister.running = true;
    }

    function queueThumbnails() {
        const queue = thumbnailQueue.slice();
        for (const capture of captures) {
            if (Rules.isPicture(capture.kind) || thumbnails[capture.path] || queue.some(item => item.path === capture.path)) continue;
            queue.push(capture);
        }
        thumbnailQueue = queue;
        nextThumbnail();
    }
    function nextThumbnail() {
        if (!cacheReady) {
            if (!cacheMaker.running) cacheMaker.running = true;
            return;
        }
        if (thumbnailMaker.running || thumbnailQueue.length === 0) return;
        const capture = thumbnailQueue[0];
        thumbnailMaker.capture = capture;
        thumbnailMaker.target = Rules.thumbnailPath(thumbnailDirectory, capture);
        thumbnailMaker.command = Rules.thumbnailCommand(capture.path, thumbnailMaker.target);
        thumbnailMaker.running = true;
    }
    // A clip's thumbnail is a file in the cache named after the clip (Rules.thumbnailPath), so one made
    // before, by this shell or an earlier one, shows at once. Until this shell has made or found it, the
    // address carries a "#pending" mark; dropping the mark when it is made reloads the picture.
    function thumbnailFor(capture) {
        if (!capture) return "";
        if (Rules.isPicture(capture.kind)) return capture.path;
        const file = Rules.thumbnailPath(thumbnailDirectory, capture);
        if (!file) return "";
        const address = "file://" + file.split("/").map(encodeURIComponent).join("/");
        return thumbnails[capture.path] ? address : address + "#pending";
    }

    function showFolder() {
        if (directory) Quickshell.execDetached(["xdg-open", directory]);
    }
    function openCapture(path) {
        if (path) Quickshell.execDetached(["xdg-open", path]);
    }
    // Moves a capture to the trash (Rules.trashCommand) and lists the folder again; false when it cannot.
    function trashCapture(path) {
        const argv = Rules.trashCommand(path);
        if (!live || !argv.length || trasher.running) return false;
        trasher.path = path;
        trasher.command = argv;
        trasher.running = true;
        return true;
    }
    // The capture selected in the file manager (Rules.revealCommand).
    function revealCapture(path) {
        const argv = Rules.revealCommand(path);
        if (live && argv.length) Quickshell.execDetached(argv);
    }
    // A game from the hub's library (logic/game-library.mjs launchCommand).
    function launchGame(argv) {
        if (live && Array.isArray(argv) && argv.length) Quickshell.execDetached(argv);
    }

    // `asked`: the person pressed a key for what failed, so it is told even when it was told before.
    function failure(message, asked, title) {
        failed = true;
        if (!Rules.tellsFailure(message || "stopped", toldFailure, asked)) return;
        toldFailure = message || "stopped";
        Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", title || root.t("Instant replay stopped"),
            message || root.t("gpu-screen-recorder could not keep the screen.")]);
    }

    property Timer saveDeadline: Timer {
        interval: Rules.saveTimeoutMs(root.savingSeconds || root.settings.seconds)
        onTriggered: if (root.saving) root.finish("replay", { ok: false, reason: "timeout", message: "" })
    }
    property Timer recordingDeadline: Timer {
        interval: Rules.SAVE_TIMEOUT_MS
        onTriggered: if (root.bufferRecording) root.recordingSaved("")
    }

    // The Videos folder (xdg-user-dir), then Clips inside it, else the next folder of
    // Rules.clipsDirectories that can be made.
    property Process folderProbe: Process {
        property bool answered: false
        command: ["xdg-user-dir", "VIDEOS"]
        stdout: StdioCollector { id: folderOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            answered = true;
            folderMaker.begin(code === 0 ? String(folderOut.text || "") : "");
        }
        onRunningChanged: {
            if (running) return;
            // xdg-user-dir is missing: fall back to ~/Videos/Clips.
            if (!answered) folderMaker.begin("");
            answered = false;
        }
    }
    property Process folderMaker: Process {
        property var folders: []
        property int index: 0
        stderr: StdioCollector {}
        function begin(videos) {
            folders = Rules.clipsDirectories(videos, Quickshell.env("HOME") || "");
            index = 0;
            attempt();
        }
        function attempt() {
            if (index >= folders.length) return;
            command = ["mkdir", "-p", "--", folders[index]];
            running = true;
        }
        onExited: function(code) {
            if (code !== 0 && index + 1 < folders.length) {
                index += 1;
                Qt.callLater(attempt);
                return;
            }
            if (code === 0) {
                root.directory = folders[index];
                root.standInFolder = index > 0;
                root.toldFailure = "";
                if (index > 0 && !root.toldStandIn) {
                    root.toldStandIn = true;
                    Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", root.t("Clips go to another folder"),
                        root.t("{missing} cannot be used now, so clips are saved in {path}.", { missing: folders[0], path: folders[index] })]);
                } else if (index === 0) root.toldStandIn = false;
            }
            else {
                root.failure(root.t("Could not create the folder {path}.", { path: folders[0] }), root.pendingAction !== "",
                    root.wanted ? "" : root.t("Clips folder is not available"));
                root.pendingAction = "";
            }
            Qt.callLater(root.reconcile);
            if (code === 0) {
                Qt.callLater(root.runPending);
                if (root.overlayOpen) Qt.callLater(root.refreshCaptures);
            }
        }
    }

    property Process recorder: Process {
        property var audioRoles: []
        stdout: SplitParser {
            onRead: function(line) {
                const path = Rules.savedClip(line, root.directory);
                if (!path) return;
                if (root.bufferRecording && root.recordingStopping && Rules.captureKind(path) === "recording") {
                    root.recordingSaved(path);
                    return;
                }
                if (!root.saving) return;
                const now = Date.now();
                const whole = Rules.clipSeconds(root.settings.seconds, root.startedAt, now);
                const seconds = root.savingSeconds > 0 ? Math.min(root.savingSeconds, whole) : whole;
                const result = { ok: true, reason: "ok", message: "", path: path, seconds: seconds };
                if (root.savingLabel) result.highlight = root.savingLabel;
                // Still "saving" until it has moved, so a second press waits.
                root.saveDeadline.stop();
                const span = { output: root.bufferOutput, start: now - seconds * 1000, end: now, audioRoles: root.recorder.audioRoles };
                if (root.savingRange) root.cutAndDeliver(result, root.gameTitle(), span, root.savingRange, root.savingAt);
                else root.deliver("replay", result, root.gameTitle(), span);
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
            if (root.saving) root.finish("replay", { ok: false, reason: "replay-failed", message: "" });
            if (root.bufferRecording) root.recordingSaved("");
            if (!wasStarted) {
                root.available = false;
                if (root.wanted) Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", root.t("Instant replay needs gpu-screen-recorder"),
                    root.t("Install it to keep the last moments of the screen.")]);
            }
            else if (!wasStopping && root.wanted && uptime < Rules.MIN_UPTIME_MS) root.failure(root.lastError);
            else if (uptime >= Rules.MIN_UPTIME_MS) root.toldFailure = "";
            Qt.callLater(root.reconcile);
        }
    }

    // A session recording while no buffer runs.
    property Process soloRecorder: Process {
        property bool began: false
        property var audioRoles: []
        property double since: 0
        stdout: SplitParser {}
        stderr: SplitParser {
            onRead: function(line) {
                const text = String(line || "").trim();
                if (text) root.lastError = text.slice(0, 300);
            }
        }
        onStarted: { began = true; since = Date.now(); root.recordingSince = since; }
        onExited: function(code, status) { complete(began && code === 0 && status === 0); }
        onRunningChanged: if (!running && !began && root.soloPath) complete(false)
        function complete(ok) {
            if (!root.soloPath) return;
            const path = root.soloPath;
            root.soloPath = "";
            const span = { output: root.soloOutput, start: since, end: Date.now(), audioRoles: audioRoles };
            if (!began) root.available = false;
            began = false;
            since = 0;
            root.recordingSince = 0;
            root.deliver("game-record", ok ? { ok: true, reason: "ok", message: "", path: path }
                : { ok: false, reason: root.available ? "record-failed" : "missing-recorder", message: "" }, root.gameTitle(), span);
            if (!ok && root.available) root.failure(root.lastError, true);
            Qt.callLater(root.reconcile);
        }
    }

    property Process shooter: Process {
        property string path: ""
        property bool began: false
        stderr: StdioCollector {}
        onStarted: began = true
        onExited: function(code) {
            const saved = path;
            path = "";
            began = false;
            root.deliver("game-shot", code === 0 ? { ok: true, reason: "ok", message: "", path: saved }
                : { ok: false, reason: "failed", message: "" }, root.gameTitle());
        }
        onRunningChanged: if (!running && !began && path) {
            // grim never started.
            root.finish("game-shot", { ok: false, reason: "missing-grim", message: "" });
            path = "";
        }
    }

    // Cuts one clip to a stretch (tools/pentad_clip_cut.py) and passes on what it is then.
    property Component cutterComponent: Component {
        Process {
            id: cutter
            property var result: null
            property string title: ""
            property var span: null
            property var cutSpan: null
            property real seconds: 0
            property bool done: false
            stdout: StdioCollector { id: cutterOut; waitForEnd: true }
            stderr: StdioCollector {}
            // Also when python never started: the whole clip goes on.
            onRunningChanged: if (!running && !cutter.done) {
                cutter.done = true;
                const path = Rules.cutPath(cutterOut.text, root.directory);
                if (path) root.deliver("replay", Object.assign({}, cutter.result, { path: path, seconds: Math.round(cutter.seconds) }), cutter.title, cutter.cutSpan);
                else root.deliver("replay", cutter.result, cutter.title, cutter.span);
                cutter.destroy();
            }
        }
    }

    // Blurs private boxes out of one capture in place; a capture that cannot be changed stays as it was.
    property Component redactorComponent: Component {
        Process {
            id: redactor
            property string kind: ""
            property var result: null
            property string title: ""
            property var audioRoles: []
            property bool done: false
            stdout: StdioCollector {}
            stderr: StdioCollector {}
            // Also when python never started: the capture goes on as it is.
            onRunningChanged: if (!running && !redactor.done) {
                redactor.done = true;
                root.sortAndFinish(redactor.kind, redactor.result, redactor.title, redactor.audioRoles);
                redactor.destroy();
            }
        }
    }

    // Moves one capture into its game's folder; a capture that cannot move is reported where it is.
    property Component moverComponent: Component {
        Process {
            id: mover
            property string kind: ""
            property var result: null
            property var place: null
            property var audioRoles: []
            command: Rules.moveCommand(result.path, place.folder)
            stderr: StdioCollector {}
            onExited: function(code) {
                const moved = Object.assign({}, mover.result);
                if (code === 0) moved.path = mover.place.path;
                root.finishCapture(mover.kind, moved, mover.audioRoles);
                mover.destroy();
            }
        }
    }

    property Component roleWriterComponent: Component {
        Process {
            id: roleWriter
            property string kind: ""
            property var result: null
            property bool finished: false
            stderr: StdioCollector {}
            // Process exit or missing Python: either way the original stays playable.
            onRunningChanged: if (!running && !finished) {
                finished = true;
                root.finish(roleWriter.kind, roleWriter.result);
                roleWriter.destroy();
            }
        }
    }

    // Keeps the clips folder under its size limit: lists it, then deletes the oldest captures.
    property Process pruner: Process {
        stdout: StdioCollector { id: pruneOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            if (code !== 0) return;
            const doomed = Rules.pruneList(Rules.parseCaptures(String(pruneOut.text || ""), root.directory, Infinity), root.settings.folderLimit);
            if (doomed.length) Quickshell.execDetached(["rm", "-f", "--"].concat(doomed));
            if (doomed.length && root.overlayOpen) Qt.callLater(root.refreshCaptures);
        }
    }

    // Game-only sound: reads the sound streams until the game has one, a few seconds apart.
    property Process appsProbe: Process {
        command: Care.audioReadCommand
        stdout: StdioCollector { id: appsOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            if (!root.needsGameApps) return;
            const apps = code === 0 ? Rules.gameAudioApps(String(appsOut.text || ""), root.gamePids()) : [];
            root.gameAppsTries = root.gameAppsTries + 1;
            if (apps.length || root.gameAppsTries >= root.gameAppsMaxTries) {
                root.gameApps = apps;
                root.gameAppsSettled = true;
                Qt.callLater(root.reconcile);
            } else root.appsRetry.restart();
        }
    }
    property Timer appsRetry: Timer {
        interval: 3000
        onTriggered: if (root.needsGameApps && !root.gameAppsSettled) root.appsProbe.running = true
    }

    property Process infoProbe: Process {
        command: [Rules.RECORDER, "--info"]
        stdout: StdioCollector { id: infoOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            if (code === 0) root.recorderInfo = Rules.parseRecorderInfo(String(infoOut.text || ""));
        }
        // Also when the recorder is missing and never started.
        onRunningChanged: if (!running) Qt.callLater(root.reconcile)
    }

    property Process prober: Process {
        property string path: ""
        stdout: StdioCollector { id: probeOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const seconds = parseFloat(String(probeOut.text || "").trim());
            if (code === 0 && seconds > 0) root.durations = Object.assign({}, root.durations, { [path]: seconds });
        }
    }
    property Process trasher: Process {
        property string path: ""
        stderr: StdioCollector { id: trashErrors }
        onExited: function(code) {
            if (code !== 0) {
                console.warn("InstantReplay: could not move to the trash", trasher.path, String(trashErrors.text || "").trim());
                Quickshell.execDetached(["notify-send", "-a", "Pentad", "--", root.t("Could not move to the trash"), trasher.path.split("/").pop()]);
            } else if (root.editing === trasher.path) {
                root.closeEditor();
            }
            root.refreshCaptures();
        }
    }
    property Process lister: Process {
        stdout: StdioCollector { id: listOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            root.captures = code === 0 ? Rules.parseCaptures(String(listOut.text || ""), root.directory, 48) : [];
            root.queueThumbnails();
        }
    }

    property Process thumbnailMaker: Process {
        property var capture: null
        property string target: ""
        property bool madeDirectory: false
        stderr: StdioCollector { id: thumbnailErrors }
        onExited: function(code) {
            const done = capture;
            root.thumbnailQueue = root.thumbnailQueue.slice(1);
            const errors = String(thumbnailErrors.text || "").trim();
            // ffmpeg refuses to overwrite (-n): an existing thumbnail counts as made.
            if (done && Rules.thumbnailMade(code, errors)) root.thumbnails = Object.assign({}, root.thumbnails, { [done.path]: true });
            else if (done) console.warn("InstantReplay: no thumbnail for", done.path, "ffmpeg exit", code, errors);
            Qt.callLater(root.nextThumbnail);
        }
    }
    property Process cacheMaker: Process {
        command: ["mkdir", "-p", "--", root.thumbnailDirectory]
        onExited: function(code) {
            root.cacheReady = code === 0;
            if (root.cacheReady) Qt.callLater(root.nextThumbnail);
        }
    }

    // ---- the replay timeline ----

    readonly property string timelineHelper: helpersDir ? helpersDir + "/pentad_timeline.py" : ""
    readonly property string timelineFolder: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/pentad/timeline"
    // Marks read for the clips opened in the editor: path → [{ t, kind, label, source, detail }].
    property var clipMarks: ({})
    // The marks still in the buffer, for the Now tab (Timeline.bufferMoments).
    property var bufferMarks: []
    // Marks this shell wrote since the last read, so the Now tab shows them at once.
    property var freshMarks: []

    function writeMark(kind, label, options) {
        if (!live) return false;
        const settingsOf = options || {};
        const at = Number.isFinite(settingsOf.at) ? settingsOf.at : Date.now();
        const command = Timeline.markCommand(timelineHelper, kind, label, Object.assign({ source: kind === "highlight" ? "adapter" : "player" }, settingsOf, { at: at }));
        if (!command) return false;
        Quickshell.execDetached(command);
        if (Timeline.wantsFrame(kind)) takeFrame(at);
        freshMarks = freshMarks.filter(mark => at - mark.t < 1800000).concat([{ t: Math.round(at), kind: kind, label: label || Timeline.kindName(kind),
            source: "", detail: settingsOf.detail || null }]);
        bufferMarks = Timeline.parseMarks(JSON.stringify(bufferMarks.concat([freshMarks[freshMarks.length - 1]])));
        return true;
    }
    // A small picture of the game as a moment is marked, for the strip on the hub's Now tab. Only while
    // the buffer runs and the game has the screen, so nothing else is ever in it, and never of the hub.
    readonly property string frameDirectory: thumbnailDirectory.replace(/clips$/, "moments")
    function takeFrame(at) {
        if (!settings.momentFrames || !active || overlayOpen || !gameMode || gameMode.playing !== true) return;
        const screen = focusedScreen();
        const command = screen ? Timeline.frameCommand({ output: screen.name, path: Timeline.framePath(frameDirectory, at),
            screenWidth: screen.width / screen.scale }) : null;
        if (command) Quickshell.execDetached(command);
    }
    // The mark key (Alt+F8): this moment, to find on the clip later.
    function placeMark() {
        if (!writeMark("player", "Marked")) return false;
        if (desktop) desktop.toolFinished("game-mark", { ok: true, reason: "ok", message: "" });
        return true;
    }

    // A voice note (Alt+F7): the first press starts it, the second stops it; NOTE_MAX_SECONDS at most.
    property double noteSince: 0
    property string notePathNow: ""
    readonly property bool noting: noteRecorder.running
    function toggleNote() {
        if (!live) return false;
        if (noteRecorder.running) {
            noteRecorder.signal(Rules.SIGINT);
            return true;
        }
        const path = Timeline.notePath(timelineFolder, new Date());
        const command = Timeline.noteCommand(timelineHelper, path);
        if (!command) return false;
        notePathNow = path;
        noteSince = Date.now();
        noteRecorder.command = command;
        noteRecorder.began = false;
        noteRecorder.handled = false;
        noteRecorder.running = true;
        return true;
    }
    property Process noteRecorder: Process {
        property bool began: false
        property bool handled: false
        stdout: StdioCollector { id: noteOut }
        stderr: StdioCollector {}
        onStarted: {
            began = true;
            root.noteLimit.restart();
            if (root.desktop) root.desktop.toolFinished("game-note", { ok: true, reason: "ok", message: "", recording: true });
        }
        onExited: function(code) {
            handled = true;
            root.noteLimit.stop();
            const seconds = (Date.now() - root.noteSince) / 1000;
            const missing = String(noteOut.text || "").indexOf("missing-pw-record") >= 0;
            if (missing) root.finish("game-note", { ok: false, reason: "missing-pw-record", message: "" });
            else if (seconds < 1) {
                Quickshell.execDetached(["rm", "-f", "--", root.notePathNow]);
                root.finish("game-note", { ok: false, reason: "note-empty", message: "" });
            } else {
                root.writeMark("note", "Voice note", { at: root.noteSince, detail: { audio: root.notePathNow, seconds: Math.round(seconds * 10) / 10 } });
                root.finish("game-note", { ok: true, reason: "ok", message: "", seconds: seconds });
            }
        }
        onRunningChanged: if (!running && !began && !handled) {
            // python never started.
            handled = true;
            root.finish("game-note", { ok: false, reason: "missing-pw-record", message: "" });
        }
    }
    property Timer noteLimit: Timer {
        interval: Timeline.NOTE_MAX_SECONDS * 1000
        onTriggered: if (root.noteRecorder.running) root.noteRecorder.signal(Rules.SIGINT)
    }
    // Plays a voice note out loud (the editor's note marks).
    function playNote(path) {
        if (!live || !path || String(path).indexOf(timelineFolder + "/notes/") !== 0) return false;
        Quickshell.execDetached(["pw-play", "--", String(path)]);
        return true;
    }

    // Loud moments: the helper listens while a game is open, writes its own marks and tells of each one.
    readonly property bool shoutWanted: live && settings.shoutMarks === true && gameOpen && timelineHelper !== ""
    property Process shoutListener: Process {
        running: root.shoutWanted
        command: Timeline.shoutCommand(root.timelineHelper) || []
        stdout: SplitParser {
            onRead: function(line) {
                const at = Timeline.shoutTime(line);
                if (at > 0) root.takeFrame(at);
            }
        }
        stderr: StdioCollector {}
    }

    // Reads the marks of one capture (an original clip or recording) for the editor; one read per clip at a time.
    property var markReads: []
    function marksFor(capture, seconds) {
        const window = Timeline.clipWindow(capture, seconds);
        const command = Timeline.readCommand(timelineHelper, window);
        const path = capture ? String(capture.path) : "";
        if (!live || !command || markReads.indexOf(path) >= 0) return false;
        markReads = markReads.concat([path]);
        const reader = markReaderComponent.createObject(root, { command: command, done: function(marks) {
            root.markReads = root.markReads.filter(item => item !== path);
            root.clipMarks = Object.assign({}, root.clipMarks, { [path]: marks });
        } });
        if (!reader) {
            markReads = markReads.filter(item => item !== path);
            return false;
        }
        reader.running = true;
        return true;
    }
    // The marks still in the buffer, for the Now tab.
    function refreshMoments() {
        const now = Date.now();
        const command = Timeline.readCommand(timelineHelper, { from: Math.round(now - settings.seconds * 1000), to: now });
        if (!live || !command) return false;
        const reader = markReaderComponent.createObject(root, { command: command, done: function(marks) {
            root.bufferMarks = Timeline.parseMarks(JSON.stringify(marks.concat(root.freshMarks.filter(mark => mark.t > now - 5000))));
        } });
        if (!reader) return false;
        reader.running = true;
        return true;
    }
    property Component markReaderComponent: Component {
        Process {
            id: reader
            property var done: null
            property bool finished: false
            stdout: StdioCollector { id: readerOut }
            stderr: StdioCollector {}
            onExited: function(code) {
                reader.finished = true;
                if (typeof reader.done === "function") reader.done(code === 0 ? Timeline.parseMarks(String(readerOut.text || "")) : []);
                reader.destroy();
            }
            onRunningChanged: if (!running && !reader.finished) {
                reader.finished = true;
                if (typeof reader.done === "function") reader.done([]);
                reader.destroy();
            }
        }
    }

    // ---- moment tags ----
    // What game adapters caught in clips ('3 kills'), by file name (tools/pentad_clip_brand.py note), for
    // the tags and the filter in the Replays tab. Read again each time the list of captures is.
    property var moments: ({})
    onCapturesChanged: if (live) momentsFile.reload()
    property FileView momentsFile: FileView {
        path: root.live ? (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/pentad/clip-moments.json" : ""
        printErrors: false
        watchChanges: false
        onLoaded: root.moments = Library.parseMoments(text())
        onLoadFailed: root.moments = ({})
    }

    // ---- phone link (tools/pentad_lan_share.py) ----
    // One file at a time lent to the network at a secret link, shown as a QR code (qrencode) in the
    // clip editor; it stops after ten minutes, on Stop or when another file is lent.
    readonly property string linkHelper: helpersDir ? helpersDir + "/pentad_lan_share.py" : ""
    property string linkPath: ""
    property string linkUrl: ""
    property double linkUntil: 0
    property string linkSvg: ""
    // "", "starting", "missing", "no-network", "failed" or "missing-qrencode".
    property string linkState: ""
    // A file asked for while another is still lent: started once the old server has gone.
    property string linkNext: ""
    function shareLink(path) {
        if (!root.live || !root.linkHelper || !path) return false;
        const running = root.linkServer.running;
        root.stopLink();
        if (running) {
            root.linkNext = String(path);
            root.linkPath = root.linkNext;
            root.linkState = "starting";
            return true;
        }
        root.startLink(String(path));
        return true;
    }
    function startLink(path) {
        root.linkPath = path;
        root.linkState = "starting";
        root.linkServer.command = ["python3", root.linkHelper, "serve", path, "--minutes", "10"];
        root.linkServer.running = true;
    }
    function stopLink() {
        if (root.linkServer.running) root.linkServer.running = false;
        root.linkNext = "";
        root.linkPath = "";
        root.linkUrl = "";
        root.linkUntil = 0;
        root.linkSvg = "";
        root.linkState = "";
    }
    function linkLine(line) {
        let reply = null;
        try { reply = JSON.parse(line); } catch (error) {}
        if (!reply || typeof reply !== "object") return;
        if (reply.ok !== true || typeof reply.url !== "string" || !/^http:\/\/[0-9.]+:\d+\//.test(reply.url)) {
            root.linkState = ["missing", "no-network"].indexOf(reply.reason) >= 0 ? reply.reason : "failed";
            return;
        }
        root.linkUrl = reply.url;
        root.linkUntil = Number(reply.until) || 0;
        root.linkState = "";
        root.linkQr.began = false;
        root.linkQr.command = ["qrencode", "-t", "SVG", "-m", "1", "-o", "-", "--", root.linkUrl];
        root.linkQr.running = true;
    }
    property Process linkServer: Process {
        stdout: SplitParser { onRead: data => root.linkLine(data) }
        stderr: StdioCollector {}
        onExited: {
            if (root.linkNext !== "") {
                const next = root.linkNext;
                root.linkNext = "";
                root.startLink(next);
                return;
            }
            if (root.linkState === "starting") root.linkState = "failed";
            if (root.linkState === "") {
                root.linkPath = "";
                root.linkUrl = "";
                root.linkSvg = "";
            }
        }
    }
    property Process linkQr: Process {
        property bool began: false
        onStarted: began = true
        onRunningChanged: if (!running && !began && root.linkUrl !== "") root.linkState = "missing-qrencode"
        stdout: StdioCollector {
            onStreamFinished: {
                const svg = text || "";
                if (/<svg\b/.test(svg) && svg.length < 262144) root.linkSvg = svg;
            }
        }
        stderr: StdioCollector {}
    }
}
