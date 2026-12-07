import QtQuick
import qs.components
import qs.theme

// What the capsule that grows out of the bar under the island holds: only what the island does not say
// already (`presentation.more`: a game's name, a file, the apps that wrote) and the activity's action as
// the one primary button. The capsule is the button's height plus a 4 px rim, so its ends are concentric
// with the button's; text alone keeps the same height. The island's icon and fact are never repeated.
Item {
    id: root
    objectName: 'island-card'
    property var presentation: null
    property real maximumWidth: 360
    signal actionRequested()
    readonly property real rim: Metrics.attachedRim
    readonly property string moreText: presentation ? presentation.more || '' : ''
    readonly property string actionText: presentation ? presentation.action || '' : ''
    // Text stands as far from the capsule's round end as the button's label from its own.
    readonly property real textInset: Metrics.space3 + 2
    readonly property real buttonWidth: actionText !== '' ? action.implicitWidth : 0
    readonly property real textWidth: moreText === '' ? 0
        : Math.min(Math.ceil(moreMetrics.advanceWidth), maximumWidth - textInset - (actionText !== '' ? Metrics.space2 + buttonWidth + rim : textInset))
    implicitWidth: (moreText !== '' ? textInset + textWidth : rim)
        + (actionText !== '' ? (moreText !== '' ? Metrics.space2 : 0) + buttonWidth + rim : (moreText !== '' ? textInset : rim))
    implicitHeight: Metrics.controlSmall + 2 * rim

    TextMetrics { id: moreMetrics; font: more.font; text: root.moreText }

    PentadText {
        id: more
        objectName: 'island-card-more'
        x: root.textInset
        anchors.verticalCenter: parent.verticalCenter
        visible: text !== ''
        width: root.textWidth
        text: root.moreText
        role: 'caption'
        color: Theme.tokens.textMuted
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        font.features: { 'tnum': 1 }
        renderType: Text.NativeRendering
    }
    PentadButton {
        id: action
        objectName: 'island-card-action'
        anchors.right: parent.right
        anchors.rightMargin: root.rim
        anchors.verticalCenter: parent.verticalCenter
        visible: root.actionText !== ''
        variant: 'primary'
        controlHeight: Metrics.controlSmall
        text: root.actionText
        onClicked: root.actionRequested()
    }
}
