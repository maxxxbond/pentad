pragma Singleton
import QtQml
import "../logic/bar-edge.mjs" as BarEdge

// Where the bar stands (Settings → Bar → Position), for everything that keeps clear of it or opens
// from it: popovers, hints, notification cards, overlays. shell/OutputHost.qml writes it.
QtObject {
    property string edge: "top"
    property int barHeight: 40
    readonly property bool top: edge === "top"
    readonly property bool vertical: BarEdge.isVertical(edge)
    // How far the bar reaches into the screen from its edge.
    readonly property int size: BarEdge.thickness(edge, barHeight)
    readonly property var insets: BarEdge.insets(edge, size)
}
