pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import qs.features.system
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/game-library.mjs" as Library
import "../../logic/timeline.mjs" as Timeline
import "../../logic/game-adapters.mjs" as Adapters

// The game hub's "Now" tab: the game that runs, with a way back to it, beside the replay's saves,
// the numbers the game's adapter keeps, the sound mix and Steam's downloads. Without a game it offers the last one played. Moments still in
// the replay buffer (logic/timeline.mjs: marks, loud moments, highlights) wait under the replay, each
// ready to save with the seconds before it.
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
    // Every number the game's adapter keeps this session (logic/game-adapters.mjs statLines).
    readonly property var stats: game && gameHub && typeof gameHub.statsFor === 'function'
        ? Adapters.statLines(gameHub.statsFor(game), services.i18n ? services.i18n.language : '', true) : []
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
        storage: capture.bufferStorage,
        skipped: capture.gameSkipped
    }, t)
    readonly property var quickSaves: Rules.quickSaves(capture.settings.seconds)
    readonly property var moments: capture && capture.active ? Timeline.bufferMoments(capture.bufferMarks, now, capture.settings.seconds, capture.startedAt) : []
    onPresentedChanged: if (presented && capture && capture.active)
        capture.refreshMoments()
    function ago(seconds) {
        return seconds < 60 ? t('{count} s ago', { count: Math.max(1, Math.round(seconds)) }) : t('{count} min ago', { count: Math.round(seconds / 60) });
    }

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }

    readonly property var momentButtons: {
        const list = [];
        for (let index = 0; index < momentRepeater.count; index++) {
            const row = momentRepeater.itemAt(index);
            if (row)
                list.push(row.button);
        }
        return list;
    }
    // The killcam while the last death is still in the buffer (Timeline.killcam()).
    readonly property var killcam: capture && capture.active && gameHub && gameHub.lastDeath ? Timeline.killcam(gameHub.lastDeath, now, capture.settings.seconds, capture.startedAt) : null
    rows: (killcam ? [[killcamButton]] : []).concat([[primaryButton, libraryButton], [saveButton].concat(quickRow.buttons).concat([recordButton, shotButton, reelButton])].concat(momentButtons.map(button => [button])))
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

        // Right after a death a game adapter reported: watch the moments before it.
        HubCard {
            width: parent.width
            visible: !!root.killcam
            title: root.t('Killcam')
            PentadText {
                width: parent.width
                role: 'body'
                solid: true
                color: Theme.tokens.text
                text: root.killcam ? (root.killcam.label ? root.killcam.label + '  ·  ' : '') + root.ago(root.killcam.ago) : ''
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: killcamButton
                variant: 'primary'
                leadingIcon: root.icon('activity/replay')
                text: root.t('Watch it')
                accessibleName: root.t('Save the moments before your death and play them')
                enabled: !!root.killcam && root.capture.active && !root.capture.saving
                onClicked: root.gameHub.watchDeath()
                HubFocusRing { shown: root.focusedItem === killcamButton }
            }
        }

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
            visible: root.capture.active
            title: root.t('Moments')
            PentadText {
                width: parent.width
                visible: root.moments.length === 0
                role: 'body'
                solid: true
                color: Theme.tokens.textMuted
                text: root.t('Mark a moment while you play, and it waits here to be saved. Highlights and loud moments come here too.')
                wrapMode: Text.WordWrap
            }
            Repeater {
                id: momentRepeater
                model: root.moments
                delegate: Item {
                    id: momentRow
                    required property var modelData
                    readonly property alias button: momentSave
                    readonly property string tone: Timeline.markTone(modelData)
                    width: parent ? parent.width : 0
                    height: Metrics.controlMedium
                    // The moment's kind as a small toned disc with its glyph (Timeline.markIcon).
                    Rectangle {
                        id: momentDot
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: Metrics.panelIcon + Metrics.space2
                        height: width
                        radius: width / 2
                        color: momentRow.tone === 'accent' ? Theme.tokens.accent : momentRow.tone === 'strong' ? Theme.tokens.textStrong : momentRow.tone === 'warning' ? Theme.tokens.warning : momentRow.tone === 'error' ? Theme.tokens.error : Theme.tokens.textMuted
                        PentadIcon {
                            anchors.centerIn: parent
                            source: root.icon(Timeline.markIcon(momentRow.modelData))
                            pixelSize: Metrics.panelIcon
                            rasterScale: root.zoom
                            color: Theme.tokens.surface
                        }
                    }
                    PentadText {
                        anchors.left: momentDot.right
                        anchors.leftMargin: Metrics.space3
                        anchors.right: momentSave.left
                        anchors.rightMargin: Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter
                        // Not solid: centred like the button's label beside it.
                        role: 'body'
                        color: Theme.tokens.text
                        text: Timeline.markText(momentRow.modelData, root.t) + '  ·  ' + root.ago(momentRow.modelData.ago)
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadButton {
                        iconRasterScale: root.zoom
                        id: momentSave
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        restFill: Theme.tokens.surfaceOverlay
                        leadingIcon: root.icon('screenshot/save')
                        text: root.t('Save {length}', { length: Rules.formatLength(momentRow.modelData.save > 0 ? momentRow.modelData.save : root.capture.settings.seconds) })
                        accessibleName: root.t('Save a clip with this moment')
                        enabled: root.capture.active && !root.capture.saving
                        onClicked: root.capture.saveLast(momentRow.modelData.save)
                        HubFocusRing { shown: root.focusedItem === momentSave }
                    }
                }
            }
        }

        HubCard {
            objectName: 'game-hub-stats'
            width: parent.width
            visible: root.stats.length > 0
            title: root.t('This session')
            Grid {
                width: parent.width
                columns: 3
                rowSpacing: Metrics.space3
                columnSpacing: Metrics.space3
                Repeater {
                    model: root.stats
                    delegate: Column {
                        required property var modelData
                        width: (parent.width - 2 * Metrics.space3) / 3
                        PentadText {
                            width: parent.width
                            text: parent.modelData.value
                            textFormat: Text.PlainText
                            role: 'title'
                            solid: true
                            color: Theme.tokens.text
                            font.features: { 'tnum': 1 }
                            elide: Text.ElideRight
                        }
                        PentadText {
                            width: parent.width
                            text: parent.modelData.label
                            textFormat: Text.PlainText
                            role: 'caption'
                            solid: true
                            color: Theme.tokens.textMuted
                            elide: Text.ElideRight
                        }
                    }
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
