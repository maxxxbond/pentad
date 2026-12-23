pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme

ContinuousSurface {
    id: root
    objectName: 'thread-delete-notice'
    required property var services
    readonly property var removal: services.assistant?.recentDeletion || null
    signal restored(string id)
    visible: removal !== null
    implicitHeight: noticeRow.implicitHeight + 2 * Metrics.space1
    height: visible ? implicitHeight : 0
    extent: Metrics.radiusMedium
    fill: Theme.tokens.layerWell

    RowLayout {
        id: noticeRow
        anchors.fill: parent
        anchors.leftMargin: Metrics.space3
        anchors.rightMargin: Metrics.space1
        spacing: Metrics.space1
        PentadText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.removal ? root.services.text('Deleted {title}', {
                title: root.removal.title || root.services.text('Chat')
            }) : ''
            role: 'caption'; wrapMode: Text.NoWrap; elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        PentadButton {
            objectName: 'thread-delete-undo'
            controlHeight: Metrics.controlSmall
            text: root.services.text('Undo')
            accessibleName: root.services.text('Restore deleted chat')
            onClicked: {
                const id = root.removal?.id;
                if (id && root.services.assistant.restoreThread(id)) root.restored(id);
            }
        }
    }
}
