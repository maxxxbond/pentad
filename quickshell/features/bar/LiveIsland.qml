import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.theme
import '../media'
import '../center'
import '../../logic/media.mjs' as MediaLogic
import '../../logic/playback-clock.mjs' as PlaybackClock
import '../../logic/lyrics.mjs' as LyricsLogic
import '../../logic/clock.mjs' as ClockLogic
import '../../logic/artwork.mjs' as Artwork
import '../../logic/island-activities.mjs' as IslandLogic
import '../../logic/center-panel.mjs' as CenterLogic
import '../../logic/tool-feedback.mjs' as Feedback
import '../../logic/jobs.mjs' as JobsLogic

Item {
    id: root
    required property var services
    property string outputId: ''
    property string consumerId: 'island:' + outputId
    property bool initialized: false
    property var acquiredServices: null
    property string acquiredConsumerId: ''
    readonly property var mediaState: services.media.state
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
    // result for a moment when one ends. Pressing it opens the Activity list.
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
    // Tools panel on its Activity list counts as looking.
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
    readonly property var gameActivity: gameMode && gameMode.phase !== 'playing' && gameMode.pickedGame
        ? { title: gameMode.pickedGame.title, elapsedSeconds: gameMode.pickedElapsed,
            position: gameMode.pickedIndex + 1, count: gameMode.games.length, waiting: gameMode.waiting }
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
        function onSummaryReady(summary) { root.showTransient(IslandLogic.gameSummaryEvent(summary)); }
    }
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
    Connections {
        target: root.services.screenshot || null
        ignoreUnknownSignals: true
        function onExported(closeAfter) {
            if (closeAfter) root.showTransient(IslandLogic.toolResultEvent(Feedback.exportFeedback(root.services.screenshot.lastExport, root.text)));
        }
    }
    property var transientActivity: null
    property double activityNow: Date.now()
    readonly property var liveActivities: IslandLogic.islandActivities({ now: activityNow, transient: transientActivity,
        recording: recording, recordingSince: recordingSince, recordingSource: recordingSource, recordingAudio: recordingAudio, tool: toolWorking, recoloring: recoloring, screenShare: screenShare, meeting: meeting,
        focus: focusActivity, game: gameActivity, missed: missedActivity, timerVisible: timerRunning, timer: timerState, fileJobs: fileJobs, jobs: jobsActivity,
        downloads: gameHub ? gameHub.downloadActivity : null, elsewhere: kindsElsewhere })
    // The island's panel lists every process, also those a bar widget shows (logic/center-panel.mjs
    // centerProcesses picks and orders them); passing notices stay on the island.
    readonly property var panelActivities: IslandLogic.islandActivities({ now: activityNow,
        recording: recording, recordingSince: recordingSince, recordingSource: recordingSource, recordingAudio: recordingAudio, tool: toolWorking, recoloring: recoloring, screenShare: screenShare, meeting: meeting,
        focus: focusActivity, game: gameActivity, missed: missedActivity, timerVisible: timerRunning, timer: timerState, fileJobs: fileJobs, jobs: jobsActivity,
        downloads: gameHub ? gameHub.downloadActivity : null })
    function publishProcesses() {
        if (services.activity && services.activity.processes !== undefined)
            services.activity.processes = panelActivities;
    }
    onPanelActivitiesChanged: publishProcesses()
    // Focus and the timer, downloads and file jobs have bar widgets of their own; while one is placed,
    // what it shows stays off the island.
    readonly property var kindsElsewhere: services.config && services.config.documents && services.config.documents.layout
        ? IslandLogic.kindsElsewhere(services.config.documents.layout.widgets) : []
    // The island has two places: the main island and a small bubble beside it. Music keeps the main
    // island and the most important activity becomes the bubble; without music the first activity is the
    // main island and the next one the bubble (logic/island-activities.mjs islandSlots).
    readonly property bool musicReady: mediaState.kind === 'ready' && !!mediaState.value.current
    readonly property var liveSlots: IslandLogic.islandSlots(liveActivities, musicReady)
    // While the pointer rests on the island, a new activity waits instead of reshaping the island under
    // the click: the island keeps what it showed, the bubble included, and swells as if pressed from
    // inside; the change lands once the pointer leaves. Ticking numbers (time, percent) still update.
    property var heldSlots: null
    property bool holding: false
    onIslandHoveredChanged: {
        holding = islandHovered;
        heldSlots = islandHovered ? liveSlots : null;
        if (!islandHovered) hoverPart = '';
    }
    // Nothing is held until heldSlots is set: between the two assignments above, holding is already true.
    readonly property bool changeWaiting: holding && heldSlots !== null && IslandLogic.slotsKey(liveSlots) !== IslandLogic.slotsKey(heldSlots)
    // The held slots keep their shape; their numbers come from the live ones while the shape matches.
    readonly property var slots: !changeWaiting ? liveSlots : heldSlots
    readonly property var activity: slots.main
    readonly property var sideActivity: slots.side
    readonly property var activityView: IslandLogic.activityPresentation(activity, text, plural)
    readonly property var sideView: IslandLogic.activityPresentation(sideActivity, text, plural)
    readonly property var player: !activity && mediaState.kind === 'ready' ? mediaState.value.current : null
    readonly property bool pill: !!player || !!activity
    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source }
    function plural(count, one, other, args) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, args)
            : (count === 1 ? one : other).replace('{count}', count);
    }
    function showTransient(event) {
        if (!event) return;
        activityNow = Date.now();
        transientActivity = IslandLogic.transientFrom(event, activityNow);
        transientEnd.interval = IslandLogic.transientMs(event);
        transientEnd.restart();
        if (!Motion.reducedMotion && !holding) arrival.restart();
    }
    // A passing event lands with a small nudge of the island, so the eye catches it.
    property real arrivalScale: 1
    SequentialAnimation {
        id: arrival
        NumberAnimation { target: root; property: 'arrivalScale'; to: 1.06; duration: Motion.fastEffects / 2; easing.type: Motion.easeEnter }
        PentadSpatialAnimation { target: root; property: 'arrivalScale'; to: 1 }
    }
    Timer {
        id: transientEnd
        interval: IslandLogic.TRANSIENT_MS
        onTriggered: { root.transientActivity = null; root.activityNow = Date.now() }
    }
    Timer {
        interval: 1000
        running: root.visible && ((!!root.activity && root.activity.kind === 'recording')
            || (!!root.sideActivity && root.sideActivity.kind === 'recording'))
        repeat: true
        onTriggered: root.activityNow = Date.now()
    }
    readonly property bool playing: !!player && player.playback === 'playing'
    readonly property var players: mediaState.kind === 'ready' ? mediaState.value.players || [] : []
    readonly property bool canCycle: !!player && players.length > 1
    readonly property int playerIndex: player ? players.findIndex(function(item) { return item.id === player.id }) : -1
    // Source switching feedback: the track slides in from the scroll direction and the
    // artist line names the new source for a moment.
    property int switchDirection: 1
    property real switchProgress: 1
    property real wheelPending: 0
    readonly property bool sourceHintVisible: sourceHint.running && canCycle
    readonly property bool karaoke: services.activity.karaoke && !!player
    readonly property bool menuOpen: services.popups.isOpen('activity', outputId)
    // The notch: while the island's panel is open the island widens to the panel's width (the panel says
    // it on services.activity.notchWidth) and holds the row of what runs now; the panel hangs from it as
    // one shape. The bubble joins the row, so it folds away.
    readonly property real askedNotchWidth: services.activity && services.activity.notchWidth > 0 ? services.activity.notchWidth : 0
    property real notchWidth: 0
    onAskedNotchWidthChanged: if (askedNotchWidth > 0) notchWidth = askedNotchWidth
    readonly property bool notchOpen: menuOpen && askedNotchWidth > 0 && !expanded
    property real notchProgress: notchOpen ? 1 : 0
    Behavior on notchProgress { PentadSpatialAnimation {} }
    readonly property bool musicAvailable: !!player || !(services.config && services.config.documents.interface
        && services.config.documents.interface.idlePlayer === false)
    // Important notifications (logic/important.mjs): their light is the island's last cell and the
    // notch row's last item; a press on it opens their scene.
    readonly property var importantLight: services.notifications && services.notifications.importantLight
        ? services.notifications.importantLight : null
    readonly property bool importantHidden: !!services.notifications && services.notifications.importantHidden === true
    readonly property var notchTabs: CenterLogic.notchTabs(panelActivities, musicAvailable, importantLight)
    readonly property string notchScene: CenterLogic.notchScene(notchTabs, services.activity ? services.activity.scene || '' : '')
    readonly property var lyricsState: services.lyrics.state
    readonly property var lines: lyricsState.kind === 'ready' ? lyricsState.value.lines : []
    readonly property bool expanded: karaoke && lines.length > 0 && !menuOpen
    // The karaoke overhang lives in its own layer surface on the bar's layer: Hyprland gave the bar
    // no pointer below its 40 px, however tall the surface and its input mask were. It is not an
    // xdg popup, because Hyprland draws popups above every layer, the screenshot overlay included.
    readonly property var inputRegion: null
    readonly property alias overhangSurface: expandedSurface
    readonly property alias overhangRegion: contourRegion
    // 0 is the resting pill, 1 the karaoke overhang. One value drives the island width, the overhang
    // depth and the cross-fade, so the island and the overhang grow as one shape.
    property real expandProgress: expanded ? 1 : 0
    Behavior on expandProgress { PentadSpatialAnimation {} }
    // Karaoke is a small notch: the song's item in the bar is a tab, and a card hangs from it with the
    // line being sung and the next one, in the cover's colour, inside the bar's colour (the same two
    // layers and outline as the centre's notch, continuous-corners.mjs notchGeometry).
    readonly property real karaokeCardWidth: 352
    readonly property real expandedWidth: karaokeCardWidth + 2 * (Metrics.attachedShoulder + Metrics.activityPadding)
    // The tab's top in the overhang window (the island's place in the bar) and the card's top under it.
    readonly property real karaokeTabTop: (barHeight - CenterLogic.TAB_HEIGHT) / 2
    readonly property real karaokeCardTop: karaokeTabTop + CenterLogic.TAB_HEIGHT + CenterLogic.NOTCH_GAP
    // The card holds the two lines, and grows to hold the player while the pointer is on it.
    readonly property real karaokeLinesHeight: karaokeNotch.linesHeight
    readonly property real karaokeCardHeight: karaokeLinesHeight + (karaokeNotch.focusHeight - karaokeLinesHeight) * hoverProgress
    readonly property real barHeight: services.config.documents.layout.barHeight
    // The pointer crosses from the bar surface to the overhang surface at the bar's bottom edge; the
    // short grace keeps that crossing from reading as a leave.
    readonly property bool pointerInside: hover.hovered || expandedHover.hovered || dropHover.hovered || sideHover.hovered
    property bool islandHovered: false
    onPointerInsideChanged: {
        if (pointerInside) { hoverGrace.stop(); islandHovered = true; }
        else if (expanded || dropProgress > 0) hoverGrace.restart();
        else islandHovered = false;
    }
    Timer { id: hoverGrace; interval: 120; onTriggered: root.islandHovered = root.pointerInside }
    // Which place the pointer is on: 'main', 'side', or '' off the island. On the card below the bar it
    // stays with the place the card belongs to.
    property string hoverPart: ''
    readonly property string pointerPart: sideHover.hovered ? 'side' : hover.hovered || expandedHover.hovered ? 'main'
        : dropHover.hovered ? shownDropOwner : ''
    onPointerPartChanged: if (pointerPart) hoverPart = pointerPart
    // A place with the keyboard (the bar's Focus the bar, Super+F2) counts as one under the pointer,
    // so its card drops for the keyboard too.
    property string keyPart: ''
    readonly property bool mainHovered: (islandHovered && hoverPart === 'main') || keyPart === 'main'
    readonly property bool sideHovered: (islandHovered && hoverPart === 'side') || keyPart === 'side'
    function keyFocus(part, focused) {
        if (focused) keyPart = part;
        else if (keyPart === part) keyPart = '';
    }
    // Keys on a place of the island while the bar has the keyboard. Left and Right step between the
    // places (BarFace). Enter runs the card's action when the card has one, else does what a click does;
    // Space always does what a click does; the menu key (or Shift+F10) opens the island's menu.
    function keyPress(event, part) {
        const view = part === 'side' ? sideView : activityView;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            press(Qt.LeftButton, part, !!view && !!view.action);
        } else if (event.key === Qt.Key_Space) {
            press(Qt.LeftButton, part);
        } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            press(Qt.RightButton, part);
        } else {
            return;
        }
        event.accepted = true;
    }
    property real hoverProgress: mainHovered ? 1 : 0
    Behavior on hoverProgress { PentadEffectsAnimation {} }
    readonly property real renderedHeight: implicitHeight
    // Where the island sits in its window. Reading every ancestor's position makes this follow the bar's
    // relayout: expanding widens the island and the bar recentres it.
    readonly property point windowOrigin: {
        let offsets = 0;
        for (let item = root; item; item = item.parent) offsets += item.x + item.y;
        return isFinite(offsets) ? root.mapToItem(null, 0, 0) : Qt.point(0, 0);
    }
    readonly property real overhangHeight: karaokeCardTop + Math.max(karaokeLinesHeight, karaokeNotch.focusHeight) + Metrics.activityPadding
    readonly property real karaokeShownHeight: karaokeCardTop + karaokeCardHeight + Metrics.activityPadding
    readonly property var playbackClock: PlaybackClock.createPlaybackClock()
    property double now: Date.now()
    readonly property real position: playbackClock.at(now) / 1000000
    readonly property int lineIndex: LyricsLogic.activeLyric(lines, position + services.lyrics.offsetMs / 1000)
    readonly property int gap: LyricsLogic.lyricGapSeconds(lines, position, services.lyrics.offsetMs)
    // The card that drops below the bar: a passing event or result shows in it for its moment, and
    // hovering the compact island shows the activity in it. Karaoke owns the overhang while it runs.
    // The card belongs to the main island or to the bubble: the one under the pointer, else the one with
    // a passing event.
    readonly property bool transientShown: !!activity && activity.until !== undefined
    readonly property bool sideTransient: !!sideActivity && sideActivity.until !== undefined
    // An activity the island says in full (a device that connected) needs no card.
    // Only an activity with something new to say or do grows a capsule; the rest stay in the bar.
    readonly property bool mainDrops: !!activityView && activityView.inline !== true && activityView.drops === true
    readonly property bool sideDrops: !!sideView && sideView.inline !== true && sideView.drops === true
    readonly property string dropOwner: expanded || notchOpen ? ''
        : sideHovered && sideDrops ? 'side'
        : mainHovered && mainDrops ? 'main'
        : transientShown && mainDrops ? 'main'
        : sideTransient && sideDrops ? 'side' : ''
    readonly property var dropActivity: dropOwner === 'side' ? sideActivity : dropOwner === 'main' ? activity : null
    readonly property var dropView: dropOwner === 'side' ? sideView : dropOwner === 'main' ? activityView : null
    property var shownDrop: null
    property string shownDropOwner: ''
    onDropViewChanged: {
        if (dropView) {
            const key = dropOwner + ':' + IslandLogic.activityKey(dropActivity);
            shownDrop = dropView;
            shownDropKey = key;
            shownDropOwner = dropOwner;
        }
    }
    property string shownDropKey: ''
    property real dropProgress: dropView ? 1 : 0
    Behavior on dropProgress { PentadSpatialAnimation {} }
    onDropProgressChanged: if (dropProgress <= 0 && !dropView) { shownDrop = null; shownDropKey = ''; shownDropOwner = '' }
    // Where the card hangs from: the middle and width of its place in the island.
    readonly property real dropAnchorWidth: shownDropOwner === 'side' ? sideWidth : mainWidth
    readonly property real dropAnchorCentre: shownDropOwner === 'side' ? sideX + sideWidth / 2 : mainX + mainWidth / 2
    readonly property real dropBodyHeight: dropCard.implicitHeight
    // The capsule is a little wider than the island it grows from, so its shoulders reach past it.
    readonly property real dropShoulder: Metrics.space4
    readonly property real dropSurfaceWidth: Math.max(dropCard.implicitWidth, dropAnchorWidth + 2 * Metrics.space3) + 2 * dropShoulder
    signal activated()
    // The island's own action, the same from the compact island and from its card's button.
    // `part` says which place was pressed: 'main' (the default) or 'side', the bubble.
    // `direct` (the card's own button) runs the activity's action instead of opening its scene.
    function press(button, part, direct) {
        if (button === Qt.RightButton) { activated(); return; }
        // While the notch is open the island is its row: a press beside the items closes it.
        if (notchOpen && !direct) { activated(); return; }
        const activity = part === 'side' ? sideActivity : root.activity;
        const kind = activity ? activity.kind : '';
        // What runs (a recording, a game, a download, the timer) opens its own scene in the notch, and
        // the player opens the player's; the scene holds the buttons that act on it.
        if (!direct && CenterLogic.opensScene(activity)) openScene(kind);
        else if (!direct && !activity && player) openScene('music');
        else if (kind === 'recording' && gameRecording && !areaRecording) gameCapture.toggleRecording();
        else if (kind === 'recording' && services.desktop) services.desktop.command('record');
        else if ((kind === 'focus' || kind === 'focus-break') && focusSessions) focusSessions.stop();
        else if (kind === 'game' && gameMode) gameMode.resume();
        // The link was checked to be https on a known meeting host (logic/meetings.mjs).
        else if (kind === 'meeting' && meeting && meeting.link) Quickshell.execDetached(['xdg-open', meeting.link.url]);
        else if (IslandLogic.opensNotifications(activity)) openMissed();
        else if (IslandLogic.opensCaptures(activity) && gameCapture) { transientActivity = null; gameCapture.openOverlay(''); }
        else if (IslandLogic.editablePath(activity) && gameCapture) editClip(IslandLogic.editablePath(activity));
        else if (IslandLogic.openablePath(activity)) openFile(IslandLogic.openablePath(activity));
        else if (IslandLogic.opensActivity(activity)) openActivity();
        else activated();
        // What was pressed is done with; what waited behind it may show now.
        holding = false;
        heldSlots = null;
    }
    // Shows a scene in the notch: opens it on that scene, switches in place while it is open on another,
    // and closes it when that scene is already shown.
    function openScene(key) {
        if (!services.activity) { activated(); return; }
        const shown = services.activity.scene || (player ? 'music' : '');
        services.activity.scene = key;
        if (!menuOpen || shown === key) activated();
    }
    function cycleSource(offset) {
        var id = MediaLogic.adjacentPlayerId(players, player ? player.id : '', offset);
        if (!id) return;
        switchDirection = offset < 0 ? -1 : 1;
        switchRequested = true;
        services.media.selectPlayer(id);
    }
    function handleWheel(wheel, part) {
        const activity = part === 'side' ? sideActivity : root.activity;
        const games = !!activity && activity.kind === 'game' && activity.count > 1;
        const sources = part !== 'side' && canCycle;
        if (!sources && !games) { wheel.accepted = false; return; }
        var pixels = wheel.pixelDelta.y || wheel.pixelDelta.x;
        var delta = pixels || wheel.angleDelta.y || wheel.angleDelta.x;
        wheel.accepted = true;
        if (!delta) return;
        if (wheelPending && (wheelPending < 0) !== (delta < 0)) wheelPending = 0;
        wheelPending += delta;
        if (Math.abs(wheelPending) < (pixels ? 40 : 120)) return;
        wheelPending = 0;
        if (games) gameMode.cycle(delta < 0 ? 1 : -1);
        else cycleSource(delta < 0 ? 1 : -1);
    }
    // The island hugs what it shows: the idle logo, the player at its fixed width, or an activity at the
    // width of its row. The resting size springs between states; the karaoke overhang grows from it.
    readonly property real activityWidth: Math.min(activityRow.maximumWidth, activityRow.implicitWidth)
    property real restWidth: player ? 240 : activity ? activityWidth : Metrics.logo
    Behavior on restWidth { PentadSpatialAnimation {} }
    property real restHeight: pill ? Metrics.space6 : Metrics.logo
    Behavior on restHeight { PentadSpatialAnimation { speed: 'fast' } }
    // 1 while the island is a capsule (player or activity), 0 while it is the idle logo.
    property real pillShown: pill ? 1 : 0
    Behavior on pillShown { PentadEffectsAnimation {} }
    readonly property real pillWidth: restWidth + (expandedWidth - restWidth) * expandProgress
    readonly property real mainWidth: pillWidth + (Math.max(pillWidth, notchWidth) - pillWidth) * notchProgress
    // The bubble sits to the right of the main island and the pair is centred in the bar together, so the
    // main island slides left by half the bubble's room when one comes.
    readonly property real sideGap: Metrics.space2
    property real sideRestWidth: Metrics.space6
    Binding {
        target: root
        property: 'sideRestWidth'
        when: !!root.sideView
        value: Math.max(Metrics.space6, Math.min(sideRow.maximumWidth, sideRow.implicitWidth))
        restoreMode: Binding.RestoreNone
    }
    property real sideWidth: sideRestWidth
    Behavior on sideWidth { PentadSpatialAnimation {} }
    property real sideProgress: sideView && !notchOpen ? 1 : 0
    Behavior on sideProgress { PentadSpatialAnimation {} }
    readonly property real sideRoom: (sideGap + sideWidth) * sideProgress
    readonly property real mainX: 0
    readonly property real sideX: mainX + mainWidth + sideGap
    // The light stands after everything else, at the island's end; while the notch is open its row holds it.
    property real lightProgress: !!importantLight && importantLight.visible && !notchOpen ? 1 : 0
    Behavior on lightProgress { PentadSpatialAnimation {} }
    readonly property real lightWidth: Math.max(Metrics.space6, lightCell.width + Metrics.space1 * 2)
    readonly property real lightRoom: (sideGap + lightWidth) * lightProgress
    readonly property real lightX: mainX + mainWidth + sideRoom + sideGap
    implicitWidth: mainWidth + sideRoom + lightRoom
    implicitHeight: player ? restHeight + (barHeight - restHeight) * expandProgress : restHeight
    function releaseAll() {
        if (!acquiredServices || !acquiredConsumerId) return;
        if (acquiredServices.media) acquiredServices.media.release(acquiredConsumerId);
        if (acquiredServices.lyrics) acquiredServices.lyrics.release(acquiredConsumerId);
        if (acquiredServices.visualizer) acquiredServices.visualizer.release(acquiredConsumerId);
        acquiredServices = null;
        acquiredConsumerId = '';
    }
    function sync() {
        if (!initialized) return;
        if (acquiredServices !== services || acquiredConsumerId !== consumerId) releaseAll();
        if (!services || !services.media || !services.lyrics || !services.visualizer) return;
        if (!consumerId) return;
        acquiredServices = services;
        acquiredConsumerId = consumerId;
        if (visible && player) services.media.acquire(consumerId);
        else services.media.release(consumerId);
        if (visible && karaoke) services.lyrics.acquire(consumerId);
        else services.lyrics.release(consumerId);
        if (visible && playing && !Theme.tokens.reducedMotion) services.visualizer.acquire(consumerId);
        else services.visualizer.release(consumerId);
    }
    onVisibleChanged: sync()
    onPlayerChanged: { playbackClock.sync(player, Date.now()); now = Date.now(); sync() }
    readonly property string playerId: player ? player.id : ''
    property bool switchRequested: false
    onPlayerIdChanged: {
        if (!switchRequested) return;
        switchRequested = false;
        sourceHint.restart();
        if (Theme.tokens.reducedMotion) switchProgress = 1;
        else { switchProgress = 0; switchEnter.restart(); }
    }
    NumberAnimation { id: switchEnter; target: root; property: 'switchProgress'; to: 1; duration: Motion.state; easing.type: Motion.easeStandard }
    Timer { id: sourceHint; interval: 1400 }
    onKaraokeChanged: sync()
    onPlayingChanged: sync()
    onServicesChanged: sync()
    onConsumerIdChanged: sync()
    Connections { target: Theme; function onTokensChanged() { root.sync() } }
    Component.onCompleted: { initialized = true; sync(); publishProcesses(); }
    Component.onDestruction: releaseAll()
    // Karaoke lines follow the playback clock every frame; otherwise a coarse tick is enough.
    FrameAnimation {
        running: root.visible && root.playing && root.expanded && !Theme.tokens.reducedMotion
        onTriggered: root.now = Date.now()
    }
    Timer {
        interval: 1000
        running: root.visible && root.playing && (!root.expanded || Theme.tokens.reducedMotion)
        repeat: true
        onTriggered: root.now = Date.now()
    }
    Item {
        id: mainArea
        x: root.mainX
        width: root.mainWidth
        height: root.height
        MouseArea {
            anchors.fill: parent
            objectName: 'island-menu-trigger'
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: IslandLogic.spokenName(root.activityView, root.player, root.text)
            Accessible.onPressAction: root.press(Qt.LeftButton, 'main')
            Keys.onPressed: function(event) { root.keyPress(event, 'main') }
            onActiveFocusChanged: root.keyFocus('main', activeFocus)
            // While recording or in a focus session, the island is the stop button, as its hover state says.
            // A right click always opens the island's menu (the music card and the sound mix), so a game
            // waiting in the background still reaches its levels.
            onPressed: function(mouse) { root.press(mouse.button, 'main') }
            onWheel: function(wheel) { root.handleWheel(wheel, 'main') }
        }
    }
    // The pointer on any part of the island, its own controls included: the hover handler sits on the
    // root, the parent of everything the island draws, so the player's buttons that appear under the
    // pointer never take the hover away from it. The bubble is told apart by its own handler.
    HoverHandler { id: hover; blocking: false }
    HoverHandler {
        id: expandedHover
        parent: expandedSurface
        enabled: root.expanded
        blocking: false
    }
    // Everything the island draws in the bar. While a change waits under the pointer the face swells and
    // trembles a little, like a bubble about to burst; it never changes size for the layout.
    property real pressure: changeWaiting ? 1 : 0
    Behavior on pressure { PentadSpatialAnimation { speed: 'fast' } }
    property real trembling: 0
    NumberAnimation on trembling {
        running: root.changeWaiting && root.visible && !Motion.reducedMotion
        loops: Animation.Infinite
        from: 0
        to: 2 * Math.PI
        duration: Motion.slowSpatial / 2
        onStopped: root.trembling = 0
    }
    Item {
        id: face
        objectName: 'island-face'
        // Under the notch's row the island's own controls must not answer, though they are not seen.
        enabled: !root.notchOpen
        // The island's own face gives way in the first half of the notch's change and the row comes in
        // the second, so the two never show through each other.
        opacity: Math.max(0, 1 - 2 * root.notchProgress)
        visible: opacity > 0
        x: root.mainX
        width: root.mainWidth
        height: root.height
        transform: Scale {
            origin.x: face.width / 2
            origin.y: face.height / 2
            xScale: 1 + root.pressure * (0.05 + 0.012 * Math.sin(root.trembling))
            yScale: 1 + root.pressure * (0.08 - 0.02 * Math.sin(root.trembling))
        }
        Rectangle {
            objectName: 'island-capsule'
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: root.mainHovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            border.width: 0
            scale: root.transientShown ? root.arrivalScale : 1
            opacity: root.pillShown * (1 - root.expandProgress)
            visible: opacity > 0
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        PentadLogo {
            objectName: 'idle-logo'
            anchors.centerIn: parent
            width: Metrics.logo
            height: Metrics.logo
            pixelSize: Metrics.logo
            accessibleName: root.unseen.count > 0
                ? root.plural(root.unseen.count, '{count} new result', '{count} new results') : root.text('Pentad activity')
            opacity: 1 - root.pillShown
            scale: 0.6 + 0.4 * opacity
            visible: opacity > 0
            // The unseen-results mark sits on the logo's upper trailing corner.
            Rectangle {
                objectName: 'island-unseen-mark'
                readonly property bool failed: root.unseen.failed > 0
                visible: root.unseen.count > 0
                width: failed ? 12 : 8
                height: width
                radius: width / 2
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: failed ? -3 : -1
                anchors.topMargin: failed ? -3 : -1
                color: failed ? Theme.tokens.error : Theme.tokens.success
                // "!" drawn as a stroke and a dot, so it stays crisp at this size.
                Rectangle {
                    visible: parent.failed
                    x: (parent.width - width) / 2
                    y: 2
                    width: 2
                    height: 5
                    radius: width / 2
                    color: Theme.tokens.surface
                }
                Rectangle {
                    visible: parent.failed
                    x: (parent.width - width) / 2
                    y: parent.height - 4
                    width: 2
                    height: 2
                    radius: width / 2
                    color: Theme.tokens.surface
                }
            }
        }
        IslandActivity {
            id: activityRow
            anchors.fill: parent
            clip: true
            presentation: root.activityView
            hovered: root.mainHovered
            maximumWidth: 320
            scale: root.transientShown ? root.arrivalScale : 1
            visible: active
        }
        Item {
            objectName: 'left-channel-equalizer'
            x: 8
            width: 20
            height: parent.height
            opacity: 1 - root.expandProgress
            visible: !!root.player && opacity > 0
            Row {
                objectName: 'stereo-equalizer-left'
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                opacity: 1 - root.hoverProgress
                visible: opacity > 0
                transform: Translate { x: -6 * root.hoverProgress }
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        readonly property var frame: root.services.visualizer.state
                        readonly property var values: frame.kind === 'ready' ? frame.value.left || [] : []
                        width: 3
                        height: root.playing && values.length
                            ? 5 + values[Math.floor((index + 1) * values.length / 5)] * 11
                            : [5, 9, 12, 7][index]
                        radius: 1.5
                        color: root.playing ? Theme.tokens.textStrong : Theme.tokens.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
        Item {
            objectName: 'right-channel-equalizer'
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space2
            width: 20
            height: parent.height
            opacity: (1 - root.hoverProgress) * (1 - root.expandProgress)
            visible: !!root.player && opacity > 0
            Row {
                objectName: 'stereo-equalizer-right'
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        readonly property var frame: root.services.visualizer.state
                        readonly property var values: frame.kind === 'ready' ? frame.value.right || [] : []
                        width: 3
                        height: root.playing && values.length
                            ? 5 + values[Math.floor((index + 1) * values.length / 5)] * 11
                            : [7, 12, 9, 5][index]
                        radius: 1.5
                        color: root.playing ? Theme.tokens.textStrong : Theme.tokens.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
        Row {
            objectName: 'island-hover-controls'
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            opacity: root.hoverProgress * (1 - root.expandProgress) * (1 - root.notchProgress)
            visible: !!root.player && !root.expanded && !root.notchOpen && opacity > 0
            transform: Translate { x: 8 * (1 - root.hoverProgress) }
            MediaButton { diameter: 24; glyphPixelSize: 16; text: 'Previous'; glyph: 'skip_previous'; enabled: !!root.player && root.player.canPrevious; onClicked: root.services.media.command(root.player.id, 'previous') }
            MediaButton {
                diameter: 26; glyphPixelSize: 18
                prominent: true
                text: root.playing ? 'Pause' : 'Play'
                glyph: root.playing ? 'pause' : 'play_arrow'
                enabled: !!root.player && root.player.canPlayPause
                onClicked: root.services.media.command(root.player.id, 'play-pause')
            }
            MediaButton { diameter: 24; glyphPixelSize: 16; text: 'Next'; glyph: 'skip_next'; enabled: !!root.player && root.player.canNext; onClicked: root.services.media.command(root.player.id, 'next') }
        }
        Column {
            objectName: 'island-track-info'
            anchors.verticalCenter: parent.verticalCenter
            x: 36 - 22 * root.hoverProgress
            width: Math.max(0, face.width - x - 36 - 54 * root.hoverProgress)
            // The marquee clips, so its box keeps the full glyph height; overlap the boxes instead.
            spacing: -3
            opacity: root.switchProgress * (1 - root.expandProgress)
            visible: !!root.player && opacity > 0
            transform: Translate { x: 14 * root.switchDirection * (1 - root.switchProgress) }
            PentadMarquee {
                width: parent.width
                height: 17
                text: root.player ? root.player.title || root.player.name : ''
                // A long title drifts by slowly while the track plays and rests on its start, ending in an
                // ellipsis, between passes; hovering scrolls it at once.
                marqueeEnabled: !root.menuOpen && (root.mainHovered || root.playing)
                restDuration: root.mainHovered ? 600 : 4000
                xAlign: 0.5 * (1 - root.hoverProgress)
                fontSize: 13
                color: Theme.tokens.text
            }
            Text {
                textFormat: Text.PlainText
                x: (parent.width - width) * 0.5 * (1 - root.hoverProgress)
                width: Math.min(implicitWidth, parent.width)
                height: 13
                objectName: 'island-artist-or-source'
                text: !root.player ? ''
                    : root.sourceHintVisible ? Artwork.formatPlayerName(root.player.name) + '  ' + (root.playerIndex + 1) + '/' + root.players.length
                    : root.player.artist || 'Unknown artist'
                color: Theme.tokens.textMuted
                font.family: Theme.tokens.fontFamily
                font.pixelSize: 10
                renderType: Text.NativeRendering
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
    }
    // The bubble: a second activity beside the main island, drawn like the compact island. It grows out
    // of the main island's edge, swells with it while a change waits, and has its own card below the bar.
    Item {
        id: sideArea
        objectName: 'island-side'
        x: root.sideX
        width: root.sideWidth
        height: Metrics.space6
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.sideProgress
        visible: opacity > 0
        transform: [
            Scale {
                origin.x: 0
                origin.y: sideArea.height / 2
                xScale: 0.6 + 0.4 * root.sideProgress
                yScale: 0.6 + 0.4 * root.sideProgress
            },
            Scale {
                origin.x: sideArea.width / 2
                origin.y: sideArea.height / 2
                xScale: 1 + root.pressure * (0.05 + 0.012 * Math.sin(root.trembling))
                yScale: 1 + root.pressure * (0.08 - 0.02 * Math.sin(root.trembling))
            }
        ]
        Rectangle {
            objectName: 'island-side-capsule'
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: root.sideHovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            scale: root.sideTransient ? root.arrivalScale : 1
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        IslandActivity {
            id: sideRow
            objectName: 'island-side-activity'
            anchors.fill: parent
            clip: true
            presentation: root.sideView
            hovered: root.sideHovered
            maximumWidth: 160
            scale: root.sideTransient ? root.arrivalScale : 1
            visible: active
        }
        MouseArea {
            anchors.fill: parent
            objectName: 'island-side-trigger'
            enabled: !!root.sideActivity
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            activeFocusOnTab: enabled
            Accessible.role: Accessible.Button
            Accessible.name: IslandLogic.spokenName(root.sideView, null, root.text)
            Accessible.onPressAction: root.press(Qt.LeftButton, 'side')
            Keys.onPressed: function(event) { root.keyPress(event, 'side') }
            onActiveFocusChanged: root.keyFocus('side', activeFocus)
            onPressed: function(mouse) { root.press(mouse.button, 'side') }
            onWheel: function(wheel) { root.handleWheel(wheel, 'side') }
        }
        HoverHandler { id: sideHover; blocking: false; enabled: !!root.sideActivity }
    }
    // The light of important notifications: its own small capsule at the island's end, its own button.
    Item {
        id: lightArea
        objectName: 'island-important'
        x: root.lightX
        width: root.lightWidth
        height: Metrics.space6
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.lightProgress
        visible: opacity > 0
        transform: Scale {
            origin.x: 0
            origin.y: lightArea.height / 2
            xScale: 0.6 + 0.4 * root.lightProgress
            yScale: 0.6 + 0.4 * root.lightProgress
        }
        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: lightHover.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        ImportantLight {
            id: lightCell
            anchors.centerIn: parent
            light: root.importantLight
            hidden: root.importantHidden
        }
        MouseArea {
            anchors.fill: parent
            objectName: 'island-important-trigger'
            enabled: root.lightProgress > 0
            acceptedButtons: Qt.LeftButton
            activeFocusOnTab: enabled
            Keys.onPressed: function(event) {
                if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return;
                root.openScene('important');
                event.accepted = true;
            }
            Accessible.onPressAction: root.openScene('important')
            Accessible.role: Accessible.Button
            Accessible.name: root.importantLight ? root.plural(root.importantLight.count, '{count} important notification', '{count} important notifications') : ''
            onPressed: root.openScene('important')
        }
        HoverHandler { id: lightHover; blocking: false; enabled: root.lightProgress > 0 }
    }
    // The island grown into the notch's top: the island's colour from its top to the bar's lower edge,
    // where the panel's own surface carries on, and in it the row of what runs now. A click on the row
    // shows that scene in the panel; the rest of the island stays the island (a press closes the panel).
    Item {
        id: notchFace
        objectName: 'island-notch'
        x: root.mainX
        width: root.mainWidth
        height: Math.max(root.height, root.barHeight - root.windowOrigin.y)
        opacity: Math.max(0, 2 * root.notchProgress - 1)
        visible: root.notchProgress > 0
        // The tab's outline goes on past the bar's edge; the panel under the bar draws that part.
        clip: true
        // The row stands on the bar: the island's own pill gives way to the bar's colour, and only the lit
        // item rises out of the notch below as a tab.
        Rectangle {
            anchors.fill: parent
            radius: root.height / 2 * (1 - root.notchProgress)
            color: Theme.tokens.surface
        }
        NotchTabs {
            id: notchRow
            y: Math.round((root.height - height) / 2)
            width: parent.width
            height: implicitHeight
            tabFill: root.services.activity && root.services.activity.notchFill && root.services.activity.notchFill.a > 0 ? root.services.activity.notchFill : Theme.tokens.surfaceRaised
            enabled: root.notchOpen
            tabs: root.notchTabs
            current: root.notchScene
            musicCover: root.services.activity && root.services.activity.notchCover ? root.services.activity.notchCover : ''
            musicTitle: root.player ? root.player.title || '' : ''
            sharing: root.importantHidden
            text: root.text
            plural: root.plural
            // Another item switches the scene in place; the lit one again closes the notch.
            onPicked: key => root.openScene(key)
        }
        // Where the lit item stands, how far the tab's top stands above the bar's edge and how wide the
        // row needs the notch, so the panel draws the same outline from the edge down. Every output has
        // an island and they share one activity object: only the island whose panel is open says it,
        // or a closed island on another screen would draw the panel's tab under the wrong item.
        Binding {
            when: root.menuOpen && !!notchRow.litItem && !!root.services.activity && root.services.activity.notchTabX !== undefined
            target: root.services.activity
            property: 'notchTabX'
            // In the panel's own frame. The panel stands centred on the screen at its full width from the
            // start, while the island widens to it: measured from the island's left edge, the tab would
            // stand off the panel's neck until the island is done growing.
            value: root.windowOrigin.x + root.mainX + notchRow.litX - ((root.QsWindow.window ? root.QsWindow.window.width : 0) - root.askedNotchWidth) / 2
            restoreMode: Binding.RestoreNone
        }
        Binding {
            when: root.menuOpen && !!notchRow.litItem && !!root.services.activity && root.services.activity.notchTabWidth !== undefined
            target: root.services.activity
            property: 'notchTabWidth'
            value: notchRow.litWidth
            restoreMode: Binding.RestoreNone
        }
        Binding {
            when: root.menuOpen && !!root.services.activity && root.services.activity.notchTabRise !== undefined
            target: root.services.activity
            property: 'notchTabRise'
            value: notchFace.height - notchRow.y
            restoreMode: Binding.RestoreNone
        }
        Binding {
            when: root.menuOpen && !!root.services.activity && root.services.activity.notchRowWidth !== undefined
            target: root.services.activity
            property: 'notchRowWidth'
            value: notchRow.implicitWidth
            restoreMode: Binding.RestoreNone
        }
    }
    PanelWindow {
        id: overhang
        objectName: 'island-overhang-window'
        readonly property var hostWindow: root.QsWindow.window
        screen: hostWindow ? hostWindow.screen : null
        visible: root.expandProgress > 0 && root.visible
        color: 'transparent'
        // The window spans the bar strip under the island and the overhang below it, at the island's
        // full expanded width, so it never resizes while the island grows; the shape grows inside it.
        anchors { top: true; left: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.namespace: 'pentad-island-overhang'
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        implicitWidth: Math.ceil(root.expandedWidth)
        implicitHeight: Math.max(1, Math.ceil(root.overhangHeight))
        // The bar window sits at the output's top left, so a point in it is a point on the output.
        margins.left: Math.round(root.windowOrigin.x + root.mainX + (root.mainWidth - root.expandedWidth) / 2)
        margins.top: Math.round(root.windowOrigin.y - (root.barHeight - root.height) / 2)
        mask: SurfaceRegion { id: contourRegion; surface: expandedSurface }
        ContinuousSurface {
            id: expandedSurface
            objectName: 'island-outer-surface'
            visible: root.expandProgress > 0
            x: (overhang.width - width) / 2
            y: 0
            width: root.mainWidth
            height: root.barHeight + (root.karaokeShownHeight - root.barHeight) * root.expandProgress
            extent: Metrics.attachedRadius
            concaveShoulder: Metrics.attachedShoulder
            joinOffset: root.barHeight
            // The full contour, bar strip included, keeps the pointer and the input mask; only the part
            // below the bar is painted, so the shoulders leave the bar's bottom edge instead of laying a
            // second strip over the bar.
            fill: 'transparent'
            clipContent: false
            Item {
                objectName: 'island-overhang-paint'
                y: expandedSurface.joinOffset
                width: parent.width
                height: Math.max(0, parent.height - y)
                clip: true
                opacity: root.expandProgress
                Shape {
                    y: -expandedSurface.joinOffset
                    width: expandedSurface.width
                    height: expandedSurface.height
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Theme.tokens.surface
                        strokeColor: 'transparent'
                        PathSvg { path: expandedSurface.contour || 'M 0 0' }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                objectName: 'island-expanded-menu-trigger'
                enabled: root.expanded
                acceptedButtons: Qt.LeftButton
                onPressed: root.activated()
                onWheel: function(wheel) { root.handleWheel(wheel, 'main') }
            }
            // Layer 2: the song's item as a tab and the card under it, one shape in the cover's colour.
            KaraokeNotch {
                id: karaokeNotch
                objectName: 'island-karaoke-notch'
                x: (parent.width - width) / 2
                y: root.karaokeTabTop
                width: root.karaokeCardWidth
                cardHeight: root.karaokeCardHeight
                progress: root.expandProgress
                hover: root.hoverProgress
                services: root.services
                player: root.player
                consumerId: root.consumerId
                lines: root.lines
                lineIndex: root.lineIndex
                gap: root.gap
                position: root.position
                text: root.text
                plural: root.plural
            }
        }
    }
    PanelWindow {
        id: drop
        objectName: 'island-drop-window'
        readonly property var hostWindow: root.QsWindow.window
        screen: hostWindow ? hostWindow.screen : null
        visible: root.dropProgress > 0 && root.visible
        color: 'transparent'
        // Like the karaoke overhang: one window over the bar strip and the card below it, at the card's
        // full width, so only the shape grows inside it.
        anchors { top: true; left: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.namespace: 'pentad-island-drop'
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        implicitWidth: Math.ceil(root.dropSurfaceWidth)
        implicitHeight: Math.max(1, Math.ceil(root.barHeight + root.dropBodyHeight))
        margins.left: Math.round(root.windowOrigin.x + root.dropAnchorCentre - root.dropSurfaceWidth / 2)
        margins.top: Math.round(root.windowOrigin.y - (root.barHeight - root.height) / 2)
        // Only the island's own place in the bar and the card take the pointer; the shoulders and the
        // bar beside the island stay the bar's.
        mask: Region {
            item: dropStripBox
            regions: [ Region { item: dropBodyBox } ]
        }
        ContinuousSurface {
            id: dropSurface
            objectName: 'island-drop-surface'
            readonly property real progress: Math.max(0, root.dropProgress)
            x: (drop.width - width) / 2
            y: 0
            // Grows out of the island: as wide as the island at first, as wide as the capsule at the end.
            width: root.dropAnchorWidth + (root.dropSurfaceWidth - root.dropAnchorWidth) * Math.min(1, progress)
            height: root.barHeight + root.dropBodyHeight * progress
            extent: root.dropBodyHeight / 2
            concaveShoulder: root.dropShoulder
            joinOffset: root.barHeight
            fill: 'transparent'
            clipContent: false
            Item {
                id: dropStripBox
                x: (dropSurface.width - root.dropAnchorWidth) / 2
                width: root.dropAnchorWidth
                height: root.barHeight
            }
            Item {
                id: dropBodyBox
                x: dropSurface.cornerGeometry.shoulder
                y: dropSurface.joinOffset
                width: Math.max(0, dropSurface.width - 2 * x)
                height: Math.max(0, dropSurface.height - y)
            }
            HoverHandler { id: dropHover; blocking: false }
            MouseArea {
                anchors.fill: parent
                objectName: 'island-drop-trigger'
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: function(mouse) { root.press(mouse.button, root.shownDropOwner) }
                onWheel: function(wheel) { root.handleWheel(wheel, root.shownDropOwner) }
            }
            Item {
                objectName: 'island-drop-paint'
                y: dropSurface.joinOffset
                width: parent.width
                height: Math.max(0, parent.height - y)
                clip: true
                Shape {
                    y: -dropSurface.joinOffset
                    width: dropSurface.width
                    height: dropSurface.height
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Theme.tokens.surface
                        strokeColor: 'transparent'
                        PathSvg { path: dropSurface.contour || 'M 0 0' }
                    }
                }
                IslandCard {
                    id: dropCard
                    x: (parent.width - width) / 2
                    y: root.dropBodyHeight * (dropSurface.progress - 1) * 0.35
                    width: implicitWidth
                    height: implicitHeight
                    presentation: root.shownDrop
                    opacity: Math.max(0, Math.min(1, 2 * dropSurface.progress - 1))
                    onActionRequested: root.press(Qt.LeftButton, root.shownDropOwner, true)
                }
            }
        }
    }
}
