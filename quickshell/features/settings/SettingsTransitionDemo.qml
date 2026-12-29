import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/wallpaper.mjs" as Rules

// A small screen beside the "Wallpaper change" list that plays the chosen transition: from the
// current wallpaper to another image of the folder, with the shaders the desktop uses
// (shell/WallpaperWindow.qml). It plays when the choice changes and when pressed; "Random" picks a
// new one each time. With reduced motion it only swaps the pictures.
Control {
    id: root
    property string transition: "fade"
    property string fromPath: ""
    property string toPath: ""
    property string accessibleName: "Play the wallpaper change"
    // The pictures swap sides after each play, so the next play goes the other way.
    property bool flipped: false
    property real progress: 1
    property string kind: "fade"
    readonly property bool reducedMotion: Theme.tokens.reducedMotion
    readonly property string firstPath: flipped ? toPath : fromPath
    readonly property string secondPath: flipped ? fromPath : toPath
    // A 16:9 screen as tall as a row's control allows, so it reads as a small picture of the desktop.
    implicitWidth: 64
    implicitHeight: 36
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: play()

    function fileUrl(path) {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    function play() {
        flipped = !flipped;
        const picked = transition === "random"
            ? Rules.animatedTransitions[Math.floor(Math.random() * Rules.animatedTransitions.length)] : transition;
        kind = picked;
        sweep.stop();
        if (reducedMotion || picked === "none") {
            progress = 1;
            return;
        }
        progress = 0;
        sweep.start();
    }
    onTransitionChanged: play()
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.play();
            event.accepted = true;
        }
    }

    NumberAnimation {
        id: sweep
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: Motion.slowEffects
        easing.type: Motion.easeStandard
    }

    ContinuousSurface {
        id: frame
        anchors.fill: parent
        extent: Metrics.radiusSmall
        fill: Theme.tokens.layerWell
        edge: root.visualFocus ? Theme.tokens.accent : "transparent"
        edgeWidth: Metrics.focusRing

        // Without a second picture in the folder the change still plays, between two plain screens.
        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusSmall
            visible: root.firstPath === "" || root.secondPath === ""
            color: Theme.tokens.accent
            opacity: root.flipped ? root.progress : 1 - root.progress
        }
        // Both pictures are drawn into textures; the shader mixes them while it runs.
        Image {
            id: oldPicture
            anchors.fill: parent
            source: root.fileUrl(root.firstPath)
            sourceSize.width: width * 2
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: root.kind === "fade" || root.progress >= 1 || root.progress <= 0
            opacity: root.kind === "fade" ? 1 - root.progress : root.progress >= 1 ? 0 : 1
        }
        Image {
            id: newPicture
            anchors.fill: parent
            source: root.fileUrl(root.secondPath)
            sourceSize.width: width * 2
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: root.kind === "fade" || root.progress >= 1
            opacity: root.kind === "fade" ? root.progress : 1
        }
        ShaderEffectSource {
            id: oldTexture
            sourceItem: oldPicture
            hideSource: false
            live: true
            visible: false
        }
        ShaderEffectSource {
            id: newTexture
            sourceItem: newPicture
            hideSource: false
            live: true
            visible: false
        }
        Loader {
            anchors.fill: parent
            active: Rules.shaderTransitions.indexOf(root.kind) >= 0 && root.progress > 0 && root.progress < 1
            sourceComponent: ShaderEffect {
                property var fromImage: oldTexture
                property var toImage: newTexture
                property real progress: root.progress
                property real aspect: height > 0 ? width / height : 1
                property real direction: 0
                property real centerX: 0.5
                property real centerY: 0.5
                fragmentShader: Qt.resolvedUrl("../../assets/shaders/wallpaper-" + root.kind + ".frag.qsb")
            }
        }
        // A play disc in the middle while nothing runs, so the picture reads as a button.
        Rectangle {
            anchors.centerIn: parent
            visible: root.progress >= 1
            width: 20
            height: width
            radius: width / 2
            color: Theme.tokens.surfaceOverlay
            opacity: hover.hovered || root.visualFocus ? 1 : 0.85
            PentadIcon {
                anchors.centerIn: parent
                source: Qt.resolvedUrl("../../assets/icons/material/media/play-arrow-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.text
                Accessible.ignored: true
            }
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.play() }
    PentadHint { shown: hover.hovered; text: root.accessibleName }
}
