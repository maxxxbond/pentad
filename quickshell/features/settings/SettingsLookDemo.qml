import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/jelly.mjs" as Jelly

// A large screen under Font & motion: the bar, a window of text in the chosen font and a panel that
// comes out of the bar with the chosen motion (logic/jelly.mjs, the same springs the shell uses).
// It plays when the font or the motion changes and when the play button is pressed. With reduced
// motion the panel is simply there.
Item {
    id: root
    property string fontFamily: Theme.tokens.fontFamily
    property string motionStyle: Theme.tokens.motionStyle
    property bool reducedMotion: Theme.tokens.reducedMotion
    property string sampleTitle: "Notes"
    property string sampleText: "The quick brown fox jumps over the lazy dog. 0123456789"
    property string panelTitle: "Wi-Fi"
    property string playLabel: "Play the motion"
    property var wallpaper: null
    property string wallpaperPath: ""
    // Travel of the panel out of the bar, 0..1, with a jelly squash on landing.
    property real travel: 1
    property real travelSpeed: 0
    property real deform: 0
    property real deformSpeed: 0
    property bool running: false
    readonly property var style: Jelly.motionStyle(motionStyle)
    implicitHeight: Math.round(width * 10 / 16 * 0.62)

    function play() {
        if (reducedMotion) {
            running = false;
            travel = 1;
            deform = 0;
            return;
        }
        travel = 0;
        travelSpeed = 0;
        deform = 0;
        deformSpeed = 0;
        running = true;
    }
    onMotionStyleChanged: play()
    onFontFamilyChanged: play()
    onReducedMotionChanged: play()

    FrameAnimation {
        running: root.running && root.visible
        onTriggered: {
            const dt = Math.min(frameTime, 0.05);
            const step = Jelly.stepTravel(root.travel, root.travelSpeed, 1, dt, root.style);
            const pixels = step.velocity * panel.travelLength;
            const squash = Jelly.stepDeform(root.deform, root.deformSpeed, pixels, dt, root.style);
            root.travel = step.progress;
            root.travelSpeed = step.velocity;
            root.deform = squash.value;
            root.deformSpeed = squash.velocity;
            if (step.done && Math.abs(squash.value) < 0.001 && Math.abs(squash.velocity) < 0.01) {
                root.deform = 0;
                root.running = false;
            }
        }
    }

    ContinuousSurface {
        id: screen
        anchors.fill: parent
        extent: Metrics.radiusCard
        fill: Theme.tokens.surface
        WallpaperSurface {
            id: picture
            wallpaper: root.wallpaper
            anchors.fill: parent
            opacity: 0.9
            Image {
                anchors.fill: parent
                readonly property string file: root.wallpaper ? root.wallpaper.displayPathFor("", !picture.accelerated) : root.wallpaperPath
                source: file ? "file://" + file.split("/").map(encodeURIComponent).join("/") : ""
                sourceSize.width: 960
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }
        // The bar.
        // It stays above the panel coming out from under it, as on the desktop.
        ContinuousSurface {
            id: bar
            z: 1
            x: Metrics.space3
            y: Metrics.space3
            width: parent.width - 2 * Metrics.space3
            height: Metrics.controlSmall
            capsule: true
            fill: Theme.tokens.surface
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                x: Metrics.space4
                text: "1 2 3"
                font.family: root.fontFamily
                font.weight: Font.DemiBold
                color: Theme.tokens.accent
                textFormat: Text.PlainText
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Metrics.space4
                text: "14:32"
                font.family: root.fontFamily
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
        }
        // A window with text in the chosen font.
        ContinuousSurface {
            id: note
            x: Metrics.space3
            y: bar.y + bar.height + Metrics.space3
            width: Math.round((parent.width - 3 * Metrics.space3) * 0.58)
            height: parent.height - y - Metrics.space3
            extent: Metrics.radiusCard
            fill: Theme.tokens.surfaceRaised
            Column {
                x: Metrics.space4
                y: Metrics.space4
                width: parent.width - 2 * Metrics.space4
                spacing: Metrics.space2
                PentadText {
                    width: parent.width
                    text: root.sampleTitle
                    role: "title"
                    font.family: root.fontFamily
                    font.weight: Font.DemiBold
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    text: root.sampleText
                    font.family: root.fontFamily
                    color: Theme.tokens.textMuted
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
        }
        // A panel that comes out of the bar.
        Item {
            id: panel
            readonly property real restY: bar.y + bar.height + Metrics.space2
            readonly property real travelLength: height + Metrics.space3
            x: note.x + note.width + Metrics.space3
            width: parent.width - x - Metrics.space3
            height: Math.min(parent.height * 0.42, Metrics.space6 * 4)
            y: restY - (1 - root.travel) * travelLength
            clip: false
            opacity: root.style.reveal ? Jelly.contentReveal(root.travel, root.style) : 1
            transform: Scale {
                origin.y: 0
                origin.x: panel.width / 2
                yScale: 1 + root.deform
                xScale: 1 - root.deform * root.style.limits.across
            }
            ContinuousSurface {
                anchors.fill: parent
                extent: Metrics.radiusCard
                fill: Theme.tokens.surfaceOverlay
                Column {
                    x: Metrics.space3
                    y: Metrics.space3
                    width: parent.width - 2 * Metrics.space3
                    spacing: Metrics.space2
                    ContinuousSurface {
                        width: parent.width
                        height: Metrics.controlSmall
                        capsule: true
                        fill: Theme.tokens.accent
                        PentadText {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Metrics.space3
                            width: parent.width - 2 * Metrics.space3
                            text: root.panelTitle
                            font.family: root.fontFamily
                            color: Theme.tokens.onAccent
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                    }
                    Rectangle {
                        width: parent.width
                        height: Metrics.space1
                        radius: height / 2
                        color: Theme.tokens.layerWell
                        Rectangle {
                            width: parent.width * 0.6
                            height: parent.height
                            radius: height / 2
                            color: Theme.tokens.accent
                        }
                    }
                }
            }
        }
        PentadButton {
            id: playButton
            objectName: "look-demo-play"
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Metrics.space3
            z: 2
            visible: !root.reducedMotion
            width: Metrics.controlSmall
            controlHeight: Metrics.controlSmall
            iconSource: Qt.resolvedUrl("../../assets/icons/material/media/play-arrow-symbolic.svg")
            iconSize: Metrics.panelIcon
            accessibleName: root.playLabel
            PentadHint { shown: playButton.hovered || playButton.visualFocus; text: playButton.accessibleName }
            onClicked: root.play()
        }
    }
}
