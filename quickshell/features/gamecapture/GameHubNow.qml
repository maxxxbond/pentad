pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import qs.features.system
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/game-library.mjs" as Library

// The game hub's "Now" tab: the game that runs, with a way back to it, beside the replay's saves,
// the sound mix and Steam's downloads. Without a game it offers the last one played.
HubTab {
    id: root
    // The library (logic/game-library.mjs libraryGames) for the game's picture and the last game.
    property var library: []
    property var featured: null
    signal launchRequested(var game)
    signal tabRequested(string tab)
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var gameMode: services.gameMode || null
    readonly property var gameHub: services.gameHub || null
    readonly property var game: gameMode ? gameMode.pickedGame : null
    readonly property var art: game ? library.find(item => Library.normalTitle(item.title) === Library.normalTitle(game.title)) || null : featured
    readonly property var downloads: gameHub ? gameHub.downloadActivity : null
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

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }

    rows: [[primaryButton, libraryButton], [saveButton].concat(quickRow.buttons).concat([recordButton, shotButton, reelButton])]
    focusRow: 0
    onSecondary: if (saveButton.visible && saveButton.enabled)
        root.capture.saveLast(0)

    Timer {
        interval: 1000
        repeat: true
        running: root.presented
        onTriggered: root.now = Date.now()
    }

    // ---- the game ----
    ContinuousSurface {
        rasterScale: root.zoom
        id: stage
        objectName: 'game-hub-now-stage'
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.right: side.left
        anchors.rightMargin: Metrics.space5
        height: Math.min(parent.height, Math.round(width * 9 / 16))
        extent: Metrics.radiusLarge
        fill: Theme.tokens.surfaceRaised
        Image {
            anchors.fill: parent
            source: root.art ? (root.art.hero || root.art.image || root.art.cover) : ''
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Math.ceil(stage.width * root.zoom)
            opacity: status === Image.Ready ? 1 : 0
        }
        // The text reads on any picture: the lower left darkens towards it.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(Theme.tokens.scrim, 0.85) }
                GradientStop { position: 0.65; color: Qt.alpha(Theme.tokens.scrim, 0.15) }
                GradientStop { position: 1; color: 'transparent' }
            }
        }
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Metrics.space6
            spacing: Metrics.space3
            Row {
                spacing: Metrics.space2
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: width / 2
                    color: root.game ? Theme.tokens.success : Theme.tokens.textFaint
                }
                PentadText {
                    role: 'body'
                    solid: true
                    color: Theme.tokens.text
                    text: root.game ? (root.gameMode.playing ? root.t('Playing') : root.t('Waits in the background'))
                        : root.featured ? root.t('Last played') : root.t('No game is open')
                }
            }
            PentadText {
                objectName: 'game-hub-now-title'
                width: parent.width
                role: 'display'
                solid: true
                font.weight: Font.Bold
                color: Theme.tokens.textStrong
                text: root.game ? root.game.title : root.featured ? root.featured.title : root.t('Pick a game')
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadText {
                width: parent.width
                visible: text !== ''
                role: 'section'
                solid: true
                color: Theme.tokens.text
                text: root.game ? root.t('{time} this session', { time: root.duration(root.gameMode.pickedElapsed) })
                    + (root.art && root.art.today > 0 ? '  ·  ' + root.t('{time} today', { time: root.duration(root.art.today) }) : '')
                    : root.featured && root.featured.week > 0 ? root.t('{time} this week', { time: root.duration(root.featured.week) }) : ''
            }
            Item {
                width: 1
                height: Metrics.space2
            }
            Row {
                spacing: Metrics.space3
                PentadButton {
                    iconRasterScale: root.zoom
                    id: primaryButton
                    objectName: 'game-hub-now-primary'
                    visible: !!root.game || !!root.featured
                    variant: 'primary'
                    controlHeight: Metrics.controlLarge
                    leadingIcon: root.icon('media/play-arrow')
                    text: root.game ? root.t('Back to the game') : root.t('Play game')
                    onClicked: {
                        if (root.game) {
                            root.closeRequested();
                            root.gameMode.resume();
                        } else
                            root.launchRequested(root.featured);
                    }
                    HubFocusRing { shown: root.focusedItem === primaryButton }
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    id: libraryButton
                    controlHeight: Metrics.controlLarge
                    text: root.t('All games')
                    onClicked: root.tabRequested('games')
                    HubFocusRing { shown: root.focusedItem === libraryButton }
                }
            }
        }
    }

    // ---- replay, sound, downloads ----
    Column {
        id: side
        anchors.right: parent.right
        anchors.top: parent.top
        width: Math.min(460, Math.round(parent.width * 0.3))
        spacing: Metrics.space4

        HubCard {
            width: parent.width
            title: root.t('Replay')
            Row {
                spacing: Metrics.space2
                width: parent.width
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: width / 2
                    color: root.status.tone === 'recording' || root.status.tone === 'error' ? Theme.tokens.error : root.status.tone === 'active' ? Theme.tokens.success : Theme.tokens.textFaint
                }
                PentadText {
                    width: parent.width - 16
                    role: 'body'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: root.status.detail ? root.status.title + ' · ' + root.status.detail : root.status.title
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
            Flow {
                id: quickRow
                width: parent.width
                spacing: Metrics.space2
                readonly property var buttons: {
                    const list = [];
                    for (let index = 0; index < quickRepeater.count; index++)
                        list.push(quickRepeater.itemAt(index));
                    return list.filter(Boolean);
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    id: saveButton
                    objectName: 'game-hub-save'
                    visible: root.capture.enabled
                    variant: 'primary'
                    leadingIcon: root.icon('screenshot/save')
                    text: root.t('Save last {length}', { length: Rules.formatLength(root.capture.settings.seconds) })
                    enabled: root.capture.active && !root.capture.saving
                    onClicked: root.capture.saveLast(0)
                    HubFocusRing { shown: root.focusedItem === saveButton }
                }
                Repeater {
                    id: quickRepeater
                    model: root.capture.enabled ? root.quickSaves : []
                    delegate: PentadButton {
                        iconRasterScale: root.zoom
                        restFill: Theme.tokens.surfaceOverlay
                        id: quick
                        required property var modelData
                        text: Rules.formatLength(modelData.seconds)
                        accessibleName: root.t('Save last {length}', { length: Rules.formatLength(modelData.seconds) })
                        enabled: root.capture.active && !root.capture.saving
                        onClicked: root.capture.saveLast(modelData.seconds)
                        HubFocusRing { shown: root.focusedItem === quick }
                    }
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    restFill: Theme.tokens.surfaceOverlay
                    id: recordButton
                    leadingIcon: root.icon(root.capture.recording ? 'activity/stop-circle' : 'activity/radio-button-checked')
                    text: root.capture.recording ? root.t('Stop recording') : root.t('Record')
                    onClicked: root.capture.toggleRecording()
                    HubFocusRing { shown: root.focusedItem === recordButton }
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    restFill: Theme.tokens.surfaceOverlay
                    id: shotButton
                    leadingIcon: root.icon('media/photo-camera')
                    text: root.t('Screenshot')
                    // The hub steps aside first, so the picture shows the game alone.
                    onClicked: root.capture.screenshotAfterOverlay()
                    HubFocusRing { shown: root.focusedItem === shotButton }
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    restFill: Theme.tokens.surfaceOverlay
                    id: reelButton
                    visible: !!root.gameHub
                    leadingIcon: root.icon('activity/movie-edit')
                    text: root.gameHub && root.gameHub.reelState === 'working' ? root.t('Making highlights') : root.gameHub && root.gameHub.reelState === 'few' ? root.t('Not enough clips today') : root.t('Highlights of the day')
                    enabled: !!root.gameHub && root.gameHub.reelState !== 'working'
                    onClicked: root.gameHub.makeReel()
                    HubFocusRing { shown: root.focusedItem === reelButton }
                }
            }
        }

        HubCard {
            width: parent.width
            visible: mix.visible
            title: root.t('Sound')
            SoundMix {
                id: mix
                width: parent.width
                services: root.services
                consumerId: 'game-hub-sound-mix'
                presented: root.presented
            }
        }

        HubCard {
            width: parent.width
            visible: !!root.downloads
            title: root.downloads && root.downloads.shaders ? root.t('Steam is processing shaders') : root.t('Steam downloads')
            PentadText {
                width: parent.width
                role: 'body'
                solid: true
                color: Theme.tokens.text
                text: root.downloads ? (root.downloads.count > 1 ? root.t('{title} and {count} more', { title: root.downloads.title, count: root.downloads.count - 1 }) : root.downloads.title) : ''
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            Rectangle {
                width: parent.width
                height: 6
                radius: height / 2
                visible: !!root.downloads && root.downloads.progress !== null
                color: Theme.tokens.layerWell
                Rectangle {
                    width: parent.width * (root.downloads && root.downloads.progress !== null ? root.downloads.progress : 0)
                    height: parent.height
                    radius: height / 2
                    color: Theme.tokens.accent
                }
            }
        }
    }
}
