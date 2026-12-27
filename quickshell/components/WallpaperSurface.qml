pragma ComponentBehavior: Bound
import QtQuick

// Wrap only wallpaper pixels, never labels, bars or other controls. The desktop and its
// monitors in Settings share this presenter, including the slow software-renderer path.
Item {
    id: surface
    required property var wallpaper
    property bool shaderFailed: false
    readonly property bool raster: GraphicsInfo.api === GraphicsInfo.Software || GraphicsInfo.api === GraphicsInfo.OpenVG || shaderFailed
    readonly property bool accelerated: !raster && GraphicsInfo.api !== GraphicsInfo.Unknown && GraphicsInfo.api !== GraphicsInfo.Null
    function requestFallback() {
        if (raster && wallpaper && typeof wallpaper.requestRasterTint === "function") wallpaper.requestRasterTint();
    }
    onRasterChanged: requestFallback()
    onWallpaperChanged: requestFallback()
    Component.onCompleted: requestFallback()
    layer.enabled: accelerated && !!wallpaper && wallpaper.tinting === true
    layer.effect: WallpaperTone {
        stops: surface.wallpaper.toneStops
        onStatusChanged: if (status === ShaderEffect.Error) surface.shaderFailed = true
    }
}
