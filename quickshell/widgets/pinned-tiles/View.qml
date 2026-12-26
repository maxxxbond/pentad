import QtQuick
import qs.features.bar

// The control center tiles pinned to the bar (Settings → Bar). A press on a tile's details opens
// the right menu.
BarTiles {
    objectName: "bar-pinned-tiles"
    required property string instanceId
    required property var context
    required property var settings
    required property var controller
    signal actionRequested(string action)
    vertical: !!context && context.vertical === true
    onDetailsRequested: actionRequested("right")
}
