import QtQuick
import QtMultimedia

// Loaded on the first Play press, and destroyed with the visible preview.
Item {
    id: root
    property url pinnedSource
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property bool broken: player.error !== MediaPlayer.NoError
    readonly property real position: player.position / 1000
    readonly property real duration: player.duration / 1000
    readonly property bool hasFrame: player.hasVideo && (playing || position > 0)

    function toggle() {
        if (playing) player.pause();
        else player.play();
    }

    MediaPlayer {
        id: player
        source: root.pinnedSource
        videoOutput: output
        audioOutput: AudioOutput {}
    }
    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }
    Component.onDestruction: {
        player.stop();
        player.source = '';
    }
}
