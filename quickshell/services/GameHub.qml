pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/game-hub.mjs" as Hub
import "../logic/game-library.mjs" as Library
import "../logic/game-adapters.mjs" as Adapters
import "../logic/game-diagnostics.mjs" as Diagnostics
import "../logic/game-graphics.mjs" as Graphics
import "../logic/display-layout.mjs" as Layout
import "../logic/sound-mix.mjs" as Mix
import "../logic/instant-replay.mjs" as Replay
import "../logic/timeline.mjs" as Timeline

// The game hub (logic/game-hub.mjs): what the shell does with a game besides game mode.
//
//   each game     the open game's own profile (Settings → Games → Each game): its instant replay
//                 length (InstantReplay.gameLength), the screen's refresh rate while it plays (put
//                 back when it closes), and the levels of voice chat and music, set once per stream;
//   placement     a game that opens on another screen than its profile's goes there, and its window
//                 is made full screen when the profile asks (once per window, shortly after it opens);
//   highlights    a game adapter (services/GameAdapters.qml) reports a moment; one at or above the
//                 person's threshold is saved from the replay buffer by itself, within the limits every
//                 adapter has (logic/game-adapters.mjs decideMoment; instant replay has to be on);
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
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property var gameMode
    property var instantReplay
    property var adapters
    property var diagnostics
    property var audio
    property var desktop
    property var jobs
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var settings: Hub.hubSettings(documentValue)
    readonly property var graphics: Graphics.graphicsSettings(documentValue)
    readonly property bool live: !preview && !safeMode && root.compositor.capabilities.runtimeConfig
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
    // The instant replay length the open game asks for, 0 for the setting, -1 for no buffer at all.
    readonly property int replayLength: live && currentGame ? profile.replayLength : 0
    // Its replay quality, "" for the setting.
    readonly property string replayQuality: live && currentGame ? profile.replayQuality : ""

    function keyOf(game) {
        if (!game) return "";
        return profileKeys[game.address] || Hub.keyFromClass(game.key) || "";
    }
    onGamesChanged: { resolveKeys(); trackSessions(); watchGames(); }
    onPidsChanged: { resolveKeys(); watchGames(); }
    // Game diagnostics (services/GameDiagnostics.qml) watches each open game once its process is known.
    function watchGames() {
        if (!live || !diagnostics || typeof diagnostics.sync !== "function") return;
        diagnostics.sync(games.map(game => ({ address: game.address, pid: Number(pids[game.address]) || 0,
            since: Number(game.since) || Date.now(), key: keyOf(game) })));
    }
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
            Quickshell.execDetached(Layout.command(Object.assign({}, output, { refresh: rate }), !!root.compositor.usingLua));
        }
    }
    function restoreRefresh() {
        if (!refreshed) return;
        Quickshell.execDetached(Layout.command(refreshed.original, !!root.compositor.usingLua));
        refreshed = null;
    }

    // ---- placement ----

    // Windows already placed, so a person who moves a game or leaves full screen keeps it that way.
    // The game gets a moment first: its key is resolved, the Play workspace made, and games that
    // switch to full screen themselves have done so.
    property var placed: []
    property var placeQueue: []
    property Timer placeTimer: Timer {
        interval: 1500
        onTriggered: if (!root.clientReader.running) root.clientReader.running = true
    }
    property Process clientReader: Process {
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector { id: clientsOut }
        stderr: StdioCollector {}
        onExited: function(code) {
            const pending = root.placeQueue;
            root.placeQueue = [];
            if (code !== 0 || !root.live || !root.gameMode || !root.gameMode.hyprland) return;
            let clients = [];
            let monitors = {};
            try {
                clients = JSON.parse(String(clientsOut.text || "[]"));
            } catch (error) {
                return;
            }
            const screens = root.compositor.monitors.values;
            for (let i = 0; i < screens.length; i++) monitors[screens[i].id] = screens[i].name;
            const route = root.gameMode.route;
            for (const game of root.games) {
                if (pending.indexOf(game.address) < 0 || root.placed.indexOf(game.address) >= 0) continue;
                const client = (Array.isArray(clients) ? clients : []).find(item => item && root.gameMode.address(item) === game.address);
                if (!client) continue;
                root.placed = root.placed.concat([game.address]).slice(-50);
                const steps = Graphics.placementDispatches({ address: game.address, monitor: monitors[client.monitor] || "",
                    fullscreen: client.fullscreen }, Graphics.shellProfile(root.graphics, root.keyOf(game)),
                    route && route.address === game.address ? route.workspaceId : "");
                for (const step of steps) root.gameMode.hyprland.dispatch(step.lua, step.legacy);
            }
        }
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

    // ---- highlights from game adapters ----

    readonly property bool highlightsWanted: live && settings.highlights !== "off" && !!instantReplay && instantReplay.baseSettings.enabled === true
    // The open games as game adapters know them (GameAdapters.openGames).
    readonly property var adapterGames: games.map(game => ({ key: keyOf(game), windowClass: game.key }))
    property var limiter: Adapters.idleLimiter()
    property Connections adapterMoments: Connections {
        target: root.adapters || null
        ignoreUnknownSignals: true
        function onMoment(text) {
            let event = null;
            try {
                event = JSON.parse(text);
            } catch (error) {
                return;
            }
            root.takeMoment(event);
        }
    }
    // The numbers the adapter for a game keeps ({ items, card }), or null.
    function statsFor(game) {
        return game && adapters && typeof adapters.statsFor === "function" ? adapters.statsFor(keyOf(game), String(game.key || "")) : null;
    }
    // The last death an adapter reported ({ t, label }), for the killcam in the overlay's Now tab.
    property var lastDeath: null
    // Saves the moments before the last death and plays them from just before it (Timeline.killcam()).
    function watchDeath() {
        if (!live || !instantReplay || !instantReplay.active) return false;
        const cam = Timeline.killcam(lastDeath, Date.now(), instantReplay.settings.seconds, instantReplay.startedAt);
        return !!cam && instantReplay.saveLast(cam.save, "", cam.from);
    }
    // The game's state on the replay timeline (logic/timeline.mjs stateBand): rounds and deaths.
    function markState(state, label) {
        if (root.live && root.instantReplay && typeof root.instantReplay.writeMark === "function")
            root.instantReplay.writeMark("state", label, { source: "adapter", detail: { state: state } });
    }
    function takeMoment(event) {
        // The end of a round is no highlight: it only lets a waiting break reminder out.
        if (event && event.kind === "round") {
            if (live && gameMode && typeof gameMode.roundEnded === "function") gameMode.roundEnded();
            root.markState("round", typeof event.label === "string" && event.label ? event.label : "Round over");
            return false;
        }
        if (event && event.kind === "death") root.markState("dead", typeof event.label === "string" && event.label ? event.label : "Died");
        // Every moment an adapter catches is a mark on the replay timeline, also when no clip is saved for it.
        if (live && instantReplay && typeof instantReplay.writeMark === "function" && event && typeof event.label === "string" && event.label)
            instantReplay.writeMark("highlight", event.label, { source: "adapter", detail: { event: typeof event.kind === "string" ? event.kind : "" } });
        if (live && event && event.kind === "death")
            lastDeath = { t: Date.now(), label: typeof event.label === "string" ? event.label : "" };
        if (!highlightsWanted || !instantReplay) return false;
        const step = Adapters.decideMoment(limiter, event, Date.now(), settings.highlightWeight);
        limiter = step.limiter;
        if (!step.save) return false;
        const seconds = Hub.highlightSeconds(event.seconds, Replay.SAVE_WINDOWS, instantReplay.settings.seconds);
        if (!instantReplay.saveLast(seconds, event.label)) return false;
        addToSession(currentGame, "highlights");
        return true;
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
            next[game.address] = { title: game.title, key: keyOf(game), windowClass: String(game.key || ""), since: Number(game.since) || now, captures: 0, highlights: 0, temperatures: [] };
            changed = true;
            if (live && gameMode && gameMode.hyprland && placed.indexOf(game.address) < 0 && placeQueue.indexOf(game.address) < 0) {
                placeQueue = placeQueue.concat([game.address]);
                placeTimer.restart();
            }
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
        // A crash in the first seconds is reported too, so this comes before the summary's own limit.
        const reporting = live && !!diagnostics && typeof diagnostics.finish === "function"
            && diagnostics.finish(where, ended.since, ended.key || "", ended.title);
        if (!live || !settings.summary || played < 60) return;
        const summary = Hub.sessionSummary({ title: ended.title, played: played, temperature: Hub.temperatureStats(ended.temperatures),
            captures: ended.captures, highlights: ended.highlights });
        if (!summary) return;
        summary.key = ended.key || "";
        // The numbers the game's adapter kept (services/GameAdapters.qml stats), for the summary's card.
        const numbers = adapters && typeof adapters.statsFor === "function" ? adapters.statsFor(ended.key || "", ended.windowClass || "") : null;
        if (numbers) summary.stats = numbers;
        if (reporting) summary.address = where;
        if (settings.frameStats && helpersDir) {
            const probe = framesComponent.createObject(root, { summary: summary,
                command: ["python3", helpersDir + "/pentad_game_stats.py", "frames", String(Math.floor(ended.since / 1000))] });
            if (probe) {
                probe.running = true;
                return;
            }
        }
        announce(summary);
    }
    // The summary waits for the game's diagnostics report, which adds its stutters and their cause;
    // a report that takes too long is left out.
    property var heldSummaries: ({})
    function announce(summary) {
        const where = summary.address || "";
        delete summary.address;
        if (where && diagnostics && diagnostics.pending && diagnostics.pending[where]) {
            heldSummaries = Object.assign({}, heldSummaries, { [where]: summary });
            heldTimer.restart();
            return;
        }
        summaryReady(Object.assign(summary, where && lastReports[where] ? Diagnostics.summaryFacts(lastReports[where]) : {}));
    }
    property var lastReports: ({})
    property Timer heldTimer: Timer {
        interval: 12000
        onTriggered: {
            const held = root.heldSummaries;
            root.heldSummaries = ({});
            for (const where of Object.keys(held)) root.summaryReady(held[where]);
        }
    }
    property Connections reports: Connections {
        target: root.diagnostics || null
        ignoreUnknownSignals: true
        function onReported(address, report) {
            if (!address) return;
            const held = root.heldSummaries[address];
            if (!held) {
                // The frame rate is still being read: announce() adds the report when it gets there.
                root.lastReports = { [address]: report };
                return;
            }
            const next = Object.assign({}, root.heldSummaries);
            delete next[address];
            root.heldSummaries = next;
            root.summaryReady(Object.assign(held, Diagnostics.summaryFacts(report)));
        }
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
                root.announce(summary);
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
            if (["replay", "game-record", "game-shot"].indexOf(kind) >= 0 && result && result.ok) {
                root.addToSession(root.currentGame, "captures");
                // A saved clip costs the processor a moment: a stutter right after it is explained.
                if (root.diagnostics && typeof root.diagnostics.note === "function")
                    root.diagnostics.note(kind === "replay" ? "clip-saved" : kind === "game-shot" ? "screenshot" : "");
            }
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
    // Each finished session joins the file's recent list, for the game hub's Stats tab.
    onSummaryReady: function(summary) {
        if (!countPlayTime || !summary) return;
        playTime = Hub.addSession(playTime, summary, summary.key, Date.now());
        playTimeDirty = true;
        flushPlayTime();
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
        function onPlayingChanged() {
            root.tick();
            if (root.diagnostics && typeof root.diagnostics.note === "function" && root.games.length)
                root.diagnostics.note(root.gameMode.playing ? "focus-back" : "focus-lost");
        }
    }
    property FileView playFile: FileView {
        path: root.countPlayTime ? root.stateRoot + "/play-time.json" : ""
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: root.playTime = Hub.parsePlayTime(root.playFile.text())
    }

    // ---- the week card ----

    // Last finished week (Library.weekRecap); on Monday, or the first day after it the shell runs, the
    // island offers it once (game-week.json keeps which week it offered).
    property string today: Hub.dayOf(new Date())
    readonly property var weekRecap: root.countPlayTime ? Library.weekRecap(root.playTime, root.today) : null
    property string weekOffered: ""
    property bool weekRead: false
    // The overlay's Stats tab shows the card while this is set (the island's press sets it).
    property bool weekOpen: false
    signal weekReady(var recap)
    function offerWeek() {
        root.today = Hub.dayOf(new Date());
        const recap = root.weekRecap;
        if (!root.live || !root.settings.weekCard || !root.weekRead || !recap || recap.week === root.weekOffered) return;
        if (root.gameMode && root.gameMode.playing) return;
        root.weekOffered = recap.week;
        root.weekFile.setText(JSON.stringify({ offered: recap.week }));
        root.weekReady(recap);
    }
    function showWeek() {
        if (!root.instantReplay) return;
        root.weekOpen = true;
        root.instantReplay.openHub("stats");
    }
    property Timer weekTimer: Timer {
        interval: 10 * 60 * 1000
        repeat: true
        triggeredOnStart: true
        running: root.live && root.countPlayTime && root.settings.weekCard
        onTriggered: root.offerWeek()
    }
    property FileView weekFile: FileView {
        path: root.live && root.settings.weekCard ? root.stateRoot + "/game-week.json" : ""
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(root.weekFile.text());
                root.weekOffered = data && typeof data.offered === "string" ? data.offered : "";
            } catch (error) {
                root.weekOffered = "";
            }
            root.weekRead = true;
            root.offerWeek();
        }
        onLoadFailed: {
            root.weekRead = true;
            root.offerWeek();
        }
    }

    // ---- friends playing ----

    // Steam friends in a game now (tools/pentad_steam_friends.py), asked every three minutes while
    // the setting is on and no game of the person's own is open. `friendsProblem` says why the list
    // is empty ('no-key', 'no-account', 'denied', 'offline' or '').
    property var friendsPlaying: null
    property var friendsTold: ({})
    property string friendsProblem: ""
    signal friendsStarted(var event)
    property Timer friendsTimer: Timer {
        interval: 3 * 60 * 1000
        repeat: true
        triggeredOnStart: true
        running: root.live && root.settings.friends && root.helpersDir !== "" && root.games.length === 0
        onTriggered: if (!root.friendsProbe.running) root.friendsProbe.running = true
        onRunningChanged: if (!running) root.friendsPlaying = null
    }
    property Process friendsProbe: Process {
        command: ["python3", root.helpersDir + "/pentad_steam_friends.py"]
        stdout: StdioCollector { id: friendsOut }
        onExited: function(code) {
            const answer = Hub.parseFriends(friendsOut.text);
            root.friendsProblem = answer.problem;
            if (!answer.ok) return;
            const step = Hub.friendsStarted(root.friendsPlaying, answer.playing, root.friendsTold, Date.now());
            root.friendsPlaying = answer.playing;
            root.friendsTold = step.told;
            const event = Hub.friendsEvent(step.started);
            if (event && root.games.length === 0) root.friendsStarted(event);
        }
    }
    // The press on the island: a chat with the one friend, else Steam's friends list.
    function openFriend(id) {
        Quickshell.execDetached(["xdg-open", /^7656\d{13}$/.test(String(id || "")) ? "steam://friends/message/" + id : "steam://open/friends"]);
    }

    // ---- Steam downloads ----

    property var downloadProgress: ({ steam: false, downloading: [], shaders: [] })
    // The last sample for the download speed (logic/game-hub.mjs downloadRate).
    property var downloadSample: null
    readonly property var downloadActivity: live && settings.downloads ? Hub.downloadActivity(downloadProgress, downloadSample ? downloadSample.rate : 0) : null
    // This feeds the island even when the hub panel itself is not visible.
    readonly property bool downloadsWanted: live && settings.downloads && helpersDir !== ""
    function acceptDownloadSample(text) {
        const next = Hub.parseDownloadProgress(text);
        downloadSample = Hub.downloadRate(downloadSample, next, Date.now());
        if (JSON.stringify(next) !== JSON.stringify(downloadProgress)) downloadProgress = next;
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

    Component.onCompleted: Qt.callLater(resolveKeys)
    Component.onDestruction: {
        restoreRefresh();
        flushPlayTime();
    }
}
