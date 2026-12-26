pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.theme
import '../logic/clock.mjs' as Clock
import '../logic/quick-look.mjs' as Preview

Item {
    id: root
    objectName: 'quick-look-content'
    required property var services
    required property string uri
    property bool engaged: true
    readonly property SpotlightFilePreview job: request.item as SpotlightFilePreview
    readonly property var reply: job?.reply || null
    readonly property var decoder: player.item
    readonly property string kind: Preview.previewKind(reply)
    readonly property bool media: kind === 'audio' || kind === 'video'
    property bool playbackRequested: false

    function scrollKey(key) {
        if (kind !== 'text') return false;
        const end = Math.max(0, documentView.contentHeight - documentView.height);
        switch (key) {
        case Qt.Key_Home: documentView.contentY = 0; break;
        case Qt.Key_End: documentView.contentY = end; break;
        case Qt.Key_PageUp:
        case Qt.Key_PageDown:
            const step = key === Qt.Key_PageUp ? -1 : 1;
            documentView.contentY = Math.max(0, Math.min(end, documentView.contentY + step * documentView.height));
            break;
        default: return false;
        }
        return true;
    }

    onUriChanged: {
        playbackRequested = false;
        if (request) {
            request.active = false;
            request.active = true;
        }
        if (documentView) documentView.contentY = 0;
    }
    onEngagedChanged: if (!engaged) playbackRequested = false;
    onVisibleChanged: if (!visible) playbackRequested = false;

    Loader {
        id: request
        sourceComponent: root.engaged && root.visible && root.uri ? worker : null
    }
    Component {
        id: worker
        SpotlightFilePreview {
            services: root.services
            uri: root.uri
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Metrics.space2

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Image {
                id: picture
                objectName: 'quick-look-image'
                anchors.fill: parent
                source: root.reply?.image || ''
                visible: !root.decoder?.hasFrame
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
            }
            Loader {
                id: player
                anchors.fill: parent
                active: root.engaged && root.visible && root.playbackRequested && !!root.reply?.playbackUri
                // The metadata and artwork still work without QtMultimedia.
                source: Qt.resolvedUrl('QuickLookMedia.qml')
                onLoaded: {
                    root.decoder.pinnedSource = root.reply.playbackUri;
                    root.decoder.toggle();
                }
            }

            PentadIcon {
                anchors.centerIn: parent
                visible: root.media && picture.status !== Image.Ready && !root.decoder?.hasFrame
                source: Qt.resolvedUrl(root.kind === 'audio'
                    ? '../assets/icons/material/media/music-note-symbolic.svg'
                    : '../assets/icons/material/tools/movie-symbolic.svg')
                pixelSize: Metrics.space6
                color: Theme.tokens.textMuted
            }

            PentadScrollView {
                anchors.fill: parent
                visible: root.kind === 'text'
                Flickable {
                    id: documentView
                    objectName: 'quick-look-text'
                    clip: true
                    contentWidth: width
                    contentHeight: document.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    PentadText {
                        id: document
                        objectName: 'quick-look-text-body'
                        width: Math.max(0, documentView.width - Metrics.space3)
                        text: root.kind === 'text' ? root.reply.text : ''
                        font.family: Theme.monospaceFamily
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }

            PentadText {
                anchors.centerIn: parent
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                color: Theme.tokens.textMuted
                visible: !root.kind || (root.kind === 'picture' && picture.status !== Image.Ready)
                text: !root.reply || picture.status === Image.Loading ? root.services.text('Loading…')
                    : root.reply.reason === 'too-large' ? root.services.text('This file is too large to preview.')
                    : root.reply.reason === 'unsupported-format' ? root.services.text('This file format cannot be previewed.')
                    : root.services.text('Preview unavailable')
            }
        }

        PentadText {
            Layout.fillWidth: true
            visible: root.kind === 'text' && !!root.reply.truncated
            text: root.services.text('Only the beginning is shown')
            color: Theme.tokens.textMuted
            role: 'caption'
        }
        PentadText {
            Layout.fillWidth: true
            visible: root.kind === 'audio' && (!!root.reply.title || !!root.reply.artist)
            text: root.kind === 'audio' ? [root.reply.title, root.reply.artist].filter(Boolean).join(' · ') : ''
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.media
            spacing: Metrics.space2
            PentadButton {
                objectName: 'quick-look-play'
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                iconSource: Qt.resolvedUrl(root.decoder?.playing
                    ? '../assets/icons/material/media/pause-symbolic.svg'
                    : '../assets/icons/material/media/play-arrow-symbolic.svg')
                accessibleName: root.services.text(root.decoder?.playing ? 'Pause preview' : 'Play preview')
                requestedEnabled: !!root.reply?.playbackUri && player.status !== Loader.Error && !root.decoder?.broken
                onClicked: {
                    if (root.decoder) root.decoder.toggle();
                    else root.playbackRequested = true;
                }
            }
            PentadText {
                Layout.fillWidth: true
                readonly property real duration: root.decoder?.duration || root.reply?.duration || 0
                readonly property string position: Clock.formatTimer(root.decoder?.position || 0)
                    + (duration > 0 ? ' / ' + Clock.formatTimer(duration) : '')
                readonly property string dimensions: root.reply?.width > 0 && root.reply?.height > 0
                    ? root.reply.width + ' × ' + root.reply.height : ''
                text: player.status === Loader.Error || root.decoder?.broken
                    ? root.services.text('Playback unavailable') : [position, dimensions].filter(Boolean).join(' · ')
                textFormat: Text.PlainText
                color: Theme.tokens.textMuted
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                role: 'caption'
            }
        }
    }
}
