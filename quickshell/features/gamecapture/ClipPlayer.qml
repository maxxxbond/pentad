import QtQuick
import QtMultimedia

// The clip editor's picture and sound (features/gamecapture/ClipEditor.qml). Loaded by URL, so a
// system without QtMultimedia loses only the preview: trimming and exports still work.
Item {
    id: root
    property url source
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    // In seconds.
    readonly property real position: player.position / 1000
    readonly property real duration: player.duration / 1000
    readonly property bool ready: player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia || player.mediaStatus === MediaPlayer.BufferingMedia || player.mediaStatus === MediaPlayer.EndOfMedia
    readonly property bool broken: player.error !== MediaPlayer.NoError
    // Playback stops at this second, so a trimmed range plays on its own; 0 plays to the end.
    property real stopAt: 0
    // The second angle plays without sound.
    property bool muted: false

    function play() {
        player.play();
    }
    function pause() {
        player.pause();
    }
    function seek(seconds) {
        player.position = Math.max(0, Math.round(seconds * 1000));
    }

    MediaPlayer {
        id: player
        source: root.source
        videoOutput: output
        audioOutput: AudioOutput { muted: root.muted }
        onPositionChanged: if (root.stopAt > 0 && position >= root.stopAt * 1000 && root.playing)
            player.pause()
    }
    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }
}
