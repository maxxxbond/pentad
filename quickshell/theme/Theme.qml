pragma Singleton
import QtQuick
import QtQml
import "../logic/theme.mjs" as ThemeLogic
import "../logic/appearance.mjs" as Appearance

// The resolved theme. `document` is theme.json as saved, where appearance may be "auto"; `config` is
// the same with the appearance in effect now ("dark" or "light"), and `tokens` are its colours.
// In automatic mode a minute timer resolves again, so the switch also happens after a suspend.
QtObject {
    id: root

    property var document: ({
            appearance: "dark",
            accent: "#869677",
            fontFamily: "Geist",
            reducedMotion: false
        })
    property var config: ({
            appearance: "dark",
            accent: "#869677",
            fontFamily: "Geist",
            reducedMotion: false
        })
    readonly property var tokens: ThemeLogic.resolveTheme(config)
    readonly property bool automatic: document.appearance === "auto"
    // Geist ships with Pentad, so the default face does not depend on the fonts the system has installed.
    readonly property FontLoader geist: FontLoader {
        source: Qt.resolvedUrl("../assets/fonts/Geist-Variable.ttf")
    }
    readonly property FontLoader geistItalic: FontLoader {
        source: Qt.resolvedUrl("../assets/fonts/Geist-Italic-Variable.ttf")
    }

    // Of the palette's two inks, the one that reads better on `fill` (a swatch, a user colour).
    function inkOn(fill) {
        return ThemeLogic.isHexColor(fill) ? ThemeLogic.inkOn(fill, tokens.text, tokens.surface) : tokens.text;
    }

    // `fill` as an ink for the panels: a colour taken from elsewhere (a cover, an app) and drawn as text
    // or a glyph. The light theme deepens it until it reads on the raised level; the dark theme draws
    // such colours as they are.
    function readable(fill) {
        const hex = String(fill).length === 9 ? "#" + String(fill).slice(3) : String(fill);
        if (config.appearance !== "light" || !ThemeLogic.isHexColor(hex)) return fill;
        return ThemeLogic.deepenedOn(hex, tokens.surfaceRaised, ThemeLogic.contrastLevels.content);
    }

    function resolve(document) {
        const config = Appearance.resolvedAt(document, new Date());
        const next = ThemeLogic.resolveTheme(config);
        root.document = document;
        const settled = root.pendingConfig || root.config;
        if (JSON.stringify(config) === JSON.stringify(settled)) {
            root.started = true;
            return;
        }
        // The first theme the shell reads, reduced motion and changes that keep every colour apply at once.
        const fade = root.started && !config.reducedMotion && !root.tokens.reducedMotion
            && ThemeLogic.paletteChanged(root.tokens, next);
        root.started = true;
        if (!fade) {
            root.finishRecolor();
            root.config = config;
            return;
        }
        // A capture is already on its way: the newest colours replace the ones it waits for.
        if (root.pendingConfig) {
            root.pendingConfig = config;
            return;
        }
        root.finishRecolor();
        root.pendingConfig = config;
        root.recolorHolds = 0;
        // Every open surface takes a still picture of itself in the old colours now (holdRecolor);
        // the colours change once all of them have one, or after captureTimeout at the latest.
        root.recolorSerial += 1;
        if (root.recolorHolds === 0)
            Qt.callLater(root.applyRecolor);
        else
            captureTimer.restart();
    }

    // Recolouring (logic/theme.mjs recolorTransition): a palette change is drawn as a cross-fade
    // through a blur by every PentadRecolorVeil, instead of every binding snapping in one frame.
    // recolorSerial asks the veils for a still picture; recolorProgress runs 0..1 after the swap.
    property bool started: false
    property var pendingConfig: null
    property int recolorSerial: 0
    property int recolorHolds: 0
    property real recolorProgress: 1
    readonly property bool recoloring: pendingConfig !== null || recolorProgress < 1
    readonly property var recolorTransition: ThemeLogic.recolorTransition

    function holdRecolor() {
        if (pendingConfig !== null)
            recolorHolds += 1;
    }
    function releaseRecolor() {
        if (recolorHolds <= 0)
            return;
        recolorHolds -= 1;
        if (recolorHolds === 0)
            Qt.callLater(applyRecolor);
    }
    function applyRecolor() {
        if (pendingConfig === null)
            return;
        captureTimer.stop();
        const config = pendingConfig;
        recolorProgress = 0;
        pendingConfig = null;
        root.config = config;
        // Started after the bindings have taken the new colours, so a slow re-evaluation does not eat
        // into the fade: the veils hold the old picture until it is over.
        recolorAnimation.restart();
    }
    function finishRecolor() {
        captureTimer.stop();
        recolorAnimation.stop();
        if (pendingConfig !== null) {
            root.config = pendingConfig;
            pendingConfig = null;
        }
        recolorProgress = 1;
    }

    property Timer captureTimer: Timer {
        interval: root.recolorTransition.captureTimeout
        onTriggered: root.applyRecolor()
    }
    property NumberAnimation recolorAnimation: NumberAnimation {
        target: root
        property: "recolorProgress"
        from: 0
        to: 1
        duration: root.recolorTransition.duration
        easing.type: Easing.Linear
    }

    property Timer clock: Timer {
        interval: 60000
        repeat: true
        running: root.automatic
        onTriggered: root.resolve(root.document)
    }
}
