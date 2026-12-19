import QtQuick
import QtMultimedia

// A video wallpaper, muted and looping, loaded by WallpaperWindow only while one is set. Loaded by
// URL, so a system without Qt Multimedia only loses the motion: the window keeps the still frame.
Video {
    id: video
    property string file: ""
    property string fill: "crop"
    property bool paused: false
    // Drawn over the still only once a frame is on screen, so starting never flashes black.
    readonly property bool ready: hasVideo && playbackState !== MediaPlayer.StoppedState

    source: file ? "file://" + file.split("/").map(encodeURIComponent).join("/") : ""
    muted: true
    loops: MediaPlayer.Infinite
    fillMode: fill === "fit" || fill === "center" ? VideoOutput.PreserveAspectFit
        : fill === "stretch" ? VideoOutput.Stretch : VideoOutput.PreserveAspectCrop
    function follow() {
        if (paused) video.pause();
        else video.play();
    }
    onPausedChanged: follow()
    onSourceChanged: follow()
    Component.onCompleted: follow()
}
