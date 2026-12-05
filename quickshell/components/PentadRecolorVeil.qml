import QtQuick
import QtQuick.Effects
import qs.theme
import "../logic/theme.mjs" as ThemeLogic

// Draws a palette change on one surface as a cross-fade through a blur, instead of every colour
// snapping in one frame (Theme.qml recolor*, logic/theme.mjs recolorFrame).
// Declare it after `source` in the same parent; it fills `source`, grown by `margin` on every side for
// what the surface draws outside its box (a shadow). When Theme asks, it
// takes a still picture of `source` in the old colours; once the colours change it hides `source`,
// blurs the old picture away and brings the live one into focus over it, then gets out of the way.
// A surface that is closed or hidden takes no picture and holds nothing up. Idle, it holds no texture.
Item {
    id: veil
    property Item source: null
    property real margin: 0
    // Taking the picture, then drawing the fade.
    property bool capturing: false
    property bool active: false
    readonly property var frame: ThemeLogic.recolorFrame(Theme.recolorProgress)
    readonly property real pixelRatio: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property size pixelSize: Qt.size(Math.max(1, Math.ceil(width * pixelRatio)), Math.max(1, Math.ceil(height * pixelRatio)))
    readonly property bool canCapture: !!source && source.visible && source.opacity > 0 && width > 0 && height > 0 && !!Window.window && Window.window.visible

    anchors.fill: source
    anchors.margins: -margin
    enabled: false
    visible: active || capturing

    function capture() {
        release();
        if (!canCapture)
            return;
        capturing = true;
        Theme.holdRecolor();
        frozen.sourceItem = source;
        frozen.scheduleUpdate();
    }
    function captured() {
        if (!capturing)
            return;
        capturing = false;
        live.sourceItem = source;
        active = true;
        Theme.releaseRecolor();
    }
    function release() {
        if (capturing) {
            capturing = false;
            Theme.releaseRecolor();
        }
        active = false;
        live.sourceItem = null;
        frozen.sourceItem = null;
    }

    Connections {
        target: Theme
        function onRecolorSerialChanged() {
            veil.capture();
        }
        function onRecolorProgressChanged() {
            if (Theme.recolorProgress >= 1 && (veil.active || veil.capturing))
                veil.release();
        }
    }
    // A surface that closes while it waits for its picture lets the change go on without it.
    onCanCaptureChanged: if (!canCapture && capturing)
        release()
    Component.onDestruction: release()

    // Zero-sized, so they only provide textures: the old colours, held still, and the surface as it
    // draws now. While the picture is taken it stands in for the surface unblurred, so the frame that
    // renders it shows the same pixels.
    readonly property rect sourceRect: Qt.rect(-margin, -margin, width, height)
    ShaderEffectSource {
        id: frozen
        textureSize: veil.pixelSize
        sourceRect: veil.sourceRect
        live: false
        hideSource: veil.capturing || veil.active
        onScheduledUpdateCompleted: veil.captured()
    }
    ShaderEffectSource {
        id: live
        textureSize: veil.pixelSize
        sourceRect: veil.sourceRect
        live: true
        hideSource: veil.active
    }
    MultiEffect {
        anchors.fill: parent
        visible: veil.active || veil.capturing
        source: frozen
        opacity: veil.active ? veil.frame.fromOpacity : 1
        blurEnabled: true
        blur: !veil.active ? 0 : veil.frame.fromBlur * Theme.recolorTransition.blur
        blurMax: Theme.recolorTransition.blurMax
        autoPaddingEnabled: false
    }
    MultiEffect {
        anchors.fill: parent
        visible: veil.active
        source: live
        opacity: veil.frame.toOpacity
        blurEnabled: true
        blur: veil.frame.toBlur * Theme.recolorTransition.blur
        blurMax: Theme.recolorTransition.blurMax
        autoPaddingEnabled: false
    }
}
