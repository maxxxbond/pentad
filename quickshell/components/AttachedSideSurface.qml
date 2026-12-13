import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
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
    property real shoulderSize: Metrics.attachedShoulder
    // px the free edge (the one facing the middle of the screen) moves out, or in when negative.
    property real stretch: 0
    // px the shoulder grows past its rest size, or shrinks when negative.
    property real neck: 0
    // Height factor from the top, for a panel that is not flush at the bottom.
    property real acrossScale: 1
    // px kept free around the free edges for `stretch`, `neck` and `acrossScale`.
    property real slack: 0
    // A panel that hangs apart from the bar (a transparent bar has none to join): no shoulder, flush
    // with its screen edge, this continuous radius on the corners toward the middle of the screen
    // (the bottom one only with `roundBottom`), and `edgeRoom` px kept for the shadow above it.
    property real cornerRadius: 0
    property bool roundBottom: false
    property real edgeRoom: 0
    readonly property bool floating: cornerRadius > 0
    readonly property var cardGeometry: CornerGeometry.sidePanelGeometry(Math.max(0, panelWidth), Math.max(0, height),
        cornerRadius, side, roundBottom)
    // Opacity of the content alone, for a host that fades it in while the outline is already there.
    property real contentOpacity: 1
    readonly property var cornerGeometry: CornerGeometry.surfaceGeometry(Math.max(0, width), Math.max(0, height), 0, shoulderSize)
    readonly property real shoulder: cornerGeometry.shoulder
    readonly property real panelWidth: Math.max(0, width - shoulder)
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
    onCornerRadiusChanged: contourChanged()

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
            PathSvg { path: root.floating ? root.cardGeometry.path || "M 0 0"
                : `M ${root.contentX} 0 L ${root.contentX + root.panelWidth} 0 L ${root.contentX + root.panelWidth} ${root.height} L ${root.contentX} ${root.height} Z` }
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
        readonly property real origin: root.leftSide ? root.edgeRoom : root.slack
        // The panel's free edge in this item, after the stretch.
        readonly property real freeEdge: origin + (root.leftSide ? root.panelWidth + root.stretch : root.shoulder - root.stretch)
        x: -origin
        y: -root.edgeRoom
        width: root.width + root.slack + root.edgeRoom
        height: root.height + root.slack + root.edgeRoom
        layer.enabled: true
        layer.effect: OverlayShadowEffect {}
        Rectangle {
            visible: !root.floating
            y: root.edgeRoom
            x: root.leftSide ? silhouette.origin : silhouette.freeEdge
            width: Math.max(0, root.panelWidth + root.stretch)
            height: root.height * root.acrossScale
            color: Theme.tokens.surface
            antialiasing: true
        }
        // The floating card: drawn at rest size and scaled for the stretch, so motion builds no path.
        Shape {
            visible: root.floating
            x: root.leftSide ? silhouette.origin : silhouette.freeEdge
            y: root.edgeRoom
            width: root.panelWidth
            height: root.height
            preferredRendererType: Shape.CurveRenderer
            transform: Scale {
                origin.x: 0
                xScale: root.panelWidth > 0 ? Math.max(0, root.panelWidth + root.stretch) / root.panelWidth : 1
                yScale: root.acrossScale
            }
            ShapePath {
                fillColor: Theme.tokens.surface
                strokeColor: "transparent"
                PathSvg { path: root.cardGeometry.path || "M 0 0" }
            }
        }
        Shape {
            visible: root.shoulder > 0
            y: root.edgeRoom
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

    Shape {
        id: cardMaskShape
        x: root.contentX
        width: root.panelWidth
        height: root.height
        visible: root.floating
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Qt.alpha(Theme.tokens.surface, 1)
            strokeColor: "transparent"
            PathSvg { path: root.cardGeometry.path || "M 0 0" }
        }
    }
    ShaderEffectSource {
        id: cardMask
        sourceItem: root.floating ? cardMaskShape : null
        visible: false
        hideSource: true
        live: root.floating
    }
    Item {
        id: contentHost
        x: root.contentX
        width: root.panelWidth
        height: root.height
        clip: true
        opacity: root.contentOpacity
        // A floating card's content is held inside its rounded corners.
        layer.enabled: root.floating
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: cardMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Loader {
            anchors.fill: parent
            sourceComponent: root.contentComponent
            active: root.loadContent && root.visible
        }
    }
}
