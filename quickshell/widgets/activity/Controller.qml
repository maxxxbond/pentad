import QtQuick
import QtQml
import qs.services as Adapters
import '../../logic/media.mjs' as MediaLogic
import '../../logic/clock.mjs' as ClockLogic
import '../../logic/activity.mjs' as ActivityLogic

QtObject {
    id: root
    required property string instanceId
    required property var settings
    required property var services
    property string selectedId: settings.preferredId || ''
    property string appliedPreference: ''
    property bool initialized: false
    property int serial: 0
    onSettingsChanged: {
        var preferred = settings.preferredId || '';
        if (initialized && preferred !== appliedPreference) {
            appliedPreference = preferred;
            selectedId = preferred;
        }
    }
    Component.onCompleted: { appliedPreference = settings.preferredId || ''; initialized = true; syncTimerStatus(); }
    readonly property QtObject media: QtObject {
        id: selection
        readonly property bool writable: root.services.media.writable !== false
        readonly property var source: root.services.media.state
        readonly property var state: source.kind === 'ready' ? ({ kind: 'ready', value: {
            players: source.value.players, selectedId: root.selectedId,
            current: MediaLogic.chooseMprisPlayer(source.value.players, root.selectedId)
        } }) : source
        signal commandFinished(string requestId, var result)
        function acquire(id) { root.services.media.acquire(id) }
        function release(id) { root.services.media.release(id) }
        function command(id, action) { return root.services.media.command(id, action) }
        function seek(id, track, position, revision) { return root.services.media.seek(id, track, position, revision) }
        function selectPlayer(id) {
            var requestId = 'selection-' + root.instanceId + '-' + (++root.serial);
            var valid = source.kind === 'ready' && source.value.players.some(function(player) { return player.id === id });
            if (valid) root.selectedId = id;
            Qt.callLater(function() { selection.commandFinished(requestId, { ok: valid, reason: valid ? '' : 'unavailable' }) });
            return requestId;
        }
        property Connections completions: Connections {
            target: root.services.media
            function onCommandFinished(requestId, result) { selection.commandFinished(requestId, result) }
        }
    }
    readonly property Adapters.Lyrics lyrics: Adapters.Lyrics {
        media: root.media
        // Without the helper the notch's lyrics never read or keep the cache on disk.
        helperPath: root.services.config && root.services.config.helperPath ? root.services.config.helperPath : ''
        preview: root.services.preview
        safeMode: root.services.safeMode
    }
    readonly property var timerController: {
        var widgets = services.config.documents.layout.widgets || [];
        for (var i = 0; i < widgets.length; i++) {
            if (widgets[i].enabled && widgets[i].moduleId === 'pentad.clock') {
                var wrapper = services.plugins.controllers[widgets[i].instanceId];
                return wrapper ? wrapper.item : null;
            }
        }
        return null;
    }
    property string lastTimerStatus: 'idle'
    property double finishedAt: 0
    readonly property var timerState: {
        var state = timerController ? timerController.timerState : ClockLogic.idleTimerState();
        return ActivityLogic.timerForActivity(state, finishedAt) || ClockLogic.idleTimerState();
    }
    function syncTimerStatus() {
        var status = timerController ? timerController.timerState.status : 'idle';
        if (status === lastTimerStatus) return;
        lastTimerStatus = status;
        if (status === 'finished') {
            finishedAt = Date.now();
            finishedDismissal.restart();
        } else {
            finishedAt = 0;
            finishedDismissal.stop();
        }
    }
    onTimerControllerChanged: syncTimerStatus()
    property Timer finishedDismissal: Timer {
        interval: 5000
        repeat: false
        onTriggered: root.finishedAt = -1
    }
    property Connections timerStateConnection: Connections {
        target: root.timerController
        function onTimerStateChanged() { root.syncTimerStatus(); }
    }
    function timerCommand(action, seconds) {
        if (!timerController) return '';
        var duration = seconds > 0 ? seconds : timerController.settings.defaultDurationSeconds || 1500;
        return timerController.timerCommand(action, duration);
    }
    readonly property QtObject activity: QtObject {
        property bool karaoke: false
        // What runs now, as the island lists it (LiveIsland panelActivities); the island's panel shows it.
        property var processes: []
        // Which scene the notch shows: "music" or a process kind, set by the island and the notch's row;
        // "" lets the notch pick (CenterLogic.notchScene).
        property string scene: ""
        // The open notch's width, from the panel, so the island makes room for the notch's row.
        property real notchWidth: 0
        // How far the notch on `notchOutput` has come out (0..1, ahead of its card), from its panel: that
        // output's island makes room in step with it, so the row never stands over its neighbours.
        property real notchLead: 0
        property string notchOutput: ""
        // How wide that output's island is on the bar now, in px, from the island: the notch's row shows no
        // wider than this until the island has made all its room.
        property real notchRoom: 0
        readonly property var timerState: root.timerState
        // The length a timer starts with, so the notch can show it before it starts.
        readonly property int timerSeconds: root.timerController ? root.timerController.settings.defaultDurationSeconds || 1500 : 0
        // `seconds` sets a start's length; without it the timer's own default is used.
        function timerCommand(action, seconds) { return root.timerCommand(action, seconds); }
    }
    readonly property QtObject serviceFacade: QtObject {
        readonly property var media: root.media
        readonly property var artwork: root.services.artwork
        readonly property var lyrics: root.lyrics
        readonly property var activity: root.activity
        readonly property var visualizer: root.services.visualizer
        readonly property var config: root.services.config
        readonly property var popups: root.services.popups
        // The island's other activities (a recording, a capture tool at work, screen sharing, a focus
        // session, a game left open, file jobs, charging and devices) and its translated text.
        readonly property var desktop: root.services.desktop
        readonly property var screenshot: root.services.screenshot
        readonly property var hyprland: root.services.hyprland
        readonly property var power: root.services.power
        readonly property var quickSettings: root.services.quickSettings
        readonly property var focusSessions: root.services.focusSessions
        readonly property var gameMode: root.services.gameMode
        // Shared service identities for the island's additional activities and indicators.
        readonly property var gameHub: root.services.gameHub
        readonly property var gamepad: root.services.gamepad
        readonly property var calendars: root.services.calendars
        readonly property var instantReplay: root.services.instantReplay
        readonly property var notifications: root.services.notifications
        readonly property var wallpaper: root.services.wallpaper
        // The island menu's sound mix: the game, voice chat and music levels and their devices.
        readonly property var audio: root.services.audio
        readonly property var toolWorkspace: root.services.toolWorkspace
        readonly property var fileTools: root.services.fileTools
        readonly property var jobs: root.services.jobs
        function text(source, args) { return typeof root.services.text === 'function' ? root.services.text(source, args) : source }
        function plural(count, one, other, args) {
            return typeof root.services.plural === 'function' ? root.services.plural(count, one, other, args)
                : (count === 1 ? one : other).replace('{count}', count);
        }
    }
}
