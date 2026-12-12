import QtQuick
import QtQuick.Shapes
import "../logic/continuous-corners.mjs" as CornerGeometry
import qs.theme

// A surface that hangs from the bar: flush with it along the top, joined to it by a concave
// shoulder on each side, with continuous corners at the bottom. The item is the surface's box at
// rest, shoulders included.
// It grows out of the bar: `shown` is how much of its height is drawn so far, and may pass the
// height for a moment. A host can make it soft (PentadJelly) through `along`, `across` and `neck`.
// The outline is drawn from pieces that never change shape (a rectangle, the bottom cap, the two
// shoulders) and are only moved and scaled, inside a layer of constant size, so a frame of motion
// builds no path and resizes no texture. Content keeps its layout and is not deformed.
Item {
    id: root
    property color fill: Theme.tokens.surface
    property real extent: Metrics.attachedRadius
    property real shoulderSize: Metrics.attachedShoulder
    property real shown: height
    // Scale of the body from the bar seam down, and across from its middle.
    property real along: 1
    property real across: 1
    // px the shoulders grow past their rest size, or shrink when negative.
    property real neck: 0
    // px kept free beside and below the item for the overshoot, the deformation and the shadow.
    property real slack: 0
    // false leaves the outline undrawn (its shape still takes input), for a body that shows its own card.
    property bool drawn: true
    readonly property var cornerGeometry: CornerGeometry.surfaceGeometry(
        Math.max(0, width), Math.max(0, height), extent, shoulderSize, 0)
    readonly property real shoulder: cornerGeometry.shoulder
    readonly property real radius: cornerGeometry.radius
    readonly property real bodyWidth: cornerGeometry.bodyWidth
    default property alias content: contentHost.data
    containmentMask: restShape
    signal contourChanged()
    onWidthChanged: contourChanged()
    onHeightChanged: contourChanged()
    onExtentChanged: contourChanged()
    onShoulderSizeChanged: contourChanged()

    // The outline at rest, never drawn: it answers contains() for pointer input and the input region.
    Shape {
        id: restShape
        anchors.fill: parent
        visible: false
        containsMode: Shape.FillContains
        ShapePath {
            strokeColor: "transparent"
            PathSvg { path: root.cornerGeometry.path || "M 0 0" }
        }
    }
    // The bottom `radius` px of the body: square at the top, a continuous corner on each side below.
    readonly property string capPath: {
        const w = bodyWidth;
        const r = radius;
        let d = `M 0 0 L ${w} 0`;
        const c = { curveTo: (...points) => { d += " C " + points.join(" "); } };
        CornerGeometry.continuousCorner(c, [w, 0], r, [0, 1], [-1, 0]);
        d += ` L ${r} ${r}`;
        CornerGeometry.continuousCorner(c, [r, r], r, [-1, 0], [0, -1]);
        return d + " Z";
    }
    // A shoulder: a square of the shoulder's size whose corner away from the bar and the body is cut
    // by a continuous curve. `left` is the one at the body's left edge. It overlaps the body by 1 px.
    function shoulderPath(left) {
        const s = shoulder;
        let d = "";
        const c = { curveTo: (...points) => { d += " C " + points.join(" "); } };
        if (left) {
            d = `M ${s + 1} 0 L 0 0`;
            CornerGeometry.continuousCorner(c, [0, 0], s, [1, 0], [0, 1]);
            return d + ` L ${s + 1} ${s} Z`;
        }
        d = `M -1 0 L ${s} 0`;
        CornerGeometry.continuousCorner(c, [s, 0], s, [-1, 0], [0, 1]);
        return d + ` L -1 ${s} Z`;
    }

    Item {
        id: silhouette
        readonly property real middle: root.slack + root.width / 2
        readonly property real halfBody: root.bodyWidth / 2 * root.across
        readonly property real neckScale: root.shoulder > 0 ? Math.max(0, root.shoulder + root.neck) / root.shoulder : 1
        x: -root.slack
        width: root.width + 2 * root.slack
        height: root.height + root.slack
        visible: root.drawn
        layer.enabled: root.drawn
        layer.effect: OverlayShadowEffect {}
        Item {
            x: silhouette.middle - root.bodyWidth / 2
            width: root.bodyWidth
            transform: Scale {
                origin.x: root.bodyWidth / 2
                xScale: root.across
                yScale: root.along
            }
            Rectangle {
                width: parent.width
                height: Math.max(0, root.shown - root.radius + 1)
                color: root.fill
                antialiasing: true
            }
            Shape {
                y: root.shown - root.radius
                width: parent.width
                height: root.radius
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: root.fill
                    strokeColor: "transparent"
                    PathSvg { path: root.capPath }
                }
            }
        }
        Shape {
            x: silhouette.middle - silhouette.halfBody - root.shoulder
            width: root.shoulder
            height: root.shoulder
            preferredRendererType: Shape.CurveRenderer
            transform: Scale { origin.x: root.shoulder; xScale: silhouette.neckScale; yScale: silhouette.neckScale }
            ShapePath {
                fillColor: root.fill
                strokeColor: "transparent"
                PathSvg { path: root.shoulderPath(true) }
            }
        }
        Shape {
            x: silhouette.middle + silhouette.halfBody
            width: root.shoulder
            height: root.shoulder
            preferredRendererType: Shape.CurveRenderer
            transform: Scale { xScale: silhouette.neckScale; yScale: silhouette.neckScale }
            ShapePath {
                fillColor: root.fill
                strokeColor: "transparent"
                PathSvg { path: root.shoulderPath(false) }
            }
        }
    }
    Item {
        id: contentHost
        anchors.fill: parent
        clip: true
    }
}
