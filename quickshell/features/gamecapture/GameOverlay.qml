pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules

// The game overlay's card (shell/GameOverlayHost.qml): what instant replay is doing, the saves it
// offers, a session recording, a screenshot, and the newest captures of the clips folder. A clip
// opens in the editor (ClipEditor.qml). Esc goes back from the editor, then closes.
Item {
    id: root
    required property var services
    readonly property var capture: services.instantReplay
    signal closeRequested
    // A capture to edit by path ('' for the list); follows services.instantReplay.editing.
    readonly property string editingPath: capture ? capture.editing : ''
    readonly property var editingCapture: editingPath ? (capture.captures.find(item => item.path === editingPath) || {
            path: editingPath,
            kind: Rules.captureKind(editingPath) || 'clip',
            modified: 0,
            bytes: 0
        }) : null
    // Ticks the recording clock while the card is open.
    property double now: Date.now()
    readonly property var status: Rules.overlayStatus({
        settings: capture.settings,
        enabled: capture.enabled,
        gameOpen: capture.gameOpen,
        available: capture.available,
        active: capture.active,
        failed: capture.failed,
        recording: capture.recording,
        recordingSeconds: capture.recordingSince > 0 ? (now - capture.recordingSince) / 1000 : 0,
        bytes: capture.bufferBytes,
        storage: capture.bufferStorage
    }, t)
    readonly property var quickSaves: Rules.quickSaves(capture.settings.seconds)
    readonly property int padding: Metrics.space5
    readonly property int columns: 3

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function kindLabel(kind) {
        return kind === 'recording' ? t('Recording') : kind === 'screenshot' ? t('Screenshot') : t('Clip');
    }
    function timeLabel(modified) {
        return modified > 0 ? Qt.formatTime(new Date(modified), 'hh:mm') : '';
    }
    function openCapture(item) {
        if (item.kind === 'screenshot') {
            capture.openCapture(item.path);
            closeRequested();
        } else {
            capture.editing = item.path;
        }
    }

    implicitHeight: column.implicitHeight + 2 * padding
    focus: true
    Keys.onEscapePressed: {
        if (root.editingPath)
            capture.editing = '';
        else
            root.closeRequested();
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.visible && root.capture.recording
        onTriggered: root.now = Date.now()
    }

    Column {
        id: column
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        spacing: Metrics.space5

        // ---- the list ----
        // What the buffer does, and Close.
        Item {
            visible: !root.editingPath
            width: parent.width
            height: Metrics.controlMedium
            Rectangle {
                id: dot
                objectName: 'game-overlay-status-dot'
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 10
                radius: width / 2
                color: root.status.tone === 'recording' || root.status.tone === 'error' ? Theme.tokens.error : root.status.tone === 'active' ? Theme.tokens.success : Theme.tokens.textFaint
            }
            Column {
                anchors.left: dot.right
                anchors.leftMargin: Metrics.space3
                anchors.right: close.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    role: 'section'
                    solid: true
                    color: Theme.tokens.textStrong
                    text: root.status.title
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    visible: text !== ''
                    role: 'caption'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: root.status.detail
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
            PentadButton {
                id: close
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.controlMedium
                iconSource: root.icon('media/close')
                iconSize: Metrics.statusIcon
                accessibleName: root.t('Close')
                onClicked: root.closeRequested()
            }
        }

        // Save, record, screenshot.
        Flow {
            visible: !root.editingPath
            width: parent.width
            spacing: Metrics.space2
            PentadButton {
                objectName: 'game-overlay-save'
                visible: root.capture.enabled
                variant: 'primary'
                leadingIcon: root.icon('screenshot/save')
                text: root.t('Save last {length}', {
                    length: Rules.formatLength(root.capture.settings.seconds)
                })
                enabled: root.capture.active && !root.capture.saving
                onClicked: root.capture.saveLast(0)
            }
            Repeater {
                model: root.capture.enabled ? root.quickSaves : []
                delegate: PentadButton {
                    required property var modelData
                    text: Rules.formatLength(modelData.seconds)
                    accessibleName: root.t('Save last {length}', {
                        length: Rules.formatLength(modelData.seconds)
                    })
                    enabled: root.capture.active && !root.capture.saving
                    onClicked: root.capture.saveLast(modelData.seconds)
                }
            }
            PentadButton {
                objectName: 'game-overlay-record'
                leadingIcon: root.icon(root.capture.recording ? 'activity/stop-circle' : 'activity/radio-button-checked')
                text: root.capture.recording ? root.t('Stop recording') : root.t('Record')
                onClicked: root.capture.toggleRecording()
            }
            PentadButton {
                objectName: 'game-overlay-screenshot'
                leadingIcon: root.icon('media/photo-camera')
                text: root.t('Screenshot')
                // The overlay steps aside first, so the picture shows the game alone.
                onClicked: root.capture.screenshotAfterOverlay()
            }
            // Today's clips joined into one video (services/GameHub.qml); it lands in the clips
            // folder as Highlights_<date>.mp4 and the island shows the job.
            PentadButton {
                objectName: 'game-overlay-highlights'
                visible: !!root.services.gameHub
                leadingIcon: root.icon('activity/movie-edit')
                text: root.services.gameHub && root.services.gameHub.reelState === 'working' ? root.t('Making highlights') : root.services.gameHub && root.services.gameHub.reelState === 'few' ? root.t('Not enough clips today') : root.t('Highlights of the day')
                enabled: !!root.services.gameHub && root.services.gameHub.reelState !== 'working'
                onClicked: root.services.gameHub.makeReel()
            }
            PentadButton {
                visible: !root.capture.enabled && !!root.services.settings
                variant: 'quiet'
                text: root.t('Turn on in Settings')
                onClicked: {
                    root.services.settings.openPage('games');
                    root.closeRequested();
                }
            }
        }
        // The newest captures.
        Column {
            visible: !root.editingPath
            width: parent.width
            spacing: Metrics.space3
            Item {
                width: parent.width
                height: Metrics.controlSmall
                PentadText {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    role: 'body'
                    color: Theme.tokens.textMuted
                    text: root.t('Recent captures')
                }
                PentadButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    controlHeight: Metrics.controlSmall
                    variant: 'quiet'
                    leadingIcon: root.icon('tools/folder-open')
                    text: root.t('Open folder')
                    enabled: root.capture.directory !== ''
                    onClicked: {
                        root.capture.showFolder();
                        root.closeRequested();
                    }
                }
            }
            PentadText {
                visible: root.capture.captures.length === 0
                width: parent.width
                role: 'body'
                color: Theme.tokens.textMuted
                text: root.t('Clips, recordings and screenshots appear here.')
            }
            Flow {
                id: grid
                width: parent.width
                spacing: Metrics.space3
                readonly property real tileWidth: Math.floor((width - (root.columns - 1) * spacing) / root.columns)
                Repeater {
                    model: root.capture.captures.slice(0, 6)
                    delegate: Item {
                        id: tile
                        required property var modelData
                        width: grid.tileWidth
                        height: picture.height + Metrics.space2 + label.height
                        // Rounded like the cards around it; the picture is clipped to the same corners.
                        ContinuousSurface {
                            id: picture
                            width: parent.width
                            height: Math.round(width * 9 / 16)
                            extent: Metrics.radiusMedium
                            fill: Theme.tokens.layerWell
                            PentadIcon {
                                anchors.centerIn: parent
                                visible: thumb.status !== Image.Ready
                                source: root.icon(tile.modelData.kind === 'screenshot' ? 'tools/image' : 'tools/movie')
                                pixelSize: Metrics.statusIcon
                                color: Theme.tokens.textFaint
                            }
                            Image {
                                id: thumb
                                anchors.fill: parent
                                source: root.capture.thumbnailFor(tile.modelData)
                                sourceSize.width: 320
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                            }
                            // On hover: what a press does.
                            Rectangle {
                                anchors.fill: parent
                                visible: tileArea.containsMouse
                                color: Theme.tokens.scrim
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Metrics.controlMedium
                                    height: width
                                    radius: width / 2
                                    color: Theme.tokens.glass
                                    PentadIcon {
                                        anchors.centerIn: parent
                                        source: root.icon(tile.modelData.kind === 'screenshot' ? 'controls/open-in-full' : 'tools/content-cut')
                                        pixelSize: Metrics.panelIcon
                                        color: Theme.tokens.onGlass
                                    }
                                }
                            }
                        }
                        PentadText {
                            id: label
                            anchors.top: picture.bottom
                            anchors.topMargin: Metrics.space2
                            width: parent.width
                            role: 'caption'
                            solid: true
                            color: Theme.tokens.textMuted
                            text: (tile.modelData.game ? tile.modelData.game : root.kindLabel(tile.modelData.kind)) + '  ·  ' + root.timeLabel(tile.modelData.modified)
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                        MouseArea {
                            id: tileArea
                            anchors.fill: picture
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openCapture(tile.modelData)
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: root.kindLabel(tile.modelData.kind) + ' ' + root.timeLabel(tile.modelData.modified)
                    }
                }
            }
        }

        // ---- the editor ----
        Loader {
            width: parent.width
            active: !!root.editingPath
            visible: active
            sourceComponent: Component {
                ClipEditor {
                    services: root.services
                    capture: root.editingCapture
                    focus: true
                    onBackRequested: root.capture.editing = ''
                    onExportStarted: root.closeRequested()
                }
            }
        }
    }
}
