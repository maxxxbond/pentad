pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "service"
import "shell"
import "settings"
import "logic/config.mjs" as Config

Rectangle {
    id: harness
    width: 800
    height: 510
    color: Theme.tokens.surface
    property alias service: wallpaper
    property alias desktop: desktop
    function doc(name, patch) {
        config.save(name, Object.assign({}, config.documents[name], patch));
    }
    function palette(hex) { doc("theme", {palette: "own", accent: hex, ownAccent: hex}); }
    function mode(mode) { doc("wallpaper", {tint: mode}); }
    function setHover(path, target) { settings.wallpaperTarget = target; settings.wallpaperHover = path; }
    function tintError() { return wallpaper.tintError; }
    function seedPoster(file) { let entries = {}; if (file) entries[wallpaper.pathFor("DP-1")]=file; wallpaper.tinted=entries; }
    // Exercise the same synchronous renderer-change notification stack as a native
    // window attach or a ShaderEffect reporting Error, before the next Qt turn.
    function pulseRendererFailure() {
        desktop.paintedWallpaper.shaderFailed = true;
        let result=JSON.stringify({ source: desktop.source, raster: desktop.paintedWallpaper.raster,
            helperRequested: wallpaper.rasterTintNeeded });
        desktop.paintedWallpaper.shaderFailed = false;
        return result;
    }
    function previewRaised(on) { desktop.previewRaised = on; }
    function previewState() {
        return JSON.stringify({ raised: desktop.previewRaised, mask: desktop.mask !== null,
            native: desktop.nativeTint, image: frontPath() });
    }
    function frontPath() { return desktop.front ? desktop.front.path : ""; }
    function liveInfo() { return desktop.liveLayer.item ? String(desktop.liveLayer.item.ready) + ":" + String(desktop.playback) : desktop.playback; }
    function setOutput(name, file) { let outputs={}; if(name) outputs[name]=file; doc("wallpaper",{outputs}); }
    function media(file) { doc("theme", {reducedMotion:false}); doc("wallpaper", {path:file, outputs:{}, transition:"none"}); }
    function mediaFile() { const i=desktop.liveLayer.item; return i ? i.file : ""; }
    function mediaPosition() {
        const i=desktop.liveLayer.item;
        if(!i || !i.ready || desktop.liveLayer.opacity < .95) return -1;
        return i.currentFrame === undefined ? i.position : i.currentFrame;
    }
    function snapshot() { return JSON.stringify(config.documents); }
    QtObject {
        id: config
        property var documents: JSON.parse(bridge.startingDocs(JSON.stringify(Config.defaults)))
        property var revisions: ({ theme: "existing", wallpaper: "existing" })
        property var documentStates: ({theme: {kind: "ready"}, wallpaper: {kind:"ready"}})
        function save(key, val) {
            let docs = Object.assign({}, documents);
            docs[key] = val; documents = docs;
            return "fixture";
        }
        onDocumentsChanged: if (documents.theme) Theme.resolve(documents.theme)
    }
    QtObject { id: settings; property string wallpaperTarget: ""; property string wallpaperHover: "" }
    QtObject {
        id: bundle
        property alias wallpaper: harness.service
        property var config: config
        property var settings: settings
        property var hyprland: null
        function text(s, args) { return args && args.name ? s.replace("{name}", args.name) : s; }
    }
    Wallpaper { id: wallpaper; config: config; helperPath: bridge.helper() }
    // Real hero and real desktop content. The wrapper only replaces the OS layer
    // shell with a Qt item so there is no session, compositor or desktop interaction.
    Rectangle {
        width: parent.width; height: 200
        color: Theme.tokens.accent
        SettingsDesktopHero { anchors.fill: parent; anchors.margins: 14; services: bundle }
    }
    WallpaperWindow {
        id: desktop; objectName: "desktop"; y: 210; width: harness.width; height: harness.height-y
        screen: ({name:"DP-1",devicePixelRatio:1})
        services: bundle
    }
}
