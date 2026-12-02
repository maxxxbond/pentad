import QtQuick
import qs.components
import qs.theme

// One activity row inside the island: a toned icon, a title and a quieter detail, centred. On hover an
// activity with a hover action (stopping a recording) swaps its icon and title for that action.
Item {
    id: root
    objectName: 'island-activity'
    property var presentation: null
    property bool hovered: false
    readonly property bool actionShown: hovered && !!presentation && !!presentation.hoverIcon
    readonly property string iconPath: !presentation ? '' : actionShown ? presentation.hoverIcon : presentation.icon
    readonly property color toneColor: !presentation ? Theme.tokens.text
        : presentation.tone === 'error' ? Theme.tokens.error
        : presentation.tone === 'warning' ? Theme.tokens.warning
        : presentation.tone === 'success' ? Theme.tokens.success
        : Qt.alpha(Theme.tokens.text, 0.8)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Metrics.space2
        PentadIcon {
            objectName: 'island-activity-icon'
            anchors.verticalCenter: parent.verticalCenter
            width: Metrics.panelIcon
            height: Metrics.panelIcon
            pixelSize: Metrics.panelIcon
            color: root.toneColor
            accessibleName: title.text
            source: root.iconPath ? Qt.resolvedUrl('../../assets/icons/material/' + root.iconPath + '-symbolic.svg') : ''
        }
        PentadText {
            id: title
            objectName: 'island-activity-title'
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width - 2 * Metrics.space3 - Metrics.panelIcon - row.spacing - (detail.visible ? detail.width + row.spacing : 0))
            text: !root.presentation ? '' : root.actionShown ? root.presentation.hoverTitle : root.presentation.title
            color: Qt.alpha(Theme.tokens.text, 0.92)
            role: 'caption'
            wrapMode: Text.NoWrap
            renderType: Text.NativeRendering
            elide: Text.ElideRight
        }
        PentadText {
            id: detail
            objectName: 'island-activity-detail'
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ''
            text: root.presentation && !root.actionShown ? root.presentation.detail : ''
            color: Theme.tokens.textMuted
            role: 'caption'
            wrapMode: Text.NoWrap
            font.features: { 'tnum': 1 }
            renderType: Text.NativeRendering
        }
    }
}
