import QtQuick
import qs.theme

// The result zone of the tool template: a well that shows what the tool makes, already made
// (a picture, pages, converted text, a swatch, a number). An optional pill at the bottom says
// before and after, the after in accent. Put the content inside; it sits above the pill.
ContinuousSurface {
    id: root
    property string before: ''
    property string after: ''
    default property alias content: holder.data
    // The room left for the content above the pill.
    readonly property real contentHeight: height - (pill.visible ? pill.height + 2 * Metrics.space3 : 0)

    implicitWidth: 340
    implicitHeight: Math.round(width * 0.56)
    extent: Metrics.radiusCard
    fill: Theme.tokens.layerWell

    Item {
        id: holder
        anchors.fill: parent
    }
    Rectangle {
        id: pill
        objectName: 'stage-outcome'
        visible: root.after !== ''
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Metrics.space3 }
        width: Math.min(parent.width - 2 * Metrics.space3, outcomeRow.implicitWidth + 2 * Metrics.space3)
        height: Metrics.controlSmall
        radius: height / 2
        color: Qt.alpha(Theme.tokens.surface, 0.72)
        Row {
            id: outcomeRow
            anchors.centerIn: parent
            spacing: Metrics.space2
            PentadText {
                visible: root.before !== ''
                text: root.before
                role: 'caption'; color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap; font.features: ({ tnum: 1 })
            }
            PentadIcon {
                visible: root.before !== ''
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl('../assets/icons/material/media/arrow-forward-symbolic.svg')
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.textMuted
            }
            PentadText {
                text: root.after
                role: 'caption'; font.weight: Font.DemiBold; color: Theme.tokens.accent
                wrapMode: Text.NoWrap; font.features: ({ tnum: 1 })
            }
        }
    }
}
