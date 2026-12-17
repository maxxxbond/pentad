import QtQuick
import qs.components
import qs.theme

// A card the shell draws for what the assistant did or wants to do: a 32 px well, a title and a
// line under it, buttons on the right below. The chat and the Activity feed draw the same card.
Item {
    id: card
    property string symbol: ''
    property color ink: Theme.tokens.textStrong
    property color wellFill: Theme.tokens.layerWell
    property string title: ''
    property string detail: ''
    property string note: ''
    property bool dim: false
    // Inside another card (a chat's entry in the journal) the card draws no surface of its own.
    property bool flat: false
    default property alias buttons: buttonRow.data
    readonly property bool hasButtons: buttonRow.children.length > 0 && buttonRow.implicitWidth > 0
    height: body.height + (hasButtons ? buttonRow.height + Metrics.space2 : 0) + 2 * Metrics.space2
    Accessible.role: Accessible.Grouping
    Accessible.name: [title, detail, note].filter(Boolean).join(', ')
    ContinuousSurface {
        visible: !card.flat
        anchors.fill: parent
        fill: Theme.tokens.layerWash
        extent: Metrics.radiusCard
    }
    Item {
        id: body
        x: Metrics.space2
        y: Metrics.space2
        width: parent.width - 2 * Metrics.space2
        height: Math.max(32, words.implicitHeight)
        Rectangle {
            id: well
            width: 32
            height: 32
            // The same well as the feed's rows: one shape for the same kind of mark.
            radius: Metrics.radiusMedium
            color: card.wellFill
            PentadIcon {
                anchors.centerIn: parent
                source: card.symbol ? Qt.resolvedUrl('../../assets/icons/material/' + card.symbol + '-symbolic.svg') : ''
                color: card.ink
                pixelSize: Metrics.panelIcon + 2
                Accessible.ignored: true
            }
        }
        Column {
            id: words
            anchors {
                left: well.right
                leftMargin: Metrics.space2
                right: parent.right
            }
            // Level with the well when short; taller words start at its top instead of rising
            // out of the card.
            y: Math.max(0, (well.height - implicitHeight) / 2)
            spacing: Metrics.space1 / 2
            PentadText {
                width: parent.width
                text: card.title
                font.weight: Font.Medium
                color: card.dim ? Theme.tokens.textMuted : Theme.tokens.text
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
            PentadText {
                width: parent.width
                visible: text !== ''
                text: card.detail
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
            PentadText {
                width: parent.width
                visible: text !== ''
                text: card.note
                role: 'caption'
                color: Theme.tokens.warning
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
        }
    }
    Row {
        id: buttonRow
        anchors {
            right: parent.right
            rightMargin: Metrics.space2
            bottom: parent.bottom
            bottomMargin: Metrics.space2
        }
        spacing: Metrics.space2
    }
}
