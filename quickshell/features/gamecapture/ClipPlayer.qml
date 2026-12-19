import QtQuick
import QtMultimedia

// One decoder and one playback clock for picture and sound. A single native stream uses its audio
// ordinal; multiple selected streams arrive already mixed in a private preview of the same clip.
Item {
    id: root
    property url source
    property string mixSource: ""
    property bool holdPlayback: false
    property real gain: 1
    // -2 leaves the decoder's default alone, -1 disables audio.
    property int audioOrdinal: -2
    property bool muted: false
    property real stopAt: 0

    readonly property string wantedUri: mixSource || source.toString()
    property string loadedClip: ""
    property string loadedUri: ""
    property bool wantsPlay: false
    property int pendingMs: -1
    property real knownDuration: 0
    readonly property bool decoderReady: player.mediaStatus === MediaPlayer.LoadedMedia
        || player.mediaStatus === MediaPlayer.BufferedMedia || player.mediaStatus === MediaPlayer.BufferingMedia
        || player.mediaStatus === MediaPlayer.EndOfMedia
    readonly property bool ready: decoderReady && player.source.toString() === wantedUri && loadedUri === wantedUri && loadedClip === source.toString()
    readonly property bool playing: wantsPlay
    readonly property real position: (pendingMs >= 0 ? pendingMs : player.position) / 1000
    readonly property real duration: player.duration > 0 ? player.duration / 1000 : knownDuration
    readonly property bool trackUnavailable: ready && audioOrdinal >= 0 && audioOrdinal >= player.audioTracks.length
    readonly property bool broken: player.error !== MediaPlayer.NoError && loadedUri === wantedUri
    signal mixRejected()

    function play() {
        changeSource();
        wantsPlay = true;
        reconcile();
    }
    function pause() {
        wantsPlay = false;
        player.pause();
    }
    function seek(seconds) {
        const at = Math.max(0, Math.round(seconds * 1000));
        if (ready && player.seekable) {
            pendingMs = -1;
            player.position = at;
        } else {
            pendingMs = at;
        }
    }
    function changeSource() {
        const fresh = loadedClip !== source.toString();
        if (!fresh && loadedUri === wantedUri) return;
        const at = fresh ? 0 : Math.round(position * 1000);
        if (fresh) {
            wantsPlay = false;
            knownDuration = 0;
        } else if (player.duration > 0) {
            knownDuration = player.duration / 1000;
        }
        player.pause();
        pendingMs = at;
        loadedClip = source.toString();
        loadedUri = wantedUri;
        player.source = wantedUri;
    }
    function updateMute() {
        if (sound) sound.muted = muted || holdPlayback || !ready || audioOrdinal === -1
            || (audioOrdinal >= 0 && player.activeAudioTrack !== audioOrdinal);
    }
    function reconcile() {
        changeSource();
        updateMute();
        if (holdPlayback || !ready || !source.toString()) {
            if (player.playbackState === MediaPlayer.PlayingState) player.pause();
            return;
        }
        // Silence the output rather than unloading the last stream; Qt backends can keep the
        // output muted when that disabled stream is re-selected while paused.
        if (audioOrdinal >= 0 && audioOrdinal < player.audioTracks.length && player.activeAudioTrack !== audioOrdinal)
            player.activeAudioTrack = audioOrdinal;
        updateMute();
        if (pendingMs >= 0 && (pendingMs === 0 || player.seekable)) {
            const at = pendingMs;
            pendingMs = -1;
            player.position = at;
        }
        if (wantsPlay && pendingMs < 0 && player.playbackState !== MediaPlayer.PlayingState)
            player.play();
    }
    onSourceChanged: Qt.callLater(reconcile)
    onWantedUriChanged: Qt.callLater(reconcile)
    onHoldPlaybackChanged: { updateMute(); Qt.callLater(reconcile); }
    onAudioOrdinalChanged: { updateMute(); Qt.callLater(reconcile); }
    onReadyChanged: updateMute()
    onMutedChanged: updateMute()
    MediaPlayer {
        id: player
        videoOutput: output
        audioOutput: AudioOutput {
            id: sound
            muted: true
            volume: root.gain
        }
        onTracksChanged: Qt.callLater(root.reconcile)
        onActiveTracksChanged: Qt.callLater(root.updateMute)
        onSeekableChanged: Qt.callLater(root.reconcile)
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.EndOfMedia && root.ready)
                root.wantsPlay = false;
            else if (root.decoderReady)
                Qt.callLater(root.reconcile);
        }
        onErrorOccurred: {
            if (root.mixSource && root.loadedUri === root.mixSource) root.mixRejected();
            else root.wantsPlay = false;
        }
        onPositionChanged: {
            if (root.ready && root.stopAt > 0 && position >= root.stopAt * 1000
                && root.pendingMs < 0 && root.playing)
                root.pause();
        }
    }
    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }
}
