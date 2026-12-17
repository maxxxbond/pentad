import QtQuick
import QtQuick.Shapes
import qs.theme

// One piece of the Ring: its outline around the ring's centre (logic/ring.mjs piecePath), and the
// lit rim it shows while it is the choice. The item sits at the centre and has no size of its own.
Item {
    id: piece
    // SVG path of the outline, drawn inside the piece by `round` pixels.
    property string outline: ''
    property real round: 5
    // SVG path of the rim arc; drawn only while `lit`.
    property string rim: ''
    property color fill: Theme.tokens.surface
    property bool lit: false
    // Runs: the piece fills with the accent for a moment, the one flood the Ring has.
    property bool fired: false

    Shape {
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: piece.fired ? Theme.tokens.accent : piece.fill
            strokeColor: fillColor
            strokeWidth: piece.round * 2
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: piece.outline
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: piece.lit && !piece.fired && piece.rim !== '' ? Theme.tokens.accent : "transparent"
            strokeWidth: 3
            capStyle: ShapePath.RoundCap
            PathSvg {
                path: piece.rim
            }
        }
    }
}
