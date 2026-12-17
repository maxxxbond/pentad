import QtQuick
import qs.components
import qs.theme

// Rows flatten onto this card exactly as they do inside a SettingsSection.
ContinuousSurface {
    default property alias rows: rowColumn.data
    width: parent ? parent.width : 0
    implicitHeight: rowColumn.implicitHeight
    fill: Theme.tokens.surfaceRaised
    extent: Metrics.radiusCard
    Column {
        id: rowColumn
        objectName: "settings-section-fields"
        width: parent.width
    }
}
