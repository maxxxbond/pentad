import QtQuick
import qs.components
import qs.theme
import "../../logic/important.mjs" as Important

// The light of important notifications (logic/important.mjs importantLight): a toned disc with a dot
// for one waiting row, or the number of rows. The tone is the newest row's person, app or word; while
// the screen is shared (`hidden`) it is neutral, so the colour gives no one away.
Item {
    id: root
    property var light: null
    property bool hidden: false
    property real size: Metrics.space5
    readonly property int count: light ? light.count || 0 : 0
    readonly property int tone: light && !hidden ? light.tone : -1
    // The palette gives colours as strings; a color property reads their hue, saturation and lightness.
    readonly property color accent: Theme.tokens.accent
    readonly property real hue: Important.toneHue(accent.hslHue, tone)
    readonly property color toneColor: hidden ? Theme.tokens.textMuted
        : light && light.critical ? Theme.tokens.error
        : hue < 0 ? Theme.tokens.accent
        : Theme.readable(Qt.hsla(hue, Math.max(minimumSaturation, accent.hslSaturation), Math.max(minimumLightness, accent.hslLightness), 1))
    readonly property real washStrength: 0.22
    // A grey accent would make every tone grey: tones keep at least this much colour and light.
    readonly property real minimumSaturation: 0.45
    readonly property real minimumLightness: 0.6
    width: count > 1 ? Math.max(size, number.implicitWidth + Metrics.space3) : size
    height: size
    Accessible.role: Accessible.StaticText

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.alpha(root.toneColor, root.washStrength)
    }
    Rectangle {
        anchors.centerIn: parent
        visible: root.count <= 1
        width: Metrics.space2
        height: width
        radius: width / 2
        color: root.toneColor
    }
    PentadText {
        id: number
        anchors.centerIn: parent
        visible: root.count > 1
        text: root.count
        role: "caption"
        font.weight: Font.DemiBold
        font.features: ({ "tnum": 1 })
        color: root.toneColor
        wrapMode: Text.NoWrap
    }
}
