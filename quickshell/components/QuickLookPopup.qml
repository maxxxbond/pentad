import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import qs.theme
import '../logic/quick-look.mjs' as Preview

PentadPopup {
    id: popup
    objectName: 'quick-look-popup'
    required property var services
    property Item owner
    property var files: []
    property bool horizontalNavigation: false
    property string fileId: ''
    property bool engaged: false
    property Item restoreItem: null
    property int restoreReason: Qt.TabFocusReason
    property Item restoreFallback: null
    readonly property var file: files.find(entry => entry.id === fileId) || null
    readonly property string fileUri: Preview.previewUri(file)
    readonly property var hostWindow: parent?.Window.window || null

    popupType: Popup.Item
    anchors.centerIn: parent
    modal: true
    dim: false
    margins: Metrics.space2
    padding: Metrics.space3
    width: Math.max(0, Math.min(640, (parent?.width || 0) - 2 * margins))
    height: Math.max(0, Math.min(440, (hostWindow?.height || parent?.height || 0) - 2 * margins))

    function showFile(id, origin, reason = Qt.TabFocusReason) {
        if (!owner?.visible || !Preview.previewUri(files.find(entry => entry.id === id))) return false;
        restoreItem = origin;
        restoreReason = reason;
        fileId = id;
        open();
        return true;
    }

    onFileUriChanged: if (engaged && !fileUri) close();
    Connections {
        target: popup.owner
        function onVisibleChanged() { if (!popup.owner.visible) popup.close(); }
    }
    Connections {
        target: popup.hostWindow
        function onActiveChanged() { if (!popup.hostWindow.active) popup.close(); }
        function onVisibleChanged() { if (!popup.hostWindow.visible) popup.close(); }
        function onVisibilityChanged() { if (popup.hostWindow.visibility === Window.Minimized) popup.close(); }
    }
    onAboutToShow: engaged = true
    onVisibleChanged: if (visible && engaged) body.forceActiveFocus(Qt.ShortcutFocusReason)
    onOpened: if (!body.activeFocus) body.forceActiveFocus(Qt.ShortcutFocusReason)
    onAboutToHide: engaged = false
    onClosed: {
        fileId = '';
        const origin = restoreItem;
        restoreItem = null;
        if (!owner?.visible) return;
        const target = origin?.visible && origin.enabled ? origin : restoreFallback;
        if (target?.visible && target.enabled) target.forceActiveFocus(restoreReason);
    }

    contentItem: ColumnLayout {
        id: body
        spacing: Metrics.space2
        Keys.onPressed: event => {
            if (event.modifiers !== Qt.NoModifier) return;
            const key = event.key;
            if (key === Qt.Key_Space || key === Qt.Key_Escape) {
                if (!event.isAutoRepeat) popup.close();
            } else if (key === Qt.Key_Up || key === Qt.Key_Down
                       || (popup.horizontalNavigation && (key === Qt.Key_Left || key === Qt.Key_Right))) {
                const next = Preview.adjacentPreview(popup.files, popup.fileId,
                    key === Qt.Key_Up || key === Qt.Key_Left ? -1 : 1);
                if (next) popup.fileId = next.id;
            } else if (!content.scrollKey(key)) {
                return;
            }
            event.accepted = true;
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Metrics.space2
            PentadText {
                Layout.fillWidth: true
                text: popup.file?.title || ''
                textFormat: Text.PlainText
                font.weight: Font.Medium
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
            }
            PentadButton {
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                iconSource: Qt.resolvedUrl('../assets/icons/material/close-symbolic.svg')
                accessibleName: popup.services.text('Close')
                onClicked: popup.close()
            }
        }
        QuickLookContent {
            id: content
            Layout.fillWidth: true
            Layout.fillHeight: true
            services: popup.services
            uri: popup.fileUri
            engaged: popup.engaged
        }
    }
}
