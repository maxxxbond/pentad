import QtQuick
import qs.components
import qs.theme

// What the capsule that grows out of the bar under the island holds, in one layout for every activity
// (logic/island-activities.mjs cardOf, `presentation.card`): a header with the activity's icon, its title
// and one quiet fact at the end; at most two lines of text; then at most two buttons, the activity's own
// action as the primary one. The card is always the same width, so it never jumps with the length of its
// text.
Item {
    id: root
    objectName: 'island-card'
    property var presentation: null
    readonly property int cardWidth: 360
    signal actionRequested(string id)

    readonly property var card: presentation && presentation.card ? presentation.card : null
    readonly property var lines: card ? card.lines || [] : []
    readonly property bool hasButtons: !!card && (!!card.primary || !!card.secondary)
    readonly property real inset: Metrics.space3
    implicitWidth: cardWidth
    implicitHeight: content.implicitHeight + Metrics.space2 + inset

    function toneColor(tone) {
        return tone === 'error' ? Theme.tokens.error : tone === 'warning' ? Theme.tokens.warning
            : tone === 'success' ? Theme.tokens.success : tone === 'accent' ? Theme.tokens.accent : Theme.tokens.textStrong;
    }

    Column {
        id: content
        x: root.inset
        y: Metrics.space2
        width: root.cardWidth - 2 * root.inset
        spacing: Metrics.space2

        Item {
            objectName: 'island-card-header'
            width: parent.width
            height: Math.max(titleText.implicitHeight, Metrics.panelIcon)
            PentadIcon {
                id: headerIcon
                anchors.verticalCenter: parent.verticalCenter
                visible: !!root.card && !!root.card.icon
                source: visible ? Qt.resolvedUrl('../../assets/icons/material/' + root.card.icon + '-symbolic.svg') : ''
                pixelSize: Metrics.panelIcon
                color: root.card ? root.toneColor(root.card.tone) : Theme.tokens.textStrong
            }
            PentadText {
                id: titleText
                objectName: 'island-card-title'
                anchors.left: headerIcon.visible ? headerIcon.right : parent.left
                anchors.leftMargin: headerIcon.visible ? Metrics.space2 : 0
                anchors.right: metaText.visible ? metaText.left : parent.right
                anchors.rightMargin: metaText.visible ? Metrics.space2 : 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.card ? root.card.title : ''
                role: 'body'
                solid: true
                font.weight: Font.DemiBold
                color: Theme.tokens.text
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            PentadText {
                id: metaText
                objectName: 'island-card-meta'
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ''
                textFormat: Text.PlainText
                text: root.card ? root.card.meta || '' : ''
                role: 'caption'
                solid: true
                color: Theme.tokens.textMuted
                font.features: { 'tnum': 1 }
            }
        }

        Repeater {
            model: root.lines
            delegate: PentadText {
                required property var modelData
                objectName: 'island-card-line'
                width: content.width
                textFormat: Text.PlainText
                text: modelData
                role: 'caption'
                solid: true
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }

        Item {
            objectName: 'island-card-actions'
            width: parent.width
            height: Metrics.controlSmall
            visible: root.hasButtons
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                PentadButton {
                    objectName: 'island-card-secondary'
                    visible: !!root.card && !!root.card.secondary
                    controlHeight: Metrics.controlSmall
                    text: visible ? root.card.secondary.label : ''
                    onClicked: root.actionRequested(root.card.secondary.id)
                }
                PentadButton {
                    objectName: 'island-card-action'
                    visible: !!root.card && !!root.card.primary
                    variant: 'primary'
                    controlHeight: Metrics.controlSmall
                    text: visible ? root.card.primary.label : ''
                    onClicked: root.actionRequested(root.card.primary.id)
                }
            }
        }
    }
}
