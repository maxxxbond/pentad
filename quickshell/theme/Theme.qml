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
        ThemeLogic.resolveTheme(config);
        root.document = document;
        if (JSON.stringify(config) !== JSON.stringify(root.config))
            root.config = config;
    }

    property Timer clock: Timer {
        interval: 60000
        repeat: true
        running: root.automatic
        onTriggered: root.resolve(root.document)
    }
}
