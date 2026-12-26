import QtQuick
import qs.components
import qs.theme

// A line of a result list on a settings card, on the rows' leading and trailing lines.
Item {
    id: root
    property alias title: line.title
    property alias subtitle: line.subtitle
    signal activated
    implicitHeight: line.implicitHeight
    PentadListRow {
        id: line
        x: Metrics.space1
        width: parent.width - 2 * Metrics.space1
        leftPadding: Metrics.settingsRowInset - Metrics.space1
        rightPadding: Metrics.settingsRowInset - Metrics.space1
        onActivated: root.activated()
    }
}
