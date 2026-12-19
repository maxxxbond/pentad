import QtQuick
import QtQuick.Shapes
import qs.components

// Each fill runs through the bar/card seam in one Shape. Only the moving lower edge is clipped.
// 'frame' is in the source capsule's coordinate system (logic/floating-notch.mjs).
Item {
    id: root
    required property var frame
    required property real pad
    required property color surfaceColor
    required property color topColor
    required property color bottomColor
    required property real gradientEnd
    property real tintOpacity: 1
    property bool castShadow: true
    width: frame.width
    height: frame.height
    containmentMask: silhouette
    signal contourChanged()
    onFrameChanged: contourChanged()

    Item {
        anchors.fill: parent
        // The clipped fill casts one shadow, not a pair of shadows at the seam.
        layer.enabled: root.castShadow && root.visible
        layer.effect: OverlayShadowEffect {}
        Item {
            anchors.fill: parent
            clip: root.frame.outerHeight > height
            Shape {
                id: silhouette
                width: root.width
                height: root.frame.outerHeight
                containsMode: Shape.FillContains
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: root.surfaceColor
                    PathSvg { path: root.frame.outer || "M 0 0" }
                }
            }
        }
    }
    Item {
        x: root.pad
        y: root.pad
        width: Math.max(0, root.width - 2 * root.pad)
        height: Math.max(0, root.height - 2 * root.pad)
        clip: root.frame.innerHeight > height
        opacity: root.tintOpacity
        Shape {
            width: parent.width
            height: root.frame.innerHeight
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0
                    y1: root.frame.innerTop
                    x2: 0
                    y2: Math.max(root.frame.innerTop + 1, root.gradientEnd)
                    GradientStop { position: 0; color: root.topColor }
                    GradientStop { position: 1; color: root.bottomColor }
                }
                PathSvg { path: root.frame.inner || "M 0 0" }
            }
        }
    }
}
