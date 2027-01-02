pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// A passive number, never a button. It grows for additional digits without moving their advance.
Item {
    id: badge
    property int count: -1
    property bool hideZero: true
    property string accessibleName: String(count)
    readonly property bool shown: count >= 0 && (!hideZero || count > 0)

    visible: shown
    implicitHeight: Metrics.space4
    implicitWidth: shown ? Math.max(implicitHeight, countLabel.implicitWidth + 2 * Metrics.space1) : 0
    width: implicitWidth
    height: implicitHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: accessibleName
    Accessible.ignored: !shown || accessibleName === ""

    Rectangle {
        anchors.fill: parent
        color: Theme.tokens.surfaceOverlay
        radius: Metrics.radiusPill
    }
    PentadText {
        id: countLabel
        anchors.centerIn: parent
        text: String(badge.count)
        role: "caption"
        font.weight: Font.Medium
        color: Theme.tokens.textMuted
        font.features: ({ tnum: 1 })
        wrapMode: Text.NoWrap
        Accessible.ignored: true
    }
}
