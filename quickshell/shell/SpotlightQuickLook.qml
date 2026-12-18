import QtQuick
import qs.components
import qs.services
import qs.theme
import '../logic/spotlight-providers.mjs' as Search
import '../logic/stash-view.mjs' as Stash

Item {
    id: sheet
    objectName: 'spotlight-quick-look'
    required property var services
    required property var result
    readonly property var spotlight: services.spotlight
    readonly property string uri: Search.quickLookUri(result)
    // A delayed batch of results must never redirect an action to a different file.
    readonly property bool actionable: !!preview.reply?.available && !!uri && !services.preview && !services.safeMode
        && !spotlight.pending && spotlight.visible && spotlight.page === 'details'
        && uri === Search.quickLookUri(spotlight.selectedResult)
    property string requestId: ''
    property bool added: false
    property string failure: ''
    function reveal() {
        if (actionable) spotlight.runAction('reveal');
    }
    function stash() {
        if (!actionable || !services.shelf?.writable || requestId || added) return;
        failure = '';
        requestId = services.shelf.addUris([uri]);
    }
    Connections {
        target: sheet.services.shelf || null
        function onCommandFinished(id, reply) {
            if (!sheet.requestId || id !== sheet.requestId) return;
            sheet.requestId = '';
            sheet.added = reply.ok;
            if (!reply.ok) sheet.failure = Stash.stashFailureText(reply.reason, sheet.services.i18n)
                || sheet.services.text('Could not add this to Stash.');
        }
    }
    SpotlightFilePreview {
        id: preview
        services: sheet.services
        uri: sheet.uri
    }
    Item {
        id: stage
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: footer.top; margins: Metrics.space2 }
        Image {
            id: picture
            objectName: 'spotlight-quick-look-image'
            anchors.fill: parent
            source: preview.reply?.image || ''
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectFit
        }
        PentadText {
            objectName: 'spotlight-quick-look-status'
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            color: Theme.tokens.textMuted
            visible: picture.status !== Image.Ready
            text: !preview.reply || picture.status === Image.Loading ? sheet.services.text('Loading…')
                : preview.reply.reason === 'too-large' ? sheet.services.text('This file is too large to preview.')
                : preview.reply.reason === 'unsupported-format' ? sheet.services.text('This file format cannot be previewed.')
                : sheet.services.text('Preview unavailable')
        }
    }
    Item {
        id: footer
        x: Metrics.space2
        width: Math.max(0, parent.width - 2 * x)
        height: buttons.height + (narrow ? labels.height + Metrics.space2 : 0)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space2
        readonly property bool narrow: width < show.implicitWidth + save.implicitWidth + 180
        Column {
            id: labels
            y: footer.narrow ? 0 : (parent.height - height) / 2
            width: footer.narrow ? parent.width : Math.max(0, buttons.x - Metrics.space3)
            PentadText {
                width: parent.width
                text: sheet.result?.title || ''
                font.weight: Font.Medium
                solid: true
                textFormat: Text.PlainText
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
            }
            PentadText {
                width: parent.width
                text: sheet.failure || sheet.result?.subtitle || ''
                role: 'caption'
                color: sheet.failure ? Theme.tokens.error : Theme.tokens.textMuted
                solid: true
                textFormat: Text.PlainText
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
            }
        }
        Row {
            id: buttons
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Metrics.space2
            readonly property int room: Math.max(0, (footer.width - spacing) / 2)
            PentadButton {
                id: show
                objectName: 'spotlight-quick-look-folder'
                width: Math.min(implicitWidth, buttons.room)
                focusPolicy: Qt.NoFocus
                requestedEnabled: sheet.actionable
                text: sheet.services.text('Show in folder')
                onClicked: sheet.reveal()
            }
            PentadButton {
                id: save
                objectName: 'spotlight-quick-look-stash'
                width: Math.min(implicitWidth, buttons.room)
                focusPolicy: Qt.NoFocus
                pending: !!sheet.requestId
                requestedEnabled: sheet.actionable && !!sheet.services.shelf?.writable && !sheet.added
                text: sheet.added ? sheet.services.text('Added to Stash') : sheet.services.text('Add to Stash')
                variant: 'primary'
                onClicked: sheet.stash()
            }
        }
    }
}
