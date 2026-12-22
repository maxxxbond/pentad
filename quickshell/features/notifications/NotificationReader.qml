pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import qs.components
import qs.theme
import "../../logic/notifications.mjs" as Policy

FocusScope {
    id: root
    objectName: "notification-reader"
    required property var services
    required property var record
    readonly property var message: Policy.notificationText(record)
    readonly property bool pastTitle: view.contentY >= headline.height + copy.spacing
    signal closed()
    Accessible.role: Accessible.Grouping
    Accessible.name: record.app || services.text("Notifications")
    Keys.onPressed: function(event) {
        switch (event.key) {
        case Qt.Key_Escape:
        case Qt.Key_Back: root.closed(); break;
        case Qt.Key_Up: view.scroll(view.contentY - Metrics.controlSmall); break;
        case Qt.Key_Down: view.scroll(view.contentY + Metrics.controlSmall); break;
        case Qt.Key_PageUp: view.scroll(view.contentY - view.height); break;
        case Qt.Key_PageDown: view.scroll(view.contentY + view.height); break;
        case Qt.Key_Home: view.scroll(0); break;
        case Qt.Key_End: view.scroll(view.contentHeight); break;
        default: return;
        }
        event.accepted = true;
    }

    PentadButton {
        id: back
        objectName: "notification-reader-back"
        width: Metrics.controlSmall
        controlHeight: Metrics.controlSmall
        variant: "quiet"
        chevron: "left"
        accessibleName: root.services.text("Back")
        onClicked: root.closed()
    }
    PentadText {
        anchors.left: back.right
        anchors.leftMargin: Metrics.space2
        anchors.right: parent.right
        anchors.verticalCenter: back.verticalCenter
        // Preserve the subject when the large heading has scrolled away; never repeat it at rest.
        text: root.pastTitle ? root.message.headline : (root.record.app || root.services.text("Unknown app"))
        role: root.pastTitle ? "body" : "caption"
        font.weight: root.pastTitle ? Font.DemiBold : Font.Medium
        color: root.pastTitle ? Theme.tokens.text : Theme.tokens.textMuted
        elide: Text.ElideRight
        wrapMode: Text.NoWrap
    }

    Flickable {
        id: view
        objectName: "notification-reader-scroll"
        anchors.top: back.bottom
        anchors.topMargin: Metrics.space3
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        contentWidth: width
        contentHeight: copy.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true
        function scroll(to) {
            cancelFlick();
            contentY = Math.max(0, Math.min(to, contentHeight - height));
        }
        Column {
            id: copy
            x: Metrics.space2
            width: Math.max(0, view.width - Metrics.space2 * 2)
            spacing: Metrics.space3
            PentadText {
                id: headline
                width: parent.width
                text: root.message.headline
                textFormat: Text.PlainText
                role: "title"
                font.weight: Font.DemiBold
            }
            PentadText {
                objectName: "notification-reader-body"
                width: parent.width
                text: root.message.detail
                textFormat: Text.PlainText
                role: "body"
                lineHeight: 1.24
            }
        }
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            width: Metrics.space1
            padding: 0
            visible: view.interactive
            policy: Controls.ScrollBar.AsNeeded
            focusPolicy: Qt.NoFocus
            background: null
            contentItem: Rectangle {
                implicitWidth: Metrics.space1
                radius: width / 2
                color: Theme.tokens.textMuted
                opacity: 0.65
            }
        }
    }
}
