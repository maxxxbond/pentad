pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/game-mode.mjs" as Rules
import "../logic/game-care.mjs" as Care
import "../logic/game-identification.mjs" as Identification
import "../logic/notification-focus.mjs" as NotificationFocus

// Game mode (logic/game-mode.mjs, logic/game-care.mjs).
//
// The mode is on while a game covers the screen and has the focus. Each effect has its own switch in
// Settings → Games. What the person meets (held popups, the hidden bar, the awake screen) follows the
// focus; what the display and the machine feel (night light, power profile, GameMode, VRR, tearing)
// stays until the game closes, so leaving the game with Alt+Tab and coming back changes no display
// mode and nothing flickers:
//
//   Play space           the game moves to a workspace of its own (9000 and up) and, when it closes,
//                        the workspace it came from is shown again;
//   notifications        popups are held as an automatic Do not disturb reason ("game"); when the
//                        game closes, one card in the corner says how many waited (Notifications);
//   keep awake           the screen does not dim or lock (an idle inhibitor for the session);
//   night light          switched off if it was on, and back on afterwards;
//   performance          the "performance" power profile if the machine has one, the earlier profile
//                        afterwards;
//   GameMode             Feral's gamemoded is asked to tune the system for the game's process (CPU
//                        governor, priority) for as long as the session plays;
//   bar                  the bar on the game's screen is not drawn and takes no input (`barHiddenOn`);
//   adaptive sync        Hyprland's VRR goes to "fullscreen only" if it was off;
//   tearing              allow_tearing turns on and the game's window is marked "immediate";
//   background services  each gets at most the chosen share of the processor (tools/pentad_game_limits.py).
//
// VRR and tearing are changed only when they were off, and put back afterwards.
//
// With the game still open but out of focus the session is "away": the island names the game and
// leads back to it (resume()). Every game still open waits in `games`, the last one played first; the
// island's mouse wheel picks among them (cycle()). A game in the background is turned down to a fifth
// of its sound and, when asked, frozen until it has the focus again (`background`).
//
// Around the games: play time is counted, with a break and a late-hour reminder that show the bar
// and the island for a moment (reminded()); the computer does not sleep while a game is open or
// Steam downloads, and background work waits then (`holdBackground`). Preview and safe mode never
// start a session.
//
// Any program can ask whether a game is on: `presence` is kept in $XDG_RUNTIME_DIR/pentad-game.state.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property var hyprland
    property var power
    property var quickSettings
    property var notifications
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property var settings: Rules.gameSettings(documentValue)
    readonly property var care: Care.careSettings(documentValue)
    // Game mode writes Hyprland window rules and options while the session runs; other compositors
    // have no such call yet, so it stays off there.
    readonly property bool enabled: settings.enabled && !preview && !safeMode && root.compositor.capabilities.runtimeConfig
    property var session: Rules.idleGame()
    property double now: Date.now()
    readonly property string phase: session.phase
    readonly property bool playing: session.phase === "playing"
    readonly property string title: session.title
    readonly property int elapsed: Rules.gameElapsedSeconds(session, now)
    // The games still open, last played first ({ address, key, title, since }), and the one the island
    // shows: the last played unless the mouse wheel picked another.
    property var games: []
    // The open games with their process, so the island's sound mix finds their audio: { key, title, pid }.
    readonly property var audioGames: games.map(game => ({ key: game.key, title: game.title, pid: Number(pids[game.address]) || 0 }))
    readonly property string presence: Rules.gamePresence(playing, games)
    onPresenceChanged: publish()
    property string picked: ""
    readonly property var pickedGame: games.find(game => game.address === picked) || games[0] || null
    // The picked game is what the screen shows, also while a panel over it has the keyboard and `playing`
    // is false: its window stands on the workspace in view.
    readonly property bool pickedOnScreen: {
        if (!pickedGame || !root.compositor.focusedWorkspace) return false;
        const toplevels = root.compositor.toplevels.values;
        for (let i = 0; i < toplevels.length; i++)
            if (address(toplevels[i]) === pickedGame.address)
                return !!toplevels[i].workspace && String(toplevels[i].workspace.id) === String(root.compositor.focusedWorkspace.id);
        return false;
    }
    readonly property int pickedIndex: pickedGame ? games.indexOf(pickedGame) : -1
    readonly property int pickedElapsed: pickedGame ? Rules.gameElapsedSeconds({ phase: "away", since: pickedGame.since }, now) : 0
    // What the mode changed for the game on screen, and so what to put back; null while it is off.
    property var applied: null
    readonly property bool holdingNotifications: playing && !!applied && applied.notifications === true
    // The screen whose bar steps aside for the game, or "". A reminder brings the bar back for a moment.
    // The screen the game is played on, while it has the focus; other screens' islands name the game.
    readonly property string playingOn: playing && applied ? appliedOutput : ""
    property string appliedOutput: ""
    readonly property string barHiddenOn: playing && !reminding && applied && applied.bar ? applied.bar : ""
    // The window the mode's effects were planned for.
    property string appliedFor: ""
    // Games in the background: address → { pid, saved, paused }; and every open game's process.
    property var background: ({})
    property var pids: ({})
    property bool recovered: false
    // Play time (logic/game-care.mjs advanceClock) and the reminder showing now.
    property var clock: Care.idleClock()
    property bool reminding: false
    signal reminded(string kind, int played)
    // When a game adapter last reported the end of a round (GameHub calls roundEnded), and a break
    // reminder that waits for the next one ({ reminder, at }; Care.waitsForRound).
    property real lastRound: 0
    property var heldBreak: null
    function roundEnded() {
        lastRound = Date.now();
        releaseBreak();
    }
    function releaseBreak() {
        const reminder = Care.heldReminder(heldBreak, lastRound, Date.now());
        if (!reminder) return;
        heldBreak = null;
        if (root.playing) showReminder(reminder);
    }
    function showReminder(reminder) {
        root.reminding = true;
        reminderTimer.restart();
        root.reminded(reminder.kind, reminder.played);
    }
    // A game closed after `played` seconds and nothing waited for the person.
    signal sessionEnded(string title, int played)
    // Steam downloads (tools/pentad_game_downloads.py) and why the computer stays on: 'game', 'download' or ''.
    property var downloads: ({ steam: false, downloading: [] })
    readonly property string stayOnReason: enabled ? Care.stayOnReason({ games: games.length, downloading: downloads.downloading.length }) : ""
    readonly property bool holdBackground: settings.holdBackground && stayOnReason !== ""
    readonly property string helpersDir: config && config.helperPath ? String(config.helperPath).replace(/\/[^\/]*$/, "") : ""
    // The Hyprland options the mode changed for this session ({ vrr, tearing }, see syncChanges), and
    // so what to put back.
    property var syncApplied: null
    // The Play workspace the current game was moved to: { address, workspaceId, sourceWorkspaceId }.
    property var route: null
    // Games met since the shell started and the apps open now, for the list in Settings → Games.
    property var seen: []
    property var openApps: []

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }
    function plural(count, one, other) {
        return i18n && typeof i18n.plural === "function" ? i18n.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
    }
    function address(toplevel) {
        return toplevel && hyprland ? hyprland.canonicalAddress(toplevel.address) : "";
    }
    function details(toplevel) { return toplevel ? toplevel.lastIpcObject || ({}) : ({}); }
    function entryFor(key) { return key ? DesktopEntries.heuristicLookup(key) : null; }
    function reasonFor(toplevel) {
        const info = details(toplevel);
        const entry = entryFor(String(info.class || info.initialClass || ""));
        const categories = [];
        const listed = entry && entry.categories ? entry.categories : [];
        for (let i = 0; i < listed.length; i++) categories.push(String(listed[i]));
        return Rules.gameReason({ class: info.class, initialClass: info.initialClass, contentType: info.contentType },
            { rules: root.settings.rules, categories: categories });
    }
    function remember(key, name) {
        if (!key || root.seen.some(game => game.key === key)) return;
        root.seen = root.seen.concat([{ key: key, name: name }]);
    }

    function listOpenApps() {
        const apps = [];
        const toplevels = root.compositor.toplevels.values;
        for (let i = 0; i < toplevels.length; i++) {
            const info = details(toplevels[i]);
            const key = Rules.gameKey(info.class || info.initialClass || "");
            if (!key || apps.some(app => app.key === key)) continue;
            const entry = entryFor(key);
            apps.push({ key: key, name: String(entry && entry.name || key) });
        }
        if (JSON.stringify(apps) !== JSON.stringify(root.openApps)) root.openApps = apps;
    }

    // One look at the desktop: which window has the focus, whether it is a game that covers the
    // screen, and which windows are still open.
    function look() {
        root.now = Date.now();
        listOpenApps();
        if (!root.enabled) {
            if (root.session.phase !== "idle") root.session = Rules.idleGame();
            if (root.games.length) root.games = [];
            if (Object.keys(root.background).length) root.releaseAll();
            return;
        }
        const top = root.compositor.activeToplevel;
        const info = details(top);
        const reason = top ? reasonFor(top) : "";
        const key = Rules.gameKey(info.class || info.initialClass || "");
        const entry = entryFor(key);
        if (reason) remember(key, String(entry && entry.name || top.title || key));
        const covers = !!root.hyprland && root.hyprland.activeFullscreen === true && NotificationFocus.coversScreen(info);
        const open = [];
        const toplevels = root.compositor.toplevels.values;
        for (let i = 0; i < toplevels.length; i++) open.push(address(toplevels[i]));
        const next = Rules.advanceGame(root.session, {
            focused: reason && covers ? { address: address(top), key: key,
                title: String(entry && entry.name || top.title || key), reason: reason } : null,
            open: open
        }, root.now);
        if (next !== root.session) root.session = next;
        const games = Rules.trackGames(root.games, root.session, open);
        if (JSON.stringify(games) !== JSON.stringify(root.games)) root.games = games;
        if (!root.recovered && toplevels.length) recover(toplevels);
        rememberPids(toplevels);
        countPlayTime();
        planBackground(top ? address(top) : "");
    }
    function rememberPids(toplevels) {
        const pids = {};
        for (let i = 0; i < toplevels.length; i++) {
            const where = address(toplevels[i]);
            if (!root.games.some(game => game.address === where)) continue;
            const pid = Number(details(toplevels[i]).pid) || 0;
            if (pid > 1) pids[where] = pid;
        }
        if (JSON.stringify(pids) !== JSON.stringify(root.pids)) root.pids = pids;
    }

    // A shell that stopped while a game was frozen leaves it frozen: the first look lets every game run.
    function recover(toplevels) {
        root.recovered = true;
        for (let i = 0; i < toplevels.length; i++) {
            const pid = Number(details(toplevels[i]).pid) || 0;
            if (pid > 1 && reasonFor(toplevels[i])) Quickshell.execDetached(Care.signalCommand(pid, false));
        }
    }

    // Play time: the clock runs while a game has the screen; a reminder shows the bar and the island.
    function countPlayTime() {
        if (!root.settings.playTime) {
            if (root.clock.since) root.clock = Care.idleClock();
            heldBreak = null;
            return;
        }
        const clock = Care.advanceClock(root.clock, root.playing, root.now);
        const date = new Date(root.now);
        const due = Care.playReminder(clock, root.care, root.now, { minutes: date.getHours() * 60 + date.getMinutes(), night: Care.nightOf(date) });
        if (due.clock !== root.clock) root.clock = due.clock;
        if (!clock.since) heldBreak = null;
        if (due.reminder && Care.waitsForRound(due.reminder, root.lastRound, root.now))
            heldBreak = { reminder: due.reminder, at: root.now };
        else if (due.reminder)
            showReminder(due.reminder);
        else if (heldBreak)
            releaseBreak();
    }

    // A game left for another window is turned down and, when asked, frozen; it comes back the moment
    // it has the focus. Leaving is acted on after a short pause, so a dialog or a quick look changes
    // nothing; coming back is acted on at once.
    property var wantedBackground: []
    function planBackground(focused) {
        const wanted = root.enabled && (root.settings.awayQuiet || root.settings.awayPause)
            ? Care.backgroundGames(root.games, focused) : [];
        root.wantedBackground = wanted;
        const held = Object.keys(root.background);
        let released = false;
        for (let i = 0; i < held.length; i++) {
            if (!wanted.includes(held[i])) { release(held[i]); released = true; }
        }
        if (wanted.some(where => !root.background[where])) {
            if (!backgroundTimer.running) backgroundTimer.start();
        } else backgroundTimer.stop();
        return released;
    }
    function holdWanted() {
        const wanted = root.wantedBackground;
        for (let i = 0; i < wanted.length; i++) {
            if (!root.background[wanted[i]]) hold(wanted[i]);
        }
    }
    function hold(where) {
        const pid = root.pids[where] || 0;
        if (pid <= 1) return;
        const entry = { pid: pid, saved: [], paused: false };
        const next = Object.assign({}, root.background);
        next[where] = entry;
        root.background = next;
        if (root.settings.awayPause) {
            Quickshell.execDetached(Care.signalCommand(pid, true));
            entry.paused = true;
        }
        if (root.settings.awayQuiet) readAudio(function (text) {
            // Back in the game, or closed, before the streams were read: nothing to lower.
            if (root.background[where] !== entry) return;
            const plan = Care.quietPlan(Care.gameStreams(text, pid));
            entry.saved = plan.saved;
            for (let i = 0; i < plan.commands.length; i++) Quickshell.execDetached(plan.commands[i]);
        });
    }
    function release(where) {
        const entry = root.background[where];
        const next = Object.assign({}, root.background);
        delete next[where];
        root.background = next;
        if (!entry) return;
        if (entry.paused) Quickshell.execDetached(Care.signalCommand(entry.pid, false));
        if (entry.saved.length) readAudio(function (text) {
            const commands = Care.restoreCommands(entry.saved, Care.gameStreams(text, entry.pid));
            for (let i = 0; i < commands.length; i++) Quickshell.execDetached(commands[i]);
        });
    }
    // Everything back at once, without reading first (the shell is going away).
    function releaseAll() {
        const held = Object.keys(root.background);
        for (let i = 0; i < held.length; i++) {
            const entry = root.background[held[i]];
            if (entry.paused) Quickshell.execDetached(Care.signalCommand(entry.pid, false));
            const commands = Care.restoreCommands(entry.saved, null);
            for (let j = 0; j < commands.length; j++) Quickshell.execDetached(commands[j]);
        }
        root.background = ({});
    }
    function readAudio(done) {
        const reader = audioReader.createObject(root, { done: done });
        if (reader) reader.running = true;
    }
    // The island's mouse wheel: shows the next (1) or previous (-1) waiting game.
    function cycle(step) {
        if (root.games.length > 1) root.picked = Rules.stepGame(root.games, root.pickedGame ? root.pickedGame.address : "", step);
    }
    // Brings the game the island shows back to the front.
    function resume() {
        if (!root.pickedGame || !root.hyprland || root.preview || root.safeMode) return;
        const selector = "address:" + root.pickedGame.address;
        root.hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify(selector) + " })", "focuswindow " + selector);
    }

    function enter() {
        leaveTimer.stop();
        if (root.applied) return;
        const top = root.compositor.activeToplevel;
        const own = !!top && address(top) === root.session.address;
        const monitor = root.compositor.focusedMonitor;
        const plan = Rules.enterEffects(root.settings, {
            night: !!root.quickSettings && root.quickSettings.night === true,
            nightAvailable: !!root.quickSettings && root.quickSettings.nightAvailable === true,
            profile: root.power ? root.power.actualProfile : "",
            profiles: root.power ? root.power.profiles : [],
            pid: own ? Number(details(top).pid) || 0 : 0,
            output: monitor ? String(monitor.name || "") : "",
            address: root.session.address
        });
        root.applied = plan;
        root.appliedFor = root.session.address;
        root.appliedOutput = monitor ? String(monitor.name || "") : "";
        if (plan.night) root.quickSettings.toggleNight();
        if (plan.profile) root.power.setProfile("performance");
        if (plan.tearing) Quickshell.execDetached(Rules.tearingWindowCommand(plan.tearing));
        if (plan.adaptiveSync || plan.tearing) {
            syncReader.plan = plan;
            syncReader.running = true;
        }
    }
    function leave() {
        const plan = root.applied;
        if (!plan) return;
        root.applied = null;
        root.appliedFor = "";
        root.appliedOutput = "";
        // Only what is still as the mode left it goes back: a profile or night light the person
        // changed meanwhile is theirs.
        if (plan.night && root.quickSettings && root.quickSettings.night === false) root.quickSettings.toggleNight();
        if (plan.profile && root.power && root.power.actualProfile === "performance") root.power.setProfile(plan.profile);
        restoreSync();
    }
    function restoreSync() {
        const changes = root.syncApplied;
        root.syncApplied = null;
        if (!changes) return;
        // Detached, so the options come back even when the shell is quitting.
        const commands = Rules.syncCommands(changes, !!root.compositor.usingLua, true);
        for (let i = 0; i < commands.length; i++) Quickshell.execDetached(commands[i]);
    }
    function moveToPlaySpace() {
        if (!root.settings.playSpace || !root.hyprland) return;
        const top = root.compositor.activeToplevel;
        if (!top || address(top) !== root.session.address || !top.workspace) return;
        const taken = [];
        const workspaces = root.compositor.workspaces.values;
        for (let i = 0; i < workspaces.length; i++) taken.push(String(workspaces[i].id));
        const move = Rules.playSpaceMove({ address: root.session.address, workspaceId: String(top.workspace.id) }, taken);
        if (!move) return;
        root.route = { address: root.session.address, workspaceId: move.workspaceId, sourceWorkspaceId: move.sourceWorkspaceId };
        root.hyprland.dispatch(move.lua, move.legacy);
    }
    function finish(ended) {
        const back = Rules.playSpaceReturn(root.route && root.route.address === ended.address ? root.route : null,
            root.compositor.focusedWorkspace ? String(root.compositor.focusedWorkspace.id) : "");
        root.route = null;
        if (back && root.hyprland) root.hyprland.dispatch(back.lua, back.legacy);
        const played = Math.max(0, Math.floor((Date.now() - ended.since) / 1000));
        if (root.settings.playTime && played >= 60) root.sessionEnded(ended.title, played);
    }

    property var lastSession: Rules.idleGame()
    onSessionChanged: {
        const before = root.lastSession;
        root.lastSession = root.session;
        // A game taking the screen is the one the island shows next.
        if (root.session.address !== before.address) root.picked = "";
        if (root.session.phase === "playing") {
            const fresh = before.phase === "idle" || before.address !== root.session.address;
            if (fresh && before.phase !== "idle") finish(before);
            if (fresh) {
                // Another game took the screen: its own process and window get the effects.
                if (root.applied && root.appliedFor !== root.session.address) root.leave();
            }
            enter();
            if (fresh) moveToPlaySpace();
        } else if (root.session.phase === "idle") {
            // The display effects stay while the game is open, also in the background, so Alt+Tab
            // never switches a display mode. They go a moment after the game closed.
            if (root.applied) leaveTimer.restart();
            if (before.phase !== "idle") finish(before);
        }
    }
    onSettingsChanged: {
        Identification.configureGameRules(root.settings.rules);
        Qt.callLater(root.look);
    }
    onEnabledChanged: Qt.callLater(root.look)

    property Timer leaveTimer: Timer {
        interval: 1500
        onTriggered: if (root.session.phase === "idle") root.leave()
    }
    property Timer backgroundTimer: Timer {
        interval: 1500
        onTriggered: root.holdWanted()
    }
    property Timer reminderTimer: Timer {
        interval: 8000
        onTriggered: root.reminding = false
    }
    // The independent stay-on/hold subscription (Services.qml shares the read with the island).
    readonly property bool downloadsWanted: enabled && helpersDir !== "" && (settings.stayOn || settings.holdBackground)
    onDownloadsWantedChanged: if (!downloadsWanted) downloads = { steam: false, downloading: [] }
    function acceptDownloadSample(text) {
        const next = Care.parseDownloads(text);
        if (JSON.stringify(next) !== JSON.stringify(downloads)) downloads = next;
    }
    // Keeps the computer from going to sleep while a game is open or Steam downloads.
    property Process sleepBlock: Process {
        command: ["systemd-inhibit", "--what=sleep", "--who=Pentad",
            "--why=" + (root.stayOnReason === "download" ? "Steam is downloading" : "A game is open"), "--mode=block", "sleep", "infinity"]
        running: root.settings.stayOn && root.stayOnReason !== ""
    }
    property Component audioReader: Component {
        Process {
            id: reader
            property var done: null
            command: Care.audioReadCommand
            stdout: StdioCollector {
                id: audioOut
            }
            stderr: StdioCollector {}
            onExited: function (code) {
                if (code === 0 && typeof reader.done === "function") reader.done(audioOut.text);
                reader.destroy();
            }
        }
    }
    property Timer ticker: Timer {
        interval: 1000
        repeat: true
        running: root.session.phase !== "idle" || root.games.length > 0 || Object.keys(root.background).length > 0
        onTriggered: root.look()
    }
    property Connections activeWindow: Connections {
        target: root.enabled ? root.compositor : null
        function onActiveToplevelChanged() { Qt.callLater(root.look); }
    }
    property Connections fullscreen: Connections {
        target: root.enabled ? root.hyprland : null
        function onActiveFullscreenChanged() { Qt.callLater(root.look); }
    }
    property Connections windows: Connections {
        target: root.preview || root.safeMode ? null : root.compositor.toplevels
        function onValuesChanged() { Qt.callLater(root.look); }
    }
    // Keeps the screen awake for as long as the game has it.
    property Process awake: Process {
        command: ["systemd-inhibit", "--what=idle", "--who=Pentad", "--why=Game mode", "--mode=block", "sleep", "infinity"]
        running: root.playing && !!root.applied && root.applied.awake === true
    }
    // Reads VRR and allow_tearing, then changes what is off. A session that ended while it read
    // changes nothing.
    property Process syncReader: Process {
        property var plan: null
        command: Rules.syncReadCommand
        stdout: StdioCollector {
            id: syncOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            const plan = root.syncReader.plan;
            root.syncReader.plan = null;
            if (code !== 0 || !plan || root.applied !== plan || root.syncApplied) return;
            const changes = Rules.syncChanges(plan, Rules.parseSyncOptions(syncOut.text));
            if (!changes.vrr && !changes.tearing) return;
            root.syncApplied = changes;
            const commands = Rules.syncCommands(changes, !!root.compositor.usingLua);
            for (let i = 0; i < commands.length; i++) Quickshell.execDetached(commands[i]);
        }
    }
    // Holds GameMode for the game's process while the session plays (Rules.gamemodeCommand).
    property Process boost: Process {
        command: root.applied && root.applied.gamemode ? Rules.gamemodeCommand(root.applied.gamemode) : []
        running: !!root.applied && root.applied.gamemode > 0
    }
    // Holds the limits on background services until the game closes (Care.limitsCommand). A share
    // changed meanwhile ends the holder, and the next one starts with it.
    // The command is empty until the holder may run, so it never starts with the share before.
    property int limiterShare: 0
    readonly property int limiterWanted: root.applied && root.limiterShare === root.care.backgroundShare ? root.limiterShare : 0
    property Process limiter: Process {
        command: Care.limitsCommand(root.helpersDir, root.limiterWanted, root.applied ? root.applied.pid : 0)
        running: root.limiterWanted > 0
        onRunningChanged: if (!running) root.limiterShare = root.care.backgroundShare
    }
    function followShare() {
        if (!limiter.running) limiterShare = care.backgroundShare;
    }
    onCareChanged: followShare()
    property FileView stateFile: FileView {
        readonly property string runtime: root.preview || root.safeMode ? "" : Quickshell.env("XDG_RUNTIME_DIR") || ""
        path: runtime !== "" ? runtime + "/" + Rules.gameStateFile : ""
        blockWrites: true
        printErrors: false
    }
    function publish() {
        if (stateFile && stateFile.path !== "") stateFile.setText(Rules.gameStateText(presence, Quickshell.processId));
    }
    Component.onCompleted: {
        publish();
        followShare();
        Identification.configureGameRules(root.settings.rules);
        Qt.callLater(root.look);
    }
    Component.onDestruction: {
        if (stateFile.path !== "") stateFile.setText(Rules.gameStateText("none", Quickshell.processId));
        releaseAll();
        leave();
    }
}
