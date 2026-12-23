import QtQuick
import Quickshell
import qs.theme
import '../../logic/clock.mjs' as ClockLogic
import '../../logic/island-activities.mjs' as IslandLogic
import '../../logic/tool-feedback.mjs' as Feedback
import '../../logic/jobs.mjs' as JobsLogic
import '../../logic/game-adapters.mjs' as AdapterLogic
import '../../logic/wifi-code.mjs' as WifiCode

Scope {
    id: root
    required property var services
    required property string outputId
    required property bool recordingVisible
    required property var text
    required property var plural

    signal transientArrived()
    readonly property var timerState: services.activity.timerState
        || ClockLogic.idleTimerState()
    readonly property bool timerRunning: ['running', 'paused', 'finished'].indexOf(timerState.status) >= 0
    // Activities besides music (a recording, screen sharing, the timer, file jobs and passing events such
    // as a charger or a headset connecting) take the island in the order logic/island-activities.mjs sets.
    readonly property var desktopState: services.desktop ? services.desktop.state : null
    readonly property bool areaRecording: !!desktopState && desktopState.kind === 'ready' && desktopState.value.recording === true
    // A recording of the whole game (services.instantReplay), shown and stopped like a screen recording.
    readonly property var gameCapture: services.instantReplay || null
    readonly property bool gameRecording: !!gameCapture && gameCapture.recording === true
    readonly property bool recording: areaRecording || gameRecording
    property double areaRecordingSince: 0
    readonly property double recordingSince: gameRecording && !areaRecording ? (gameCapture.recordingSince || Date.now()) : areaRecordingSince
    readonly property string recordingSource: gameRecording && !areaRecording ? 'game' : 'screen'
    readonly property string recordingAudio: areaRecording ? String(desktopState.value.recordingAudio || '')
        : gameRecording && gameCapture.settings ? (gameCapture.settings.audio ? 'system' : 'none') : ''
    onAreaRecordingChanged: { areaRecordingSince = areaRecording ? Date.now() : 0; activityNow = Date.now() }
    onGameRecordingChanged: activityNow = Date.now()
    readonly property bool screenShare: !!services.hyprland && services.hyprland.screencasting === true
    // A meeting from the calendars about to start or in its first minutes (logic/meetings.mjs); earlier the bar's chip shows it.
    readonly property var meeting: services.calendars && services.calendars.meeting && services.calendars.meeting.phase === 'live'
        ? services.calendars.meeting : null
    readonly property int fileJobs: services.fileTools ? services.fileTools.activeCount : 0
    // Sidebar tool jobs (services.jobs): the island names the job and fills its ring, and shows the
    // result for a moment when one ends. Pressing it opens the Activity feed.
    readonly property var jobs: services.jobs || null
    readonly property var jobsActivity: jobs ? JobsLogic.islandJobs(jobs.jobs, jobs.progress, text, plural) : null
    Connections {
        target: root.jobs
        ignoreUnknownSignals: true
        function onJobFinished(jobId) {
            root.showTransient(IslandLogic.toolResultEvent(JobsLogic.finishedNotice(root.jobs.find(jobId), root.text, root.plural), 'jobs'));
        }
    }
    // A saved recording opens in the person's video player; a game clip opens in the clip editor.
    function openFile(path) {
        transientActivity = null;
        activityNow = Date.now();
        Quickshell.execDetached(['xdg-open', path]);
    }
    function editClip(path) {
        transientActivity = null;
        activityNow = Date.now();
        gameCapture.openEditor(path);
    }
    function openActivity() {
        if (services.toolWorkspace) services.toolWorkspace.showActivity();
        if (services.popups) services.popups.open('left', outputId);
        if (jobs) jobs.markSeen();
    }
    // Finished results nobody looked at: a dot on the idle logo, "!" while one failed. Opening the
    // Tools panel on its Activity feed counts as looking.
    readonly property var unseen: jobs && jobs.unseen ? jobs.unseen : ({ count: 0, failed: 0 })
    readonly property bool activityInView: !!services.popups && services.popups.isOpen('left', outputId)
        && !!services.toolWorkspace && services.toolWorkspace.selectedTool === ''
    onActivityInViewChanged: if (activityInView && jobs) jobs.markSeen()
    onUnseenChanged: if (activityInView && jobs && unseen.count > 0) jobs.markSeen()
    readonly property var focusSessions: services.focusSessions || null
    readonly property var focusActivity: focusSessions && focusSessions.phase !== 'idle'
        ? { phase: focusSessions.phase, remainingSeconds: focusSessions.remaining,
            totalSeconds: focusSessions.session ? (focusSessions.session.endsAt - focusSessions.session.startedAt) / 1000 : 0 } : null
    // Games left in the background (services.gameMode): the island names one and leads back to it; with
    // several, the mouse wheel goes through them.
    readonly property var gameMode: services.gameMode || null
    // A game played on another screen shows here too, so a second monitor says a game is on.
    readonly property bool gameElsewhere: !!gameMode && gameMode.phase === 'playing' && !!gameMode.playingOn
        && gameMode.playingOn !== outputId
    // The interface language, for the names of the numbers a game adapter keeps.
    readonly property string language: services.i18n ? services.i18n.language : ''
    readonly property var gameActivity: gameMode && gameMode.phase !== 'playing' && gameMode.pickedGame
        ? { title: gameMode.pickedGame.title, elapsedSeconds: gameMode.pickedElapsed,
            position: gameMode.pickedIndex + 1, count: gameMode.games.length, waiting: gameMode.waiting,
            stats: gameHub && typeof gameHub.statsFor === 'function' ? AdapterLogic.statLines(gameHub.statsFor(gameMode.pickedGame), language) : [] }
        : gameElsewhere ? { title: gameMode.title, elapsedSeconds: gameMode.elapsed, position: 1, count: 1, waiting: 0 } : null
    // What waited while the game had the screen, until the notification center is opened.
    readonly property var missedActivity: gameMode && gameMode.missed
        ? Object.assign({ played: gameMode.missedPlayed }, gameMode.missed) : null
    readonly property bool centerInView: !!services.popups && services.popups.isOpen('right', outputId)
    onCenterInViewChanged: if (centerInView && gameMode && missedActivity) gameMode.clearMissed()
    function openMissed() {
        if (services.popups) services.popups.open('right', outputId);
        if (gameMode) gameMode.clearMissed();
    }
    Connections {
        target: root.gameMode
        ignoreUnknownSignals: true
        function onReminded(kind, played) { root.showTransient(IslandLogic.gameReminderEvent(kind, played)); }
        // The summary after a game says the same and more, when it is on.
        function onSessionEnded(title, played) {
            if (!root.gameHub || !root.gameHub.settings.summary) root.showTransient(IslandLogic.gamePlayedEvent(title, played));
        }
    }
    // Each game's summary when it closes, and Steam's downloads (services.gameHub).
    readonly property var gameHub: services.gameHub || null
    Connections {
        target: root.gameHub
        ignoreUnknownSignals: true
        function onSummaryReady(summary) {
            root.showTransient(IslandLogic.gameSummaryEvent(Object.assign({}, summary, { stats: AdapterLogic.statLines(summary.stats, root.language) })));
        }
        function onWeekReady(recap) { root.showTransient(IslandLogic.gameWeekEvent(recap)); }
        function onFriendsStarted(event) { root.showTransient(event); }
    }
    Connections {
        target: root.services.gameDiagnostics || null
        ignoreUnknownSignals: true
        function onCopied(card) { root.showTransient(IslandLogic.toolResultEvent({ tone: 'success', title: root.text('Report copied'), detail: card && card.title ? card.title : '' })); }
    }
    // A game that crashed or stuttered, until its card is dismissed (services.gameDiagnostics).
    readonly property var gameReports: services.gameDiagnostics && Array.isArray(services.gameDiagnostics.cards) ? services.gameDiagnostics.cards : []
    readonly property var battery: services.power && services.power.state.kind === 'ready' ? services.power.state.value.battery : null
    property var lastBattery: null
    onBatteryChanged: {
        showTransient(IslandLogic.chargingEvent(lastBattery, battery) || IslandLogic.lowBatteryEvent(lastBattery, battery));
        lastBattery = battery;
    }
    readonly property var quickSettingsState: services.quickSettings ? services.quickSettings.state : null
    readonly property var bluetoothDevices: !!quickSettingsState && quickSettingsState.kind === 'ready'
        ? quickSettingsState.value.bluetoothDevices || [] : null
    property var lastBluetoothDevices: null
    onBluetoothDevicesChanged: {
        showTransient(IslandLogic.deviceEvent(lastBluetoothDevices, bluetoothDevices));
        lastBluetoothDevices = bluetoothDevices;
    }
    // Gamepads, over USB too (services.gamepad reads them for the shell's own controls).
    readonly property var gamepads: services.gamepad && services.gamepad.listed
        ? IslandLogic.gamepadDevices(services.gamepad.connected, bluetoothDevices) : null
    property var lastGamepads: null
    onGamepadsChanged: {
        showTransient(IslandLogic.deviceEvent(lastGamepads, gamepads));
        lastGamepads = gamepads;
    }
    // A capture tool at work after its area was chosen, then its result for a moment (logic/tool-feedback.mjs).
    readonly property string toolWorking: !!desktopState && desktopState.kind === 'ready' ? desktopState.value.toolWorking || '' : ''
    // A network from a scanned Wi-Fi code being joined after the island was pressed.
    property string joiningWifi: ''
    // New colours on their way: a wallpaper sampled for its accent, the theme being saved, a recoloured
    // wallpaper being made, the surfaces taking their pictures before the fade. A fast machine is done
    // before the island would move, so only a change that lasts shows.
    readonly property bool recolorBusy: (!!services.wallpaper && services.wallpaper.recoloring === true)
        || (!!services.config && !!services.config.writing && services.config.writing.theme > 0) || Theme.pendingConfig !== null
    property bool recoloring: false
    onRecolorBusyChanged: {
        if (recolorBusy) recolorDelay.restart();
        else { recolorDelay.stop(); recoloring = false; }
    }
    Timer {
        id: recolorDelay
        interval: 600
        onTriggered: root.recoloring = root.recolorBusy
    }
    Connections {
        target: root.services.desktop || null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            root.showTransient(IslandLogic.toolResultEvent(Feedback.feedbackFor(kind, result, root.text, root.plural)));
        }
    }
    // A long screenshot while it is taken; its failures come back as a passing result.
    readonly property var longCapture: services.longCapture && services.longCapture.busy
        ? { phase: services.longCapture.phase, height: services.longCapture.pictureHeight, misses: services.longCapture.misses } : null
    Connections {
        target: root.services.longCapture || null
        ignoreUnknownSignals: true
        function onFinished(result) {
            root.showTransient(IslandLogic.toolResultEvent(Feedback.feedbackFor('long', result, root.text, root.plural)));
        }
    }
    Connections {
        target: root.services.screenshot || null
        ignoreUnknownSignals: true
        function onExported(closeAfter) {
            if (closeAfter) root.showTransient(IslandLogic.toolResultEvent(Feedback.exportFeedback(root.services.screenshot.lastExport, root.text)));
        }
    }
    property var transientActivity: null
    property double activityNow: Date.now()
    // Build the processes once per island. Only a recording needs the clock here; passing notices
    // and widget placement affect the compact island, not the processes published to the panel.
    readonly property var panelActivities: IslandLogic.islandProcesses({ now: recording ? activityNow : 0,
        recording: recording, recordingSince: recordingSince, recordingSource: recordingSource, recordingAudio: recordingAudio, tool: toolWorking || (joiningWifi ? 'wifi-join' : ''), recoloring: recoloring, screenShare: screenShare, meeting: meeting,
        focus: focusActivity, game: gameActivity, missed: missedActivity, timerVisible: timerRunning, timer: timerState, fileJobs: fileJobs, jobs: jobsActivity,
        downloads: gameHub ? gameHub.downloadActivity : null, reports: gameReports, longCapture: longCapture })
    readonly property var liveActivities: IslandLogic.compactIslandActivities(panelActivities, transientActivity, activityNow, kindsElsewhere)
    function publishProcesses() {
        if (services.activity && services.activity.processes !== undefined)
            services.activity.processes = panelActivities;
    }
    // Focus and the timer, downloads and file jobs have bar widgets of their own; while one is placed,
    // what it shows stays off the island.
    readonly property var kindsElsewhere: services.config && services.config.documents && services.config.documents.layout
        ? IslandLogic.kindsElsewhere(services.config.documents.layout.widgets) : []

    function showTransient(event) {
        if (!event) return;
        activityNow = Date.now();
        transientActivity = IslandLogic.transientFrom(event, activityNow);
        transientEnd.interval = IslandLogic.transientMs(event);
        transientEnd.restart();
        transientArrived();
    }
    Timer {
        id: transientEnd
        interval: IslandLogic.TRANSIENT_MS
        onTriggered: { root.transientActivity = null; root.activityNow = Date.now() }
    }
    Timer {
        interval: 1000
        running: root.recordingVisible
        repeat: true
        onTriggered: root.activityNow = Date.now()
    }

    function joinWifi(code) {
        transientActivity = null;
        joiningWifi = code.ssid;
        services.network.connectCode(code, function(result) {
            root.joiningWifi = '';
            root.showTransient(IslandLogic.toolResultEvent(result.ok
                ? { tone: 'success', title: root.text('Connected to {name}', { name: code.ssid }), detail: '' }
                : { tone: 'error', title: root.text(WifiCode.wifiConnectProblem(result.reason)), detail: code.ssid }));
        });
    }

    function cycleGames(offset) {
        gameMode.cycle(offset);
    }

    function activate(activity) {
        const kind = activity ? activity.kind : '';
        if (kind === 'recording' && gameRecording && !areaRecording) gameCapture.toggleRecording();
        else if (kind === 'recording' && services.desktop) services.desktop.command('record');
        else if (kind === 'long-capture' && services.longCapture) services.longCapture.finish();
        else if ((kind === 'focus' || kind === 'focus-break') && focusSessions) focusSessions.stop();
        else if (kind === 'game' && gameMode) gameMode.resume();
        // The link was checked to be https on a known meeting host (logic/meetings.mjs).
        else if (kind === 'meeting' && meeting && meeting.link) Quickshell.execDetached(['xdg-open', meeting.link.url]);
        else if (IslandLogic.opensNotifications(activity)) openMissed();
        else if (IslandLogic.opensCaptures(activity) && gameCapture) { transientActivity = null; gameCapture.openOverlay(''); }
        else if (kind === 'game-week' && gameHub) { transientActivity = null; gameHub.showWeek(); }
        else if (kind === 'game-friends' && gameHub) { transientActivity = null; gameHub.openFriend(activity.id); }
        else if (IslandLogic.joinableWifi(activity) && services.network && !joiningWifi) joinWifi(IslandLogic.joinableWifi(activity));
        else if (IslandLogic.editablePath(activity) && gameCapture) editClip(IslandLogic.editablePath(activity));
        else if (IslandLogic.openablePath(activity)) openFile(IslandLogic.openablePath(activity));
        else if (IslandLogic.opensActivity(activity)) openActivity();
        else return false;
        return true;
    }
}
