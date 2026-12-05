pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../logic/game-hub.mjs" as Hub
import "../logic/game-graphics.mjs" as Graphics
import "../logic/display-layout.mjs" as Layout
import "../logic/sound-mix.mjs" as Mix
import "../logic/instant-replay.mjs" as Replay

// The game hub (logic/game-hub.mjs): what the shell does with a game besides game mode.
//
//   each game     the open game's own profile (Settings → Games → Each game): its instant replay
//                 length (InstantReplay.gameLength), the screen's refresh rate while it plays (put
//                 back when it closes), and the levels of voice chat and music, set once per stream;
//   highlights    Counter-Strike 2 posts the round to tools/pentad_gsi.py; a 3K, 4K, ace or MVP round
//                 is saved from the replay buffer by itself (instant replay has to be on);
//   summary       when a game closes the island shows how long it ran, its frame rate and 1 % lows
//                 (MangoHud's hidden log through `pentad play`), the card's temperature and the
//                 captures made meanwhile (`summaryReady`);
//   play time     minutes per game and day in $XDG_STATE_HOME/pentad/play-time.json, for Spotlight;
//   downloads     Steam's downloads and shader processing for the island (`downloadActivity`);
//   reel          today's clips joined into one video (makeReel());
//   privacy       popups and password prompts report where they showed (report()); a saved capture
//                 has those boxes blurred (redactionsFor(), used by InstantReplay).
//
// Nothing runs in preview or safe mode, and nothing leaves the computer.
QtObject {
    id: root
    property var config
    property var gameMode
    property var instantReplay
    property var audio
    property var desktop
    property var jobs
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var settings: Hub.hubSettings(documentValue)
    readonly property var graphics: Graphics.graphicsSettings(documentValue)
    readonly property bool live: !preview && !safeMode
    readonly property string helpersDir: config && config.helperPath ? String(config.helperPath).replace(/\/[^\/]*$/, "") : ""
    readonly property string stateRoot: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/pentad"
    readonly property bool countPlayTime: live && !!gameMode && gameMode.settings.playTime === true

    // ---- which game ----

    readonly property var games: gameMode && Array.isArray(gameMode.games) ? gameMode.games : []
    readonly property var pids: gameMode && gameMode.pids ? gameMode.pids : ({})
    // Window address → the game's key in Spotlight's games source (steam-730…), or "" when unknown.
    property var profileKeys: ({})
    readonly property var currentGame: !gameMode ? null
        : gameMode.playing ? (games.find(game => game.address === gameMode.session.address) || null) : gameMode.pickedGame
    readonly property string currentKey: currentGame ? keyOf(currentGame) : ""
    readonly property var profile: Graphics.shellProfile(graphics, currentKey)
    // The instant replay length the open game asks for, 0 for the setting.
    readonly property int replayLength: live && currentGame ? profile.replayLength : 0

    function keyOf(game) {
        if (!game) return "";
        return profileKeys[game.address] || Hub.keyFromClass(game.key) || "";
    }
    onGamesChanged: { resolveKeys(); trackSessions(); }
    onPidsChanged: resolveKeys()
    function resolveKeys() {
        if (!live || !helpersDir || keyProbe.running) return;
        const asked = [];
        for (const game of games) {
            const pid = Number(pids[game.address]) || 0;
            if (pid > 1 && profileKeys[game.address] === undefined && !Hub.keyFromClass(game.key)) asked.push(String(pid));
        }
        if (!asked.length) return;
        keyProbe.command = ["python3", helpersDir + "/pentad_play.py", "keys"].concat(asked);
        keyProbe.running = true;
    }
    property Process keyProbe: Process {
        stdout: StdioCollector { id: keysOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const found = code === 0 ? Hub.parseKeys(String(keysOut.text || "")) : ({});
            const next = Object.assign({}, root.profileKeys);
            for (const game of root.games) {
                const pid = String(Number(root.pids[game.address]) || 0);
                if (found[pid] !== undefined) next[game.address] = found[pid];
            }
            root.profileKeys = next;
        }
    }

    // ---- refresh rate ----

    // The screen switched for a game: { address, original } with the output as it was.
    property var refreshed: null
    readonly property string wantedRefresh: live && gameMode && gameMode.playing && gameMode.playingOn ? String(profile.refresh) : ""
    onWantedRefreshChanged: if (wantedRefresh && !refreshed && !monitorReader.running) monitorReader.running = true
    property Process monitorReader: Process {
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector { id: monitorsOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            if (code !== 0 || !root.wantedRefresh || root.refreshed || !root.currentGame) return;
            let outputs = [];
            try {
                outputs = Layout.outputsFrom(JSON.parse(String(monitorsOut.text || "[]")));
            } catch (error) {
                return;
            }
            const output = outputs.find(item => item.name === root.gameMode.playingOn);
            const wanted = root.profile.refresh;
            const rate = output ? Graphics.refreshTarget(output, wanted) : 0;
            if (!rate) return;
            root.refreshed = { address: root.currentGame.address, original: output };
            Quickshell.execDetached(Layout.command(Object.assign({}, output, { refresh: rate }), !!Hyprland.usingLua));
        }
    }
    function restoreRefresh() {
        if (!refreshed) return;
        Quickshell.execDetached(Layout.command(refreshed.original, !!Hyprland.usingLua));
        refreshed = null;
    }

    // ---- sound mix ----

    readonly property bool mixWanted: live && !!audio && !!currentGame && (profile.voiceLevel >= 0 || profile.musicLevel >= 0)
    property var mixDone: []
    property bool mixHeld: false
    readonly property var streams: audio && audio.state && audio.state.kind === "ready" && Array.isArray(audio.state.value.streams)
        ? audio.state.value.streams : []
    onMixWantedChanged: {
        if (mixWanted && !mixHeld && typeof audio.retainMixer === "function") { audio.retainMixer("game-hub"); mixHeld = true; }
        if (!mixWanted && mixHeld) { audio.releaseMixer("game-hub"); mixHeld = false; }
        Qt.callLater(applyMix);
    }
    onCurrentKeyChanged: { mixDone = []; Qt.callLater(applyMix); }
    onStreamsChanged: if (mixWanted) Qt.callLater(applyMix)
    function applyMix() {
        if (!mixWanted || audio.safeMode === true || typeof audio.setStreamVolume !== "function") return;
        const games = gameMode && Array.isArray(gameMode.audioGames) ? gameMode.audioGames : [];
        const changes = Hub.mixChanges(streams, profile, mixDone, stream => Mix.streamRole(stream, games));
        if (!changes.length) return;
        for (const change of changes) audio.setStreamVolume(change.id, change.volume);
        mixDone = mixDone.concat(changes.map(change => change.id));
    }

    // ---- Counter-Strike 2 highlights ----

    readonly property bool highlightsWanted: live && settings.highlights !== "off" && !!instantReplay && instantReplay.baseSettings.enabled === true
    property string gsiToken: ""
    property string gsiState: ""
    property var tracker: Hub.idleTracker()
    property var lastFacts: null
    onHighlightsWantedChanged: Qt.callLater(syncGsi)
    function syncGsi() {
        if (!live || !helpersDir || gsiInstaller.running) return;
        if (highlightsWanted && gsiState !== "installed") gsiInstaller.command = ["python3", helpersDir + "/pentad_gsi.py", "install", String(Hub.GSI_PORT)];
        else if (!highlightsWanted && gsiState !== "removed") gsiInstaller.command = ["python3", helpersDir + "/pentad_gsi.py", "remove"];
        else return;
        gsiInstaller.running = true;
    }
    property Process gsiInstaller: Process {
        stdout: StdioCollector { id: gsiOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            let answer = null;
            try {
                answer = JSON.parse(String(gsiOut.text || ""));
            } catch (error) {
                answer = null;
            }
            root.gsiState = answer && typeof answer.state === "string" ? answer.state : "error";
            root.gsiToken = answer && answer.state === "installed" ? String(answer.token || "") : "";
            if ((root.highlightsWanted && root.gsiState === "removed") || (!root.highlightsWanted && root.gsiState === "installed"))
                Qt.callLater(root.syncGsi);
        }
    }
    // Listens only while a game is open: CS2 posts again a moment later when nobody answered.
    property Process gsiServer: Process {
        running: root.highlightsWanted && root.gsiToken !== "" && root.games.length > 0
        command: ["python3", root.helpersDir + "/pentad_gsi.py", "serve", String(Hub.GSI_PORT), root.gsiToken]
        stdout: SplitParser {
            onRead: function(line) {
                let payload = null;
                try {
                    payload = JSON.parse(String(line || ""));
                } catch (error) {
                    return;
                }
                root.lastFacts = Hub.parseGsi(payload, root.gsiToken);
                root.advanceHighlights();
            }
        }
        stderr: SplitParser {}
    }
    // A multi-kill settles without another post from the game; the check runs again a moment later.
    property Timer settle: Timer {
        interval: Hub.SETTLE_MS + 300
        onTriggered: root.advanceHighlights()
    }
    function advanceHighlights() {
        const step = Hub.advanceHighlights(tracker, lastFacts, Date.now(), settings);
        tracker = step.tracker;
        if (tracker.kills > 0 && !tracker.saved) settle.restart();
        if (!step.save || !instantReplay) return;
        const seconds = Hub.highlightSeconds(step.save.seconds, Replay.SAVE_WINDOWS, instantReplay.settings.seconds);
        if (instantReplay.saveLast(seconds, step.save.label)) addToSession(currentGame, "highlights");
    }

    // ---- summary ----

    // Window address → { title, key, since, captures, highlights, temperatures }.
    property var sessions: ({})
    signal summaryReady(var summary)
    function trackSessions() {
        const now = Date.now();
        const next = Object.assign({}, sessions);
        let changed = false;
        for (const game of games) {
            if (next[game.address]) continue;
            next[game.address] = { title: game.title, key: keyOf(game), since: Number(game.since) || now, captures: 0, highlights: 0, temperatures: [] };
            changed = true;
        }
        for (const where of Object.keys(next)) {
            if (games.some(game => game.address === where)) continue;
            const ended = next[where];
            delete next[where];
            changed = true;
            closed(where, ended);
        }
        if (changed) sessions = next;
    }
    function addToSession(game, field, value) {
        if (!game || !sessions[game.address]) return;
        const entry = Object.assign({}, sessions[game.address]);
        if (field === "temperatures") entry.temperatures = entry.temperatures.concat([value]).slice(-2000);
        else entry[field] = (entry[field] || 0) + 1;
        sessions = Object.assign({}, sessions, { [game.address]: entry });
    }
    function closed(where, ended) {
        if (refreshed && refreshed.address === where) restoreRefresh();
        flushPlayTime();
        const played = Math.max(0, Math.floor((Date.now() - ended.since) / 1000));
        if (!live || !settings.summary || played < 60) return;
        const summary = Hub.sessionSummary({ title: ended.title, played: played, temperature: Hub.temperatureStats(ended.temperatures),
            captures: ended.captures, highlights: ended.highlights });
        if (!summary) return;
        if (settings.frameStats && helpersDir) {
            const probe = framesComponent.createObject(root, { summary: summary,
                command: ["python3", helpersDir + "/pentad_game_stats.py", "frames", String(Math.floor(ended.since / 1000))] });
            if (probe) {
                probe.running = true;
                return;
            }
        }
        summaryReady(summary);
    }
    property Component framesComponent: Component {
        Process {
            id: frames
            property var summary: null
            property bool done: false
            stdout: StdioCollector { id: framesOut }
            stderr: StdioCollector {}
            onRunningChanged: if (!running && !frames.done) {
                frames.done = true;
                let stats = null;
                try {
                    stats = JSON.parse(String(framesOut.text || "{}"));
                } catch (error) {
                    stats = null;
                }
                const summary = Object.assign({}, frames.summary);
                if (stats && stats.fps > 0) Object.assign(summary, { fps: Math.round(stats.fps), low1: Math.round(stats.low1 || 0) });
                root.summaryReady(summary);
                frames.destroy();
            }
        }
    }
    // The card's temperature, every 20 s while a game has the screen.
    property Timer temperatureTimer: Timer {
        interval: 20000
        repeat: true
        running: root.live && root.settings.summary && !!root.gameMode && root.gameMode.playing && root.helpersDir !== ""
        onTriggered: if (!root.temperatureProbe.running) root.temperatureProbe.running = true
    }
    property Process temperatureProbe: Process {
        command: ["python3", root.helpersDir + "/pentad_game_stats.py", "temperature"]
        stdout: StdioCollector { id: temperatureOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const value = code === 0 ? Number(String(temperatureOut.text || "").trim()) : 0;
            if (value > 0) root.addToSession(root.currentGame, "temperatures", value);
        }
    }
    // Clips, recordings and screenshots made while a game is open count for its summary.
    property Connections captures: Connections {
        target: root.desktop || null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            if (["replay", "game-record", "game-shot"].indexOf(kind) >= 0 && result && result.ok)
                root.addToSession(root.currentGame, "captures");
        }
    }

    // ---- play time ----

    property var playTime: ({ games: {} })
    property bool playTimeDirty: false
    property double lastTick: 0
    function tick() {
        const now = Date.now();
        const playing = !!gameMode && gameMode.playing && !!currentGame;
        if (playing && lastTick > 0) {
            const key = currentKey || currentGame.key;
            playTime = Hub.addPlayTime(playTime, key, currentGame.title, Hub.dayOf(new Date(now)), Math.round((now - lastTick) / 1000));
            playTimeDirty = true;
        }
        lastTick = playing ? now : 0;
    }
    function flushPlayTime() {
        tick();
        if (!playTimeDirty || !countPlayTime) return;
        playTimeDirty = false;
        playFile.setText(JSON.stringify(playTime));
    }
    // { today, week } in seconds for a game key.
    function playTotals(key) { return Hub.playTotals(playTime, key, Hub.dayOf(new Date())); }
    property Timer playTicker: Timer {
        interval: 60000
        repeat: true
        running: root.countPlayTime
        onTriggered: root.tick()
    }
    property Timer playFlusher: Timer {
        interval: 5 * 60 * 1000
        repeat: true
        running: root.countPlayTime
        onTriggered: root.flushPlayTime()
    }
    property Connections playing: Connections {
        target: root.gameMode || null
        ignoreUnknownSignals: true
        function onPlayingChanged() { root.tick(); }
    }
    property FileView playFile: FileView {
        path: root.countPlayTime ? root.stateRoot + "/play-time.json" : ""
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: root.playTime = Hub.parsePlayTime(root.playFile.text())
    }

    // ---- Steam downloads ----

    property var downloadProgress: ({ steam: false, downloading: [], shaders: [] })
    readonly property var downloadActivity: live && settings.downloads ? Hub.downloadActivity(downloadProgress) : null
    property Timer downloadTimer: Timer {
        interval: root.downloadActivity ? 4000 : 30000
        repeat: true
        triggeredOnStart: true
        running: root.live && root.settings.downloads && root.helpersDir !== ""
        onTriggered: if (!root.downloadProbe.running) root.downloadProbe.running = true
    }
    property Process downloadProbe: Process {
        command: ["python3", root.helpersDir + "/pentad_game_downloads.py"]
        stdout: StdioCollector { id: downloadsOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const next = code === 0 ? Hub.parseDownloadProgress(String(downloadsOut.text || "")) : ({ steam: false, downloading: [], shaders: [] });
            if (JSON.stringify(next) !== JSON.stringify(root.downloadProgress)) root.downloadProgress = next;
        }
    }

    // ---- highlights of the day ----

    // '' or 'working' while today's clips are listed, 'few' when fewer than two were found.
    property string reelState: ""
    function makeReel() {
        if (!live || !instantReplay || !jobs || reelLister.running) return false;
        if (!instantReplay.directory) {
            reelState = "few";
            return false;
        }
        reelState = "working";
        reelLister.command = Replay.listCommand(instantReplay.directory);
        reelLister.running = true;
        return true;
    }
    property Process reelLister: Process {
        stdout: StdioCollector { id: reelOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const captures = code === 0 ? Replay.parseCaptures(String(reelOut.text || ""), root.instantReplay.directory, Infinity) : [];
            const job = Hub.reelJob(Hub.reelClips(captures, Date.now()), Replay.fileUri, Date.now());
            if (!job) {
                root.reelState = "few";
                return;
            }
            root.reelState = "";
            root.jobs.start(job);
        }
    }

    // ---- privacy ----

    property var spans: []
    readonly property bool capturing: !!instantReplay && (instantReplay.active === true || instantReplay.recording === true)
    // Where something private shows now (`box`: { output, x, y, width, height } in the output's
    // pixels), or null when it is gone. Kept only while a capture could hold it.
    function report(id, box) {
        const now = Date.now();
        const wanted = settings.privacy && capturing ? box : null;
        const next = Hub.keepSpans(Hub.withSpan(spans, id, wanted, now), now, 25 * 60 * 1000);
        if (next !== spans) spans = next;
    }
    function redactionsFor(output, start, end) {
        return live && settings.privacy && output ? Hub.redactions(spans, output, start, end) : [];
    }

    Component.onCompleted: {
        Qt.callLater(syncGsi);
        Qt.callLater(resolveKeys);
    }
    Component.onDestruction: {
        restoreRefresh();
        flushPlayTime();
    }
}
