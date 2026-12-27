pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import qs.components
import qs.theme
import "../../logic/theme.mjs" as ThemeLogic
import "../../logic/wallpaper.mjs" as Rules
import "../../logic/wallpaper-palette.mjs" as Palette

// The Wallpaper & appearance hero: the connected screens in their own proportions, each with its
// wallpaper, a strip of the bar and the image's name, and the interface colours beside them. A press
// on a screen makes the gallery choose for it alone (services.settings.wallpaperTarget); "Same on
// every screen" goes back to one image for all. While the pointer rests on an image in the gallery
// the screens it would change show it, and with colours from the wallpaper the colours show what it
// would give (services.settings.wallpaperHover).
Item {
    id: root
    required property var services
    property color ink: Theme.tokens.onAccent
    property color inkMuted: Qt.alpha(ink, 0.72)
    property color well: Qt.alpha(ink, Metrics.stateSelected + Metrics.stateHover)
    readonly property var settings: services ? services.settings : null
    readonly property var wallpaper: services ? services.wallpaper : null
    readonly property string target: settings && typeof settings.wallpaperTarget === "string" ? settings.wallpaperTarget : ""
    readonly property string hover: settings && typeof settings.wallpaperHover === "string" ? settings.wallpaperHover : ""
    readonly property var screens: Quickshell.screens.filter(function(screen) { return screen && screen.name && screen.width > 0 && screen.height > 0; })
    readonly property real gap: Metrics.space4
    readonly property real tallest: 132
    readonly property real captionHeight: Metrics.space5
    // One scale for every screen, so their sizes compare: the tallest is at most `tallest` high, and
    // all of them together fit the width.
    readonly property real scale: {
        let widest = 0, high = 1;
        for (const screen of screens) {
            widest += screen.width;
            high = Math.max(high, screen.height);
        }
        const room = Math.max(1, width - gap * Math.max(0, screens.length - 1));
        return widest > 0 ? Math.min(tallest / high, room / widest) : 1;
    }
    implicitHeight: header.height + Metrics.space4 + Math.ceil(tallest + captionHeight)

    function t(source, args) { return services.text(source, args); }
    function fileUrl(path) {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    // The image a screen shows here: the one under the pointer in the gallery when choosing it would
    // change this screen, else its own wallpaper.
    function pictureFor(name, raster) {
        if (!wallpaper) return "";
        const previewing = hover !== "" && (target === "" || target === name);
        const path = previewing ? hover : wallpaper.pathFor(name);
        return wallpaper.presentedStill(path, raster);
    }
    function nameFor(name) {
        if (!wallpaper) return "";
        const previewing = hover !== "" && (target === "" || target === name);
        return Rules.displayName(previewing ? hover : wallpaper.pathFor(name));
    }

    // The colours the interface has, or would have with the image under the pointer when its colours
    // come from the wallpaper.
    readonly property var themeDocument: services && services.config ? services.config.documents.theme : null
    readonly property bool fromWallpaper: !!themeDocument && ThemeLogic.paletteSource(themeDocument.palette) === "wallpaper"
    property var hoverCandidates: []
    readonly property var shownColors: {
        const tokens = Theme.tokens;
        if (fromWallpaper && hover !== "" && hoverCandidates.length > 0) {
            try {
                const grown = ThemeLogic.resolveTheme(Object.assign({}, Theme.config, { palette: "wallpaper", accent: hoverCandidates[0].hex }));
                return [grown.surface, grown.surfaceRaised, grown.surfaceOverlay, grown.text, grown.accent];
            } catch (error) {
                return [tokens.surface, tokens.surfaceRaised, tokens.surfaceOverlay, tokens.text, tokens.accent];
            }
        }
        return [tokens.surface, tokens.surfaceRaised, tokens.surfaceOverlay, tokens.text, tokens.accent];
    }
    ColorQuantizer {
        id: hoverQuantizer
        source: root.fromWallpaper && root.hover !== "" && root.wallpaper ? root.fileUrl(root.wallpaper.stillFor(root.hover)) : ""
        depth: 5
        rescaleSize: 64
        onColorsChanged: {
            const pixels = [];
            for (let i = 0; i < colors.length; i++)
                pixels.push(Math.round(colors[i].r * 255), Math.round(colors[i].g * 255), Math.round(colors[i].b * 255), 255);
            const look = root.wallpaper && root.wallpaper.look ? root.wallpaper.look.appearance : "dark";
            root.hoverCandidates = pixels.length ? Palette.accentCandidates(pixels, { appearance: look === "light" ? "light" : "dark" }) : [];
        }
    }
    onHoverChanged: {
        if (hover === "") hoverCandidates = [];
        if (wallpaper && typeof wallpaper.hoveredStill === "string") wallpaper.hoveredStill = hover;
    }
    Component.onDestruction: if (wallpaper && wallpaper.hoveredStill === hover) wallpaper.hoveredStill = ""

    Item {
        id: header
        width: root.width
        height: Metrics.controlSmall
        // The interface colours: background, panel, card, text and accent.
        Row {
            id: colorDots
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            Accessible.role: Accessible.StaticText
            Accessible.name: root.t("Interface colors")
            Repeater {
                model: root.shownColors
                delegate: Rectangle {
                    required property var modelData
                    width: Metrics.space4
                    height: width
                    radius: width / 2
                    color: modelData
                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
            }
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            x: colorDots.width + Metrics.space2
            width: Math.max(0, same.x - x - Metrics.space2)
            visible: root.hover !== ""
            text: root.t("Preview")
            textFormat: Text.PlainText
            role: "caption"
            color: root.inkMuted
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
        PentadButton {
            id: same
            objectName: "desktop-hero-same"
            visible: root.screens.length > 1
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            text: root.t("Same on every screen")
            checkable: true
            checked: root.target === ""
            onClicked: if (root.settings) root.settings.wallpaperTarget = ""
        }
    }

    Row {
        id: monitors
        y: header.height + Metrics.space4
        anchors.horizontalCenter: parent.horizontalCenter
        height: root.tallest + root.captionHeight
        spacing: root.gap
        Repeater {
            model: root.screens
            delegate: Control {
                id: monitor
                required property var modelData
                readonly property string name: String(modelData.name)
                readonly property bool chosen: root.target === name
                width: Math.max(Metrics.controlSmall, Math.round(modelData.width * root.scale))
                height: root.tallest + root.captionHeight
                activeFocusOnTab: root.screens.length > 1
                Accessible.role: Accessible.RadioButton
                Accessible.name: root.t("Wallpaper for {name}", { name: name })
                Accessible.checkable: true
                Accessible.checked: chosen
                Accessible.onPressAction: monitor.choose()
                function choose() {
                    if (root.settings && root.screens.length > 1) root.settings.wallpaperTarget = chosen ? "" : name;
                }
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        monitor.choose();
                        event.accepted = true;
                    }
                }
                // The screens stand on one line at the bottom, like on a desk.
                ContinuousSurface {
                    id: bezel
                    // Every child is inset inside the corner radius. Avoid a mask texture;
                    // a software Qt scene graph cannot render a MultiEffect mask.
                    clipContent: false
                    readonly property real screenHeight: Math.max(Metrics.space5, Math.round(monitor.modelData.height * root.scale))
                    y: root.tallest - screenHeight
                    width: monitor.width
                    height: screenHeight
                    extent: Metrics.radiusMedium
                    fill: Theme.tokens.surface
                    edge: monitor.chosen || monitor.visualFocus ? root.ink : "transparent"
                    edgeWidth: Metrics.focusRing
                    WallpaperSurface {
                        id: surface
                        wallpaper: root.wallpaper
                        anchors.fill: parent
                        anchors.margins: Metrics.space1
                        Image {
                            objectName: "desktop-hero-image-" + monitor.name
                            anchors.fill: parent
                            source: root.fileUrl(root.pictureFor(monitor.name, !surface.accelerated))
                            sourceSize.width: 480
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                        }
                    }
                    // A strip of the bar along the top, in the interface colours.
                    Rectangle {
                        x: Metrics.space2
                        y: Metrics.space2
                        width: parent.width - 2 * Metrics.space2
                        height: Math.max(Metrics.space1, Math.round(parent.height * 0.08))
                        radius: height / 2
                        color: root.shownColors[0]
                        Rectangle {
                            x: height
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(parent.width / 5, Metrics.space6)
                            height: Math.max(2, parent.height / 3)
                            radius: height / 2
                            color: root.shownColors[4]
                        }
                    }
                    // The image's name in the corner, on a capsule of the panel colour.
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Metrics.space2
                        visible: parent.height > Metrics.space6 * 2 && label.text !== ""
                        width: Math.min(label.implicitWidth + 2 * Metrics.space2, parent.width - 2 * Metrics.space2)
                        height: Math.ceil(label.implicitHeight) + Metrics.space1
                        radius: height / 2
                        color: root.shownColors[1]
                        PentadText {
                            id: label
                            anchors.centerIn: parent
                            width: Math.max(0, parent.width - 2 * Metrics.space2)
                            text: root.nameFor(monitor.name)
                            textFormat: Text.PlainText
                            role: "caption"
                            color: root.shownColors[3]
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
                PentadText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: root.tallest + Metrics.space1
                    width: Math.min(implicitWidth, monitor.width + root.gap)
                    text: monitor.name
                    textFormat: Text.PlainText
                    role: "caption"
                    color: monitor.chosen ? root.ink : root.inkMuted
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    horizontalAlignment: Text.AlignHCenter
                }
                HoverHandler { enabled: root.screens.length > 1; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: root.screens.length > 1; onTapped: monitor.choose() }
            }
        }
    }
}
