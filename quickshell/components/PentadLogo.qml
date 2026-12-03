import QtQuick
import qs.theme

// The Pentad mark. By default in one colour: its pieces keep the light of the colour mark, so in light ink the
// lit pieces are the most opaque, in dark ink the least, and the light falls from the upper left on every surface.
// With `colourful` it is the emerald colour mark itself, in the tones made for the surface under it.
PentadIcon {
    property bool colourful: false
    // The colour mark has one set of tones for dark surfaces and one for light ones.
    property color surface: Theme.tokens.surfaceRaised
    readonly property bool darkInk: color.hslLightness < 0.5
    symbolic: !colourful
    source: Qt.resolvedUrl(colourful
        ? (surface.hslLightness < 0.5 ? "../assets/icons/brand/logo-colour.svg" : "../assets/icons/brand/logo-colour-on-light.svg")
        : darkInk ? "../assets/icons/brand/logo-symbolic-dark-ink.svg" : "../assets/icons/brand/logo-symbolic.svg")
}
