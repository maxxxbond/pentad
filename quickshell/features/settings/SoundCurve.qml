import QtQuick
import QtQuick.Shapes
import qs.theme
import "../../logic/sound-filters.mjs" as Rules

// What an equalizer does to the sound, bass on the left and treble on the right: the line stands
// above the middle where it makes sound louder. Each octave has the same width, so with ten bands
// the line passes over the middle of each band's column (SoundEqualizer.qml).
Item {
    id: root
    property var bands: []
    // The gain in dB at the top and bottom edge.
    property real range: Rules.EQ_RANGE
    property color color: Theme.tokens.accent
    readonly property var points: {
        const list = [], count = 121;
        if (width <= 0 || height <= 0)
            return list;
        for (let index = 0; index < count; index++) {
            const share = index / (count - 1);
            const gain = Rules.responseAt(bands, Rules.frequencyAt(share));
            const limited = Math.max(-range, Math.min(range, gain));
            list.push(Qt.point(share * width, height * (0.5 - limited / (2 * range))));
        }
        return list;
    }
    Rectangle {
        y: Math.round(parent.height / 2)
        width: parent.width
        height: 1
        color: Theme.tokens.outline
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: root.points.length > 0
        ShapePath {
            strokeColor: root.color
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline {
                path: root.points
            }
        }
    }
}
