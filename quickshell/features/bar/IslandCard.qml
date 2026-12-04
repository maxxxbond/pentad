import QtQuick
import qs.components
import qs.theme

// The card that drops below the island: what the compact island only hints at. A 40 px toned disc, the
// title and one quieter line, and the activity's action as the card's one primary button. Its 12 px
// padding around the 40 px disc makes the 32 px corner of the dropped surface concentric with the disc.
Item {
    id: root
    objectName: 'island-card'
    property var presentation: null
    signal actionRequested()
    readonly property real padding: Metrics.space3
    readonly property string actionText: presentation ? presentation.action || '' : ''
    implicitWidth: 320
    implicitHeight: 2 * padding + badge.height

    function pop() { badge.pop(); }

    IslandBadge {
        id: badge
        x: root.padding
        anchors.verticalCenter: parent.verticalCenter
        size: Metrics.space6 + Metrics.space2
        presentation: root.presentation
        accessibleName: title.text
    }
    Column {
        anchors.left: badge.right
        anchors.leftMargin: root.padding
        anchors.right: action.visible ? action.left : parent.right
        anchors.rightMargin: root.padding
        anchors.verticalCenter: parent.verticalCenter
        PentadText {
            id: title
            objectName: 'island-card-title'
            width: parent.width
            text: root.presentation ? root.presentation.title || '' : ''
            role: 'body'
            solid: true
            font.weight: Font.Medium
            color: Theme.tokens.text
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
        PentadText {
            objectName: 'island-card-detail'
            width: parent.width
            visible: text !== ''
            text: root.presentation ? root.presentation.detail || '' : ''
            role: 'caption'
            solid: true
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            font.features: { 'tnum': 1 }
            renderType: Text.NativeRendering
        }
    }
    PentadButton {
        id: action
        objectName: 'island-card-action'
        anchors.right: parent.right
        anchors.rightMargin: root.padding
        anchors.verticalCenter: parent.verticalCenter
        visible: root.actionText !== ''
        variant: 'primary'
        controlHeight: Metrics.controlSmall
        text: root.actionText
        onClicked: root.actionRequested()
    }
}
