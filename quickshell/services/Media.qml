import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../logic/media.mjs" as MediaLogic
import "../logic/music-sources.mjs" as Sources

QtObject {
    id: root

    required property bool preview
    property bool safeMode: false
    readonly property bool writable: !preview && !safeMode
    property string preferredId: ""
    property string selectedId: preferredId
    property int serial: 0
    property var positionConsumers: []
    readonly property var stallTracker: MediaLogic.createStallTracker()
    readonly property var nativePlayers: preview || !Mpris.players ? null : Mpris.players.values
    readonly property var state: !nativePlayers
        ? ({ kind: "unavailable", reason: preview ? "preview" : "service-missing" })
        : ({ kind: "ready", value: MediaLogic.mediaValue(nativePlayers, selectedId, Date.now(), writable, stallTracker) })
    readonly property bool active: !preview && nativePlayers !== null
    signal commandFinished(string requestId, var result)

    // The song that played last, kept across restarts in $XDG_STATE_HOME/pentad/last-played.json, so
    // the idle player can offer it again (logic/music-sources.mjs). Written when the song or the
    // player changes and when the shell stops; the place in the song is kept in memory meanwhile.
    property var lastPlayed: null
    readonly property string stateRoot: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/pentad"
    property string savedKey: ""
    property FileView lastFile: FileView {
        path: root.preview ? "" : root.stateRoot + "/last-played.json"
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            const record = Sources.parseLastPlayed(root.lastFile.text());
            if (!root.lastPlayed && record) {
                root.lastPlayed = record;
                root.savedKey = Sources.lastPlayedKey(record);
            }
        }
    }
    function remember() {
        if (preview || state.kind !== "ready") return;
        const record = Sources.lastPlayedFrom(state.value.current, Date.now());
        if (!record) return;
        lastPlayed = record;
        if (Sources.lastPlayedKey(record) !== savedKey) saveTimer.restart();
    }
    function saveLastPlayed() {
        if (preview || !lastPlayed) return;
        savedKey = Sources.lastPlayedKey(lastPlayed);
        lastFile.setText(JSON.stringify(lastPlayed));
    }
    property Timer saveTimer: Timer {
        interval: 3000
        onTriggered: root.saveLastPlayed()
    }
    onStateChanged: {
        remember();
        pressPlayWhenReady();
    }
    Component.onDestruction: saveLastPlayed()

    // Resuming the last song through its app: the app is started, and once its player shows up it is
    // asked to play. The request lapses after `resumeWindowMs`, so a player that comes later on its
    // own is left alone.
    readonly property int resumeWindowMs: 20000
    property var pendingPlay: null
    function playWhenReady(playerName) {
        if (preview || safeMode || !playerName) return;
        pendingPlay = { name: String(playerName).toLowerCase(), until: Date.now() + resumeWindowMs };
    }
    function pressPlayWhenReady() {
        if (!pendingPlay || !nativePlayers) return;
        if (Date.now() > pendingPlay.until) { pendingPlay = null; return; }
        for (let i = 0; i < nativePlayers.length; i++) {
            const player = nativePlayers[i];
            const name = player ? String(player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance[_0-9]*$/i, "").toLowerCase() : "";
            if (name !== pendingPlay.name || !player.canControl) continue;
            if (player.isPlaying) { pendingPlay = null; return; }
            if (!player.canPlay) return;
            pendingPlay = null;
            player.play();
            return;
        }
    }

    property Timer positionTimer: Timer {
        interval: 1000
        repeat: true
        running: root.active && root.positionConsumers.length > 0 && root.nativePlayers.some(function(player) { return player && player.isPlaying; })
        onTriggered: {
            for (var i = 0; i < root.nativePlayers.length; i++) {
                var player = root.nativePlayers[i];
                if (player && player.isPlaying) player.positionChanged();
            }
        }
    }

    function finish(requestId, result) {
        Qt.callLater(function() { root.commandFinished(requestId, result); });
    }

    function playerFor(id) {
        for (var i = 0; nativePlayers && i < nativePlayers.length; i++)
            if (nativePlayers[i] && nativePlayers[i].dbusName === id) return nativePlayers[i];
        return null;
    }

    function acquire(consumerId) {
        if (!consumerId || positionConsumers.indexOf(consumerId) >= 0) return;
        positionConsumers = positionConsumers.concat([consumerId]);
    }

    function release(consumerId) {
        positionConsumers = positionConsumers.filter(function(id) { return id !== consumerId; });
    }

    function selectPlayer(id) {
        var requestId = "media-" + (++serial);
        if (!playerFor(String(id))) finish(requestId, { ok: false, reason: "unavailable" });
        else {
            selectedId = String(id);
            finish(requestId, { ok: true });
        }
        return requestId;
    }

    function command(playerId, action) {
        var requestId = "media-" + (++serial);
        if (preview || safeMode) {
            finish(requestId, { ok: false, reason: preview ? "preview" : "safe-mode" });
            return requestId;
        }
        var player = playerFor(String(playerId));
        if (!player) {
            finish(requestId, { ok: false, reason: "unavailable" });
            return requestId;
        }
        if (!(action === "play-pause" && player.canControl && player.canTogglePlaying)
                && !(action === "next" && player.canControl && player.canGoNext)
                && !(action === "previous" && player.canControl && player.canGoPrevious)) {
            finish(requestId, { ok: false, reason: "denied" });
            return requestId;
        }
        try {
            if (action === "play-pause") player.togglePlaying();
            else if (action === "next") player.next();
            else player.previous();
            finish(requestId, { ok: true });
        } catch (error) {
            finish(requestId, { ok: false, reason: "unavailable", message: String(error) });
        }
        return requestId;
    }

    function seek(playerId, trackId, positionMicros, trackRevision) {
        var requestId = "media-" + (++serial);
        if (preview || safeMode) {
            finish(requestId, { ok: false, reason: preview ? "preview" : "safe-mode" });
            return requestId;
        }
        var player = playerFor(String(playerId));
        if (!player) {
            finish(requestId, { ok: false, reason: "unavailable" });
            return requestId;
        }
        var metadata = player.metadata || {};
        var currentTrackId = MediaLogic.mprisTrackId(metadata["mpris:trackid"]);
        var currentRevision = String(player.uniqueId);
        if (!player.canControl || !player.canSeek || !player.positionSupported
                || !trackId || currentTrackId !== trackId
                || (trackRevision !== undefined && currentRevision !== String(trackRevision))
                || !Number.isSafeInteger(positionMicros) || positionMicros < 0) {
            finish(requestId, { ok: false, reason: "denied" });
            return requestId;
        }
        var position = MediaLogic.microsToSeconds(positionMicros);
        if (player.lengthSupported) position = Math.min(position, player.length);
        try {
            if (playerFor(String(playerId)) !== player
                    || MediaLogic.mprisTrackId((player.metadata || {})["mpris:trackid"]) !== currentTrackId
                    || String(player.uniqueId) !== currentRevision) {
                finish(requestId, { ok: false, reason: "denied" });
                return requestId;
            }
            player.position = position;
            finish(requestId, { ok: true });
        } catch (error) {
            finish(requestId, { ok: false, reason: "unavailable", message: String(error) });
        }
        return requestId;
    }
}
