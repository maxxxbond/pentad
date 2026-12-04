import QtQuick
import qs.components
import qs.theme

// One activity row inside the island: a toned icon (a progress ring while work runs), a title and a
// quieter detail, centred. On hover an
// activity with a hover action (stopping a recording) swaps its icon and title for that action. A widget's
// activity (services.island) may bring its own SVG as `iconUrl` / `hoverIconUrl`.
Item {
    id: root
    objectName: 'island-activity'
    property var presentation: null
    property bool hovered: false
    readonly property bool actionShown: hovered && !!presentation && !!presentation.hoverTitle
    readonly property bool hoverIconGiven: actionShown && (!!presentation.hoverIcon || !!presentation.hoverIconUrl)
    readonly property string iconPath: !presentation ? '' : hoverIconGiven ? presentation.hoverIcon || '' : presentation.icon || ''
    readonly property string iconUrl: !presentation ? '' : hoverIconGiven ? presentation.hoverIconUrl || '' : presentation.iconUrl || ''
    readonly property color toneColor: !presentation ? Theme.tokens.text
        : presentation.tone === 'error' ? Theme.tokens.error
        : presentation.tone === 'warning' ? Theme.tokens.warning
        : presentation.tone === 'success' ? Theme.tokens.success
        : Theme.tokens.textStrong

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Metrics.space2
        PentadProgressRing {
            objectName: 'island-activity-progress'
            anchors.verticalCenter: parent.verticalCenter
            visible: !!root.presentation && root.presentation.busy === true && !root.actionShown
            running: visible
            progress: root.presentation && typeof root.presentation.progress === 'number' ? root.presentation.progress : -1
            width: Metrics.panelIcon
            height: Metrics.panelIcon
        }
        PentadIcon {
            objectName: 'island-activity-icon'
            visible: !(root.presentation && root.presentation.busy === true && !root.actionShown)
            anchors.verticalCenter: parent.verticalCenter
            width: Metrics.panelIcon
            height: Metrics.panelIcon
            pixelSize: Metrics.panelIcon
            color: root.toneColor
            accessibleName: title.text
            source: root.iconUrl !== '' ? root.iconUrl
                : root.iconPath ? Qt.resolvedUrl('../../assets/icons/material/' + root.iconPath + '-symbolic.svg') : ''
        }
        PentadText {
            id: title
            objectName: 'island-activity-title'
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width - 2 * Metrics.space3 - Metrics.panelIcon - row.spacing - (detail.visible ? detail.width + row.spacing : 0))
            text: !root.presentation ? '' : root.actionShown ? root.presentation.hoverTitle : root.presentation.title
            color: Theme.tokens.text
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
