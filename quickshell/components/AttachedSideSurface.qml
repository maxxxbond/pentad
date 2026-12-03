import QtQuick
import QtQuick.Shapes
import "../logic/continuous-corners.mjs" as CornerGeometry
import qs.theme

// A panel flush with a screen side and the bar, joined to the bar by one concave shoulder.
// The item is the surface's box at rest. A host can make it soft (PentadJelly) through `stretch`,
// `neck` and `acrossScale`: they move the drawn pieces with transforms inside a layer of constant
// size, so a frame of motion builds no path and resizes no texture. Content keeps its place.
Item {
    id: root
    required property string side
    required property Component contentComponent
    property bool loadContent: true
    readonly property alias contentContainer: contentHost
    property real shoulderSize: Metrics.attachedShoulder
    // px the free edge (the one facing the middle of the screen) moves out, or in when negative.
    property real stretch: 0
    // px the shoulder grows past its rest size, or shrinks when negative.
    property real neck: 0
    // Height factor from the top, for a panel that is not flush at the bottom.
    property real acrossScale: 1
    // px kept free around the free edges for `stretch`, `neck` and `acrossScale`.
    property real slack: 0
    // Opacity of the content alone, for a host that fades it in while the outline is already there.
    property real contentOpacity: 1
    readonly property var cornerGeometry: CornerGeometry.surfaceGeometry(Math.max(0, width), Math.max(0, height), 0, shoulderSize)
    readonly property real shoulder: cornerGeometry.shoulder
    readonly property real panelWidth: Math.max(0, width - shoulder)
    readonly property real totalWidth: width
    readonly property real contentX: side === "left" ? 0 : shoulder
    readonly property bool leftSide: side === "left"
    default property alias content: contentHost.data

    implicitWidth: 390 + Metrics.attachedShoulder
    implicitHeight: 600
    containmentMask: restShape
    signal contourChanged()
    onWidthChanged: contourChanged()
    onHeightChanged: contourChanged()
    onSideChanged: contourChanged()
    onShoulderSizeChanged: contourChanged()

    // The outline at rest, never drawn: it answers contains() for pointer input and the input region.
    Shape {
        id: restShape
        anchors.fill: parent
        visible: false
        containsMode: Shape.FillContains
        ShapePath {
            strokeColor: "transparent"
            startX: root.contentX
            startY: 0
            PathLine { x: root.contentX + root.panelWidth; y: 0 }
            PathLine { x: root.contentX + root.panelWidth; y: root.height }
            PathLine { x: root.contentX; y: root.height }
            PathLine { x: root.contentX; y: 0 }
        }
        ShapePath {
            strokeColor: "transparent"
            PathSvg { path: root.leftSide ? root.shoulderPath(root.panelWidth, 0) : root.shoulderPath(0, 0) }
        }
    }
    // The shoulder between the bar above and the panel's free edge: a `size` px square whose corner
    // away from both is cut by a continuous curve. It overlaps the panel by 1 px so no seam shows.
    function shoulderPath(x, lap) {
        const s = shoulder;
        let d = "";
        const c = { curveTo: (x1, y1, x2, y2, x3, y3) => { d += ` C ${x1} ${y1} ${x2} ${y2} ${x3} ${y3}`; } };
        if (leftSide) {
            d = `M ${x - lap} 0 L ${x + s} 0`;
            CornerGeometry.continuousCorner(c, [x + s, 0], s, [-1, 0], [0, 1]);
            return d + ` L ${x - lap} ${s} Z`;
        }
        d = `M ${x + s + lap} 0 L ${x} 0`;
        CornerGeometry.continuousCorner(c, [x, 0], s, [1, 0], [0, 1]);
        return d + ` L ${x + s + lap} ${s} Z`;
    }

    // Only the silhouette is layered; the content sits beside it. Screen edges and the bar seam clip
    // the shadow, so it shows toward the desktop alone.
    Item {
        id: silhouette
        readonly property real origin: root.leftSide ? 0 : root.slack
        // The panel's free edge in this item, after the stretch.
        readonly property real freeEdge: origin + (root.leftSide ? root.panelWidth + root.stretch : root.shoulder - root.stretch)
        x: -origin
        width: root.width + root.slack
        height: root.height + root.slack
        layer.enabled: true
        layer.effect: OverlayShadowEffect {}
        Rectangle {
            x: root.leftSide ? silhouette.origin : silhouette.freeEdge
            width: Math.max(0, root.panelWidth + root.stretch)
            height: root.height * root.acrossScale
            color: Theme.tokens.surface
            antialiasing: true
        }
        Shape {
            x: root.leftSide ? silhouette.freeEdge : silhouette.freeEdge - root.shoulder
            width: root.shoulder
            height: root.shoulder
            preferredRendererType: Shape.CurveRenderer
            transform: Scale {
                origin.x: root.leftSide ? 0 : root.shoulder
                xScale: root.shoulder > 0 ? Math.max(0, root.shoulder + root.neck) / root.shoulder : 1
                yScale: xScale
            }
            ShapePath {
                fillColor: Theme.tokens.surface
                strokeColor: "transparent"
                PathSvg { path: root.shoulderPath(0, 1) }
            }
        }
    }

    Item {
        id: contentHost
        x: root.contentX
        width: root.panelWidth
        height: root.height
        clip: true
        opacity: root.contentOpacity
        Loader {
            anchors.fill: parent
            sourceComponent: root.contentComponent
            active: root.loadContent && root.visible
        }
    }
}
