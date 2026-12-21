import QtQuick

// An animated GIF wallpaper over its own first frame, loaded by WallpaperWindow only while one is set.
AnimatedImage {
    property string file: ""
    property string fill: "crop"
    readonly property bool ready: status === AnimatedImage.Ready

    source: file ? "file://" + file.split("/").map(encodeURIComponent).join("/") : ""
    asynchronous: true
    cache: false
    smooth: true
    fillMode: fill === "fit" ? Image.PreserveAspectFit : fill === "stretch" ? Image.Stretch
        : fill === "center" ? Image.Pad : Image.PreserveAspectCrop
}
