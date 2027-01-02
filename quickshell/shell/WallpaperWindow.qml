pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../logic/wallpaper.mjs" as WallpaperLogic

// The wallpaper of one screen on the background layer. Images decode at the screen's pixel
// size, never at the file's (a 6K photo costs what the screen costs), and a new image loads
// behind the current one and is revealed only once it is ready, so a switch never flashes.
// A fade cross-fades the two image layers. Wipe, disc, pixelate and iris draw a shader over
// both layers for the length of the change only, so a settled wallpaper is a plain image.
// A live wallpaper (a video or a GIF) draws its still like any image and plays over it in a
// third layer, paused while a window covers this screen or a game holds background work, and
// left out with reduced motion.
PanelWindow {
    id: window
    required property var services
    // Settings briefly lifts this exact surface. The fill, selected output, decoded frame,
    // tint, transition and playback stay intact; application windows are never touched.
    property bool previewRaised: false
    readonly property Region previewInput: Region {}
    readonly property var wallpaper: services.wallpaper
    readonly property string outputId: screen ? screen.name : ""
    // The image the screen is set to, before any recoloured copy.
    readonly property string original: wallpaper.pathFor(outputId)
    // New colours on their way for this screen: the accent of a new image, or a recoloured copy. The
    // screen keeps what it shows until the copy is made (at most holdTimeout), so the wallpaper changes
    // once, in its final colours, and together with the shell instead of after it.
    readonly property bool colorsComing: wallpaper.colorsComing || wallpaper.tintComing(original)
    property bool holdExpired: false
    readonly property int holdTimeout: 8000
    readonly property bool holding: colorsComing && !holdExpired && !!front && front.path !== ""
    readonly property string source: holding ? front.path : wallpaper.displayPathFor(outputId, tintSurface.raster)
    readonly property string fill: wallpaper.document.fill
    // How the latest change is drawn: "fade", "none", "recolor" (the same image in new colours: a fade
    // through a blur) or a shader transition. "random" is resolved once per change; reduced motion
    // makes every change "none".
    property string change: "none"
    readonly property bool animate: change === "fade" || change === "recolor"
    // The blur of a recolour, 0..1..0 over the fade; the layers render through it only meanwhile.
    property real recolorBlur: 0
    readonly property bool blurring: change === "recolor" && recolorPulse.running
    readonly property bool reducedMotion: Theme.tokens.reducedMotion
    // Longer than UI motion: a whole-screen change reads as a cut below ~half a second.
    readonly property int fadeDuration: 600
    readonly property int sweepDuration: reducedMotion ? 0 : 700
    readonly property real pixelRatio: screen && screen.devicePixelRatio ? screen.devicePixelRatio : 1
    readonly property size pixelSize: Qt.size(Math.round(width * pixelRatio), Math.round(height * pixelRatio))
    property Item front: null
    readonly property alias firstLayer: first
    readonly property alias secondLayer: second
    readonly property alias transitionOverlay: overlay
    readonly property alias transitionAnimation: sweep
    property string failedPath: ""
    // The running shader transition ("sweep"): the layers it blends, its shader and origin.
    property Item sweepFrom: null
    property Item sweepTo: null
    property string sweepKind: ""
    property real sweepProgress: 0
    property int sweepDirection: 0
    property real sweepCenterX: 0.5
    property real sweepCenterY: 0.5
    // Shader transitions that failed to load; their changes fade instead.
    property var brokenShaders: ({})
    // The live file of the picture on screen; with no still (no ffmpeg) the one the screen is set to.
    readonly property string livePath: wallpaper.liveFor(front ? front.original : (source === "" ? original : ""))
    readonly property bool covered: !previewRaised && !!services.hyprland && Array.isArray(services.hyprland.fullscreenOutputs)
        && services.hyprland.fullscreenOutputs.indexOf(outputId) >= 0
    // Raster Qt cannot tint moving textures. Keep the matching tinted poster instead of
    // laying an original-colour animation over it.
    readonly property string playback: wallpaper.tinting && (tintSurface.raster || wallpaper.dotting) ? "still" : WallpaperLogic.livePlayback({ live: livePath, reducedMotion: reducedMotion,
        held: wallpaper.held === true, covered: covered })
    readonly property alias liveLayer: live
    readonly property alias paintedWallpaper: tintSurface
    readonly property bool nativeTint: tintSurface.layer.enabled

    // Native window lifetime follows the chosen wallpaper, not the decoded file or
    // GraphicsInfo of a child that gets its scene graph from this very window.
    // Live media with no poster still needs a native surface.
    visible: previewRaised || original !== ""
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Theme.tokens.surface
    WlrLayershell.namespace: "pentad-wallpaper"
    // No implicit grab or keyboard transfer: release goes back to the eye in Settings.
    // null restores the wallpaper's original/default input region when the hold ends.
    mask: previewRaised ? previewInput : null
    WlrLayershell.layer: previewRaised ? WlrLayer.Overlay : WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    function fileUrl(path) {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    function load() {
        if (!source || (front && front.path === source)) return;
        const back = front === first ? second : first;
        back.original = original;
        if (back.path === source && back.status === Image.Ready) { reveal(back); return; }
        back.path = source;
    }
    function reveal(layer) {
        if (layer.path !== source) return;
        const previous = front;
        if (previous === layer) { layer.shown = true; return; }
        // A change that lands during a sweep starts from the image the sweep was heading to.
        if (overlay.active) dropSweep();
        let kind = reducedMotion ? "none" : WallpaperLogic.pickTransition(wallpaper.document, Math.random);
        // The first image has nothing to sweep away, so any animated choice fades it in.
        if (!previous && kind !== "none") kind = "fade";
        // The same picture in new colours: no sweep, the colours change through a blur like the shell's.
        if (previous && kind !== "none" && previous.original === layer.original) kind = "recolor";
        if (previous && WallpaperLogic.shaderTransitions.indexOf(kind) >= 0 && !startSweep(kind, previous, layer)) kind = "fade";
        change = kind;
        layer.z = 1;
        if (previous) previous.z = 0;
        front = layer;
        layer.shown = true;
        if (!previous) return;
        if (kind === "recolor") recolorPulse.restart();
        if (kind === "fade" || kind === "recolor") retire.restart();
        else if (kind === "none") retireBack();
        else {
            retire.stop();
            sweep.restart();
        }
    }
    // The image under the front one goes once the change has covered it.
    function retireBack() {
        const old = window.front === first ? second : first;
        old.shown = false;
        old.path = "";
    }
    // Shows the overlay for a shader transition; false when its shader cannot load.
    function startSweep(kind, from, to) {
        if (brokenShaders[kind]) return false;
        const origin = WallpaperLogic.transitionOrigin(Math.random);
        sweepKind = kind;
        sweepFrom = from;
        sweepTo = to;
        sweepDirection = origin.direction;
        sweepCenterX = origin.x;
        sweepCenterY = origin.y;
        sweepProgress = 0;
        overlay.active = true;
        // A local shader file loads while the overlay is created, so a broken one shows here.
        const effect = overlay.item ? overlay.item.effect : null;
        if (effect && effect.status !== ShaderEffect.Error) return true;
        dropSweep();
        const broken = Object.assign({}, brokenShaders);
        broken[kind] = true;
        brokenShaders = broken;
        console.warn("WallpaperWindow: the " + kind + " transition shader did not load; changes fade instead."
            + (effect && effect.log ? " " + effect.log : ""));
        return false;
    }
    // Removes the overlay without retiring a layer; the caller decides which image stays.
    function dropSweep() {
        overlay.active = false;
        sweep.stop();
        sweepFrom = null;
        sweepTo = null;
    }
    function endSweep() {
        dropSweep();
        retireBack();
    }
    // Loading/revealing a ready image can change front and holding. Let the source
    // binding settle before performing those writes, and coalesce repeated changes.
    onSourceChanged: Qt.callLater(load)
    Component.onCompleted: { Qt.callLater(load); syncLive(); }
    // The live layer changes its file only once the previous one has faded out over the stills.
    function syncLive() {
        const wanted = playback === "still" ? "" : livePath;
        if (live.path === wanted) return;
        if (live.path === "" || live.opacity === 0) live.path = wanted;
    }
    onLivePathChanged: syncLive()
    onPlaybackChanged: syncLive()

    onColorsComingChanged: {
        if (colorsComing) {
            holdExpired = false;
            holdTimer.restart();
        } else holdTimer.stop();
    }
    Timer {
        id: holdTimer
        interval: window.holdTimeout
        onTriggered: window.holdExpired = true
    }
    // While new colours are on their way to this screen (the copy being made, then decoded), the
    // shell's own change waits for it, so the panels and the wallpaper change in the same moment.
    readonly property bool loadingNext: source !== "" && !!front && front.path !== source
        && ((first.path === source && first.status === Image.Loading) || (second.path === source && second.status === Image.Loading))
    readonly property bool settling: holding || loadingNext
    property int themeTicket: 0
    function syncThemeWait() {
        if (Theme.pendingConfig === null) themeTicket = 0;
        if (settling && themeTicket === 0 && Theme.pendingConfig !== null) themeTicket = Theme.waitRecolor();
        else if (!settling && themeTicket !== 0) {
            const ticket = themeTicket;
            themeTicket = 0;
            Theme.endWait(ticket);
        }
    }
    onSettlingChanged: syncThemeWait()
    Connections {
        target: Theme
        function onPendingConfigChanged() { window.syncThemeWait(); }
    }
    Component.onDestruction: if (themeTicket !== 0) Theme.endWait(themeTicket)
    SequentialAnimation {
        id: recolorPulse
        NumberAnimation { target: window; property: "recolorBlur"; from: 0; to: 1; duration: window.fadeDuration / 2; easing.type: Motion.easeEnter }
        NumberAnimation { target: window; property: "recolorBlur"; to: 0; duration: window.fadeDuration / 2; easing.type: Motion.easeStandard }
    }

    // The outgoing image stays under the incoming one until the fade has covered it.
    Timer {
        id: retire
        interval: window.fadeDuration + 100
        onTriggered: window.retireBack()
    }
    NumberAnimation {
        id: sweep
        target: window
        property: "sweepProgress"
        from: 0
        to: 1
        duration: window.sweepDuration
        easing.type: Easing.InOutCubic
        onFinished: if (overlay.active) window.endSweep()
    }

    component Layer: Image {
        id: layer
        property string path: ""
        property string original: ""
        property bool shown: false
        layer.enabled: window.blurring
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: window.recolorBlur * 0.7
            blurMax: 48
            // The image fills the screen: its edges blur against themselves, not against transparency.
            autoPaddingEnabled: false
        }
        anchors.fill: parent
        source: window.fileUrl(path)
        asynchronous: true
        cache: false
        smooth: true
        fillMode: window.fill === "fit" ? Image.PreserveAspectFit
            : window.fill === "stretch" ? Image.Stretch
            : window.fill === "center" ? Image.Pad : Image.PreserveAspectCrop
        sourceSize: window.fill === "center" ? undefined
            : Qt.size(Math.round(window.width * window.pixelRatio), Math.round(window.height * window.pixelRatio))
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            enabled: window.animate
            NumberAnimation { duration: window.fadeDuration; easing.type: Motion.easeStandard }
        }
        onStatusChanged: {
            if (status === Image.Ready) window.reveal(layer);
            else if (status === Image.Error && path === window.source) {
                window.failedPath = path;
                window.wallpaper.error = "Cannot open " + path;
            }
        }
    }
    WallpaperSurface {
        id: tintSurface
        anchors.fill: parent
        wallpaper: window.wallpaper
        Layer { id: first; objectName: "wallpaperLayerA" }
        Layer { id: second; objectName: "wallpaperLayerB" }

        // The playing video or GIF. Shown once its first frame is ready, over the still of the same file.
        Loader {
            id: live
            objectName: "wallpaperLive"
            property string path: ""
            readonly property bool wanted: path !== "" && path === window.livePath && window.playback !== "still"
            anchors.fill: parent
            z: 3
            active: path !== ""
            source: path === "" ? "" : WallpaperLogic.isVideoPath(path) ? Qt.resolvedUrl("WallpaperVideo.qml") : Qt.resolvedUrl("WallpaperAnimated.qml")
            opacity: wanted && status === Loader.Ready && !!item && item.ready ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                enabled: !window.reducedMotion
                NumberAnimation { duration: window.fadeDuration; easing.type: Motion.easeStandard }
            }
            onOpacityChanged: if (opacity === 0) window.syncLive()
            onStatusChanged: if (status === Loader.Error) console.warn("WallpaperWindow: cannot play " + path + "; the still stays.")
            onLoaded: {
                item.file = Qt.binding(function() { return live.path; });
                item.fill = Qt.binding(function() { return window.fill; });
                item.paused = Qt.binding(function() { return window.playback !== "playing"; });
            }
        }

        // Exists only while a sweep runs and is destroyed with its two textures afterwards, so a
        // settled wallpaper costs nothing beyond its image. Both layers stay shown underneath; the
        // backing keeps fit and center margins in the window colour meanwhile.
        Loader {
            id: overlay
            objectName: "wallpaperTransition"
            anchors.fill: parent
            z: 2
            active: false
            sourceComponent: Item {
                readonly property alias effect: sweepEffect
                Rectangle {
                    anchors.fill: parent
                    color: window.color
                }
                // Zero-sized, so they only provide textures. Not live: each holds the frame it took
                // when the sweep began, and an image reloading underneath cannot disturb it.
                ShaderEffectSource {
                    id: fromTexture
                    sourceItem: window.sweepFrom
                    textureSize: window.pixelSize
                    hideSource: false
                    live: false
                }
                ShaderEffectSource {
                    id: toTexture
                    sourceItem: window.sweepTo
                    textureSize: window.pixelSize
                    hideSource: false
                    live: false
                }
                ShaderEffect {
                    id: sweepEffect
                    anchors.fill: parent
                    property var fromImage: fromTexture
                    property var toImage: toTexture
                    property real progress: window.sweepProgress
                    property real aspect: height > 0 ? width / height : 1
                    property real direction: window.sweepDirection
                    property real centerX: window.sweepCenterX
                    property real centerY: window.sweepCenterY
                    fragmentShader: Qt.resolvedUrl("../assets/shaders/wallpaper-" + window.sweepKind + ".frag.qsb")
                }
            }
        }
    }
}
