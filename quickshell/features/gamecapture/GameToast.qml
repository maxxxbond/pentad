import QtQuick
import qs.theme
import qs.components

// A short note in the corner of a game's screen while the bar is hidden there
// (shell/GameToastHost.qml): a clip, a recording or a screenshot was saved, or why not. The same
// row the island would show: an icon in the result's tone, a title and a quieter detail.
Item {
    id: root
    required property var services
    // { tone: 'success' | 'error' | 'recording', title, detail }
    property var toast: null

    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    readonly property string symbol: !toast ? '' : toast.tone === 'error' ? 'screenshot/error' : toast.tone === 'recording' ? 'activity/radio-button-checked' : 'screenshot/check'

    implicitWidth: Math.min(320, row.implicitWidth + 2 * Metrics.space4)
    implicitHeight: Metrics.controlLarge + Metrics.space2

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surface
        capsule: true
        castsShadow: true
        clipContent: false
    }
    Row {
        id: row
        x: Metrics.space4
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space3
        PentadIcon {
            anchors.verticalCenter: parent.verticalCenter
            source: root.symbol ? root.icon(root.symbol) : ''
            pixelSize: Metrics.statusIcon
            color: !root.toast ? Theme.tokens.text : root.toast.tone === 'success' ? Theme.tokens.success : Theme.tokens.error
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            PentadText {
                role: 'body'
                solid: true
                color: Theme.tokens.textStrong
                text: root.toast ? root.toast.title : ''
                wrapMode: Text.NoWrap
                width: Math.min(implicitWidth, 320 - 2 * Metrics.space4 - Metrics.statusIcon - Metrics.space3)
                elide: Text.ElideRight
            }
            PentadText {
                visible: text !== ''
                role: 'caption'
                solid: true
                color: Theme.tokens.textMuted
                text: root.toast ? root.toast.detail : ''
                wrapMode: Text.NoWrap
                width: Math.min(implicitWidth, 320 - 2 * Metrics.space4 - Metrics.statusIcon - Metrics.space3)
                elide: Text.ElideMiddle
            }
        }
    }
}
