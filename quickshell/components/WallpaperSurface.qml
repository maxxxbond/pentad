pragma ComponentBehavior: Bound
import QtQuick

// Wrap only wallpaper pixels, never labels, bars or other controls. The desktop and its
// monitors in Settings share this presenter, including the slow software-renderer path.
Item {
    id: surface
    required property var wallpaper
    property bool shaderFailed: false
    readonly property int graphicsApi: GraphicsInfo.api
    readonly property bool rendererKnown: graphicsApi !== GraphicsInfo.Unknown && graphicsApi !== GraphicsInfo.Null
    readonly property bool softwareRenderer: graphicsApi === GraphicsInfo.Software || graphicsApi === GraphicsInfo.OpenVG
    // A native PanelWindow attaches its content to a QQuickWindow only while it is
    // visible. GraphicsInfo changes synchronously at that boundary. Commit the file
    // selection mode outside that stack; an image/source binding must never create
    // or reparent the scene graph that supplies its own graphics mode.
    property bool raster: false
    readonly property bool accelerated: rendererKnown && !softwareRenderer && !shaderFailed && !raster
    function syncRenderer() {
        // Unknown/Null is not proof of software rendering: retain the last mode
        // while a surface is being attached or moved between native windows.
        if (rendererKnown || shaderFailed) raster = softwareRenderer || shaderFailed;
        if (raster && wallpaper && typeof wallpaper.requestRasterTint === "function") wallpaper.requestRasterTint();
    }
    onGraphicsApiChanged: Qt.callLater(syncRenderer)
    onShaderFailedChanged: Qt.callLater(syncRenderer)
    onWallpaperChanged: Qt.callLater(syncRenderer)
    Component.onCompleted: Qt.callLater(syncRenderer)
    layer.enabled: accelerated && !!wallpaper && wallpaper.tinting === true && !wallpaper.dotting
    layer.effect: WallpaperTone {
        stops: surface.wallpaper.toneStops
        onStatusChanged: if (status === ShaderEffect.Error) surface.shaderFailed = true
    }
}
