pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// The result zone of a readout tool: every value the tool read from its input, one PentadReadout
// row each, together in one well, all visible at once. `rows` is
// [{ id, label, value, emphasized?, maxHeight? }]; `emphasized` sets the one main answer in title
// size and `maxHeight` lets a long value scroll inside its row.
ContinuousSurface {
    id: root
    property var rows: []
    // Rows are named `<rowObjectPrefix>-<id>` so tests and fixtures can find them.
    property string rowObjectPrefix: 'readout'
    signal copied(string id)

    implicitWidth: 340
    implicitHeight: list.implicitHeight + 2 * Metrics.space1
    extent: Metrics.radiusCard
    fill: Theme.tokens.layerWell

    Column {
        id: list
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Metrics.space1 }
        Repeater {
            model: root.rows
            delegate: PentadReadout {
                required property var modelData
                objectName: root.rowObjectPrefix + '-' + modelData.id
                width: list.width
                label: modelData.label
                value: modelData.value
                emphasized: modelData.emphasized === true
                valueMaxHeight: modelData.maxHeight || 0
                onCopied: root.copied(modelData.id)
            }
        }
    }
}
