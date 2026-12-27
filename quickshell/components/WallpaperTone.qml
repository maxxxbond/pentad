pragma ComponentBehavior: Bound
import QtQuick

// A layer effect for an image or a playing surface. The five-stop ramp is identical on
// every output and in Settings. Transparent pixels remain transparent (Qt textures are
// premultiplied). In Original mode clients disable the layer entirely.
ShaderEffect {
    property var source
    required property var stops
    readonly property color shadow: stops[0][1]
    readonly property color low: stops[1][1]
    readonly property color mid: stops[2][1]
    readonly property color high: stops[3][1]
    readonly property color light: stops[4][1]
    readonly property vector4d positions: Qt.vector4d(stops[1][0], stops[2][0], stops[3][0], 1)
    fragmentShader: Qt.resolvedUrl("../assets/shaders/wallpaper-tone.frag.qsb")
}
