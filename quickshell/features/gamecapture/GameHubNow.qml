pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/game-library.mjs" as Library
import "../../logic/timeline.mjs" as Timeline
import "../../logic/game-adapters.mjs" as Adapters

// The game hub's "Now" tab: a deck at the bottom of the screen, over the game that runs (GameHubView.qml
// draws the shade under it). From the top: the game and its numbers, the replay buffer as a strip with its
// moments (GameHubStrip.qml), and one row of actions with the sound levels at its end. Save keeps the
// stretch chosen on the strip. Without a game on the screen the deck stands over the art of the last one,
// ready to play.
HubTab {
    id: root
    // The library (logic/game-library.mjs libraryGames) for the game's picture and the last game.
    property var library: []
    property var featured: null
    property bool compact: false
    property bool padConnected: false
    property string padFamily: 'xbox'
    signal launchRequested(var game)
    signal tabRequested(string tab)
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var gameMode: services.gameMode || null
    readonly property var gameHub: services.gameHub || null
    readonly property var game: gameMode ? gameMode.pickedGame : null
    // The game is what the screen shows under the hub.
    readonly property bool onScreen: !!game && (gameMode.playing === true || gameMode.pickedOnScreen === true)
    readonly property var art: game ? library.find(item => Library.normalTitle(item.title) === Library.normalTitle(game.title)) || null : featured
    // The deck's top edge in this tab, for the shade under it.
    readonly property real deckTop: deck.y + (clearTitle ? strip.y : heading.y)
    readonly property var downloads: gameHub ? gameHub.downloadActivity : null
    // The numbers the game's adapter keeps this session (logic/game-adapters.mjs statLines).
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

    // ---- the strip ----
    readonly property var line: capture.active ? Timeline.stripWindow({ opened: capture.overlayOpenedAt, now: now, buffer: capture.settings.seconds, filledSince: capture.startedAt }) : null
    readonly property var moments: Timeline.stripMoments(capture.bufferMarks, line)
    // The stretch the person chose ({ start, end, t }); null while the strip chooses it itself.
    property var chosen: null
    readonly property var range: !line ? null : chosen ? Object.assign(Timeline.stripClamp(chosen, line), { t: chosen.t }) : Timeline.stripChoice(moments, line)
    readonly property int rangeSeconds: range ? Math.round((range.end - range.start) / 1000) : 0
    readonly property bool wholeRange: !!range && range.end >= line.end && range.start <= line.kept + 500
    function save() {
        if (range && !capture.saving) capture.saveRange(range.start, range.end);
    }
    // The frame the focus is on is the chosen one, so what Enter saves is what is marked. After the event:
    // the choice moves the frames, and they are what the focus moves through.
    onFocusedItemChanged: Qt.callLater(chooseFocused)
    function chooseFocused() {
        const item = focusedItem;
        const mark = strip.frameItems.indexOf(item) >= 0 ? item.mark : null;
        if (!mark || !line || (range && range.t === mark.t)) return;
        chosen = Timeline.stripAround(mark, line);
        // An older frame may have come or gone at the start of the row.
        focusOn(item);
    }
    onPresentedChanged: if (presented) {
        now = Date.now();
        chosen = null;
        saved = false;
        focusRow = 0;
        focusCol = 0;
        if (capture.active) capture.refreshMoments();
    }
    property bool saved: false
    Connections {
        target: root.services.desktop || null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            if (kind !== 'replay' || !root.presented || !result || !result.ok) return;
            root.saved = true;
            savedTimer.restart();
        }
    }
    Timer { id: savedTimer; interval: 2500; onTriggered: root.saved = false }

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function key(action) {
        return services.hotkeys && typeof services.hotkeys.keyFor === 'function' ? services.hotkeys.keyFor(action) : '';
    }
    // The killcam while the last death is still in the buffer (Timeline.killcam()).
    readonly property var killcam: capture.active && gameHub && gameHub.lastDeath ? Timeline.killcam(gameHub.lastDeath, now, capture.settings.seconds, capture.startedAt) : null

    rows: [[saveButton, playButton, turnOnButton, killcamButton, recordButton, shotButton, reelButton].filter(item => item.visible)]
        .concat(strip.visible ? [strip.frameItems, strip.handleItems] : []).concat(levels.visible ? [levels.items] : [])
    onSecondary: save()
    secondaryHint: capture.active ? 'save' : ''

    Timer {
        interval: 1000
        repeat: true
        running: root.presented
        onTriggered: root.now = Date.now()
    }

    // The title stands beside the frames while they leave it room, else over them.
    readonly property bool clearTitle: strip.visible && strip.framesHeight >= heading.height + Metrics.space4
        && strip.clearLeft >= Math.min(heading.wanted, width * 0.6) + Metrics.space6
    readonly property int gap: compact ? Metrics.space3 : Metrics.space6 + Metrics.space1

    Item {
        id: deck
        width: parent.width
        height: actions.y + actions.height
        // Without the pad's hints under it the deck takes some of their room.
        y: parent.height - height + (root.padConnected || root.compact ? 0 : Metrics.space6)

        // ---- the game ----
        Column {
            id: heading
            // As wide as its longer line, whatever width it has now.
            readonly property real wanted: {
                let sum = -facts.spacing;
                for (const fact of facts.children)
                    if (fact.visible && fact.width > 0) sum += fact.width + facts.spacing;
                return Math.max(title.implicitWidth, sum);
            }
            y: root.clearTitle ? strip.y : 0
            width: root.clearTitle ? strip.clearLeft - Metrics.space6 : parent.width
            spacing: Metrics.space3
            PentadText {
                id: title
                objectName: 'game-hub-now-title'
                width: Math.min(implicitWidth, heading.width)
                font.pixelSize: root.compact ? Metrics.textDisplay - Metrics.space2 : Metrics.textHero - 2
                font.weight: Font.DemiBold
                font.letterSpacing: root.compact ? -0.5 : -0.9
                color: root.tokens.text
                text: root.game ? root.game.title : root.featured ? root.featured.title : root.t('No game is open')
                textFormat: Text.PlainText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            Flow {
                id: facts
                width: heading.width
                spacing: root.compact ? Metrics.space4 : Metrics.space5 + Metrics.space1
                component Fact: Row {
                    id: fact
                    property string label: ''
                    property string value: ''
                    property color dot: 'transparent'
                    readonly property int size: root.compact ? Metrics.textBody : Metrics.textTitle
                    spacing: Metrics.space2
                    visible: label !== '' || value !== ''
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: fact.dot.a > 0
                        width: Metrics.space2
                        height: width
                        radius: width / 2
                        color: fact.dot
                    }
                    PentadText {
                        visible: text !== ''
                        font.pixelSize: fact.size
                        color: root.tokens.textMuted
                        text: fact.label
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        visible: text !== ''
                        font.pixelSize: fact.size
                        font.weight: Font.DemiBold
                        font.features: { 'tnum': 1 }
                        color: root.tokens.text
                        text: fact.value
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                    }
                }
                Fact {
                    visible: root.capture.recording
                    dot: root.tokens.error
                    label: root.t('Recording')
                    value: Rules.formatClock(root.capture.recordingSince > 0 ? (root.now - root.capture.recordingSince) / 1000 : 0)
                }
                Fact {
                    label: root.game ? root.t('In the game') : root.featured ? root.t('Last played') : ''
                    value: root.game ? root.duration(root.gameMode.pickedElapsed)
                        : root.featured && root.featured.week > 0 ? root.t('{time} this week', { time: root.duration(root.featured.week) }) : ''
                }
                Repeater {
                    model: root.stats
                    delegate: Fact {
                        required property var modelData
                        label: modelData.label
                        value: String(modelData.value)
                    }
                }
                // Why there is no strip, in the replay's own words.
                Fact {
                    visible: !root.capture.active && !root.capture.recording
                    dot: root.status.tone === 'error' ? root.tokens.error : root.tokens.textFaint
                    label: root.status.title + (root.status.tone === 'error' && root.status.detail ? '. ' + root.status.detail : '')
                }
                Fact {
                    visible: !!root.downloads
                    label: !root.downloads ? '' : root.downloads.shaders ? root.t('Steam is processing shaders') : root.t('Steam downloads')
                    value: !root.downloads ? '' : (root.downloads.count > 1 ? root.t('{title} and {count} more', { title: root.downloads.title, count: root.downloads.count - 1 }) : root.downloads.title)
                        + (root.downloads.progress !== null ? '  ' + Math.round(root.downloads.progress * 100) + '%' : '')
                }
                Fact {
                    visible: strip.visible && root.moments.length === 0 && root.key('capture-game-mark') !== ''
                    label: root.t('Press {key} while you play to mark a moment', { key: root.key('capture-game-mark').split('+').join(' ') })
                }
            }
        }

        // ---- the replay buffer ----
        GameHubStrip {
            id: strip
            objectName: 'game-hub-strip'
            readonly property real room: root.height - (root.compact ? 0 : Metrics.space6) - heading.height - actions.height - 3 * root.gap - 80
            visible: !!root.line
            y: root.clearTitle ? 0 : heading.height + (root.moments.length ? Metrics.space5 : root.gap)
            width: parent.width
            height: visible ? implicitHeight : 0
            services: root.services
            tokens: root.tokens
            zoom: root.zoom
            line: root.line
            total: root.capture.settings.seconds
            moments: root.moments
            range: root.range
            frameFolder: root.capture.frameDirectory || ''
            focusedItem: root.focusedItem
            // Smaller frames where there is little height, none where there is none.
            chosenWidth: Math.round(Math.min(340, width * 0.45, room * 16 / 9))
            frameWidth: chosenWidth < 160 ? 0 : Math.round(chosenWidth * 0.7)
            onRangeMoved: (start, end) => root.chosen = { start: start, end: end, t: 0 }
            onMomentPicked: moment => root.chosen = Timeline.stripAround(moment, root.line)
            onPlacePicked: time => root.chosen = Object.assign(Timeline.stripAround({ t: time }, root.line), { t: 0 })
            onAccepted: root.save()
        }
        // The whole buffer in one press, on the line of the times.
        PentadButton {
            objectName: 'game-hub-select-all'
            anchors.bottom: strip.bottom
            anchors.bottomMargin: Math.round((Metrics.space5 - height) / 2)
            x: 80
            visible: strip.visible && !root.wholeRange && root.width > 1000
            variant: 'quiet'
            ink: root.tokens.accent
            text: root.t('Select all')
            onClicked: root.chosen = { start: root.line.kept, end: root.line.end, t: 0 }
        }

        // ---- what to do ----
        Item {
            id: actions
            // The levels stand at the row's end, or under it where there is no room.
            readonly property bool beside: buttons.wanted + Metrics.space6 + levels.width <= width || !levels.visible
            readonly property bool under: !beside && root.height >= 560
            y: strip.visible ? strip.y + strip.height + root.gap - Metrics.space1 : heading.height + root.gap
            width: parent.width
            height: buttons.height + (under ? levels.height + Metrics.space4 : 0)
            Flow {
                id: buttons
                readonly property real wanted: {
                    let sum = -spacing;
                    for (const item of [saveButton, playButton, turnOnButton, killcamButton, recordButton, shotButton, reelButton])
                        if (item.visible) sum += item.implicitWidth + spacing;
                    return sum;
                }
                width: actions.beside && levels.visible ? parent.width - levels.width - Metrics.space6 : parent.width
                spacing: root.compact ? Metrics.space2 : Metrics.space3
                component Action: HubKeyButton {
                    compact: root.compact
                    zoom: root.zoom
                    tokens: root.tokens
                    padFamily: root.padFamily
                    focused: root.focusedItem === this
                }
                Action {
                    id: saveButton
                    hint: 'save'
                    objectName: 'game-hub-save'
                    visible: root.capture.active
                    primary: true
                    icon: root.icon(root.saved ? 'controls/check' : 'tools/content-cut')
                    text: root.saved ? root.t('Saved') : root.capture.saving ? root.t('Saving')
                        : root.range && root.range.t > 0 ? root.t('Save moment, {length}', { length: Rules.formatLength(root.rangeSeconds, root.t) })
                        : root.t('Save {length}', { length: Rules.formatLength(root.rangeSeconds, root.t) })
                    keys: root.padConnected ? '' : root.t('Enter')
                    keysLive: !root.focusedItem || root.focusedItem.hint === 'save'
                    padButton: root.padConnected ? 'x' : ''
                    enabled: !!root.range && !root.capture.saving
                    onClicked: root.save()
                }
                Action {
                    id: playButton
                    objectName: 'game-hub-now-primary'
                    visible: root.game ? !root.onScreen : !!root.featured
                    primary: !root.capture.active
                    icon: root.icon('media/play-arrow')
                    text: root.game ? root.t('Back to the game') : root.t('Play game')
                    onClicked: {
                        if (root.game) {
                            root.closeRequested();
                            root.gameMode.resume();
                        } else
                            root.launchRequested(root.featured);
                    }
                }
                Action {
                    id: turnOnButton
                    objectName: 'game-hub-replay-on'
                    visible: !root.capture.enabled && root.capture.live === true
                    primary: !playButton.visible
                    icon: root.icon('activity/replay')
                    text: root.t('Turn on instant replay')
                    onClicked: root.capture.turnOn()
                }
                Action {
                    id: killcamButton
                    objectName: 'game-hub-killcam'
                    visible: !!root.killcam
                    enabled: !root.capture.saving
                    icon: root.icon('activity/skull')
                    text: root.t('Watch your death')
                    accessibleName: root.t('Save the moments before your death and play them')
                    onClicked: root.gameHub.watchDeath()
                }
                Action {
                    id: recordButton
                    objectName: 'game-hub-record'
                    live: root.capture.recording
                    icon: root.icon(root.capture.recording ? 'activity/stop-circle' : 'activity/radio-button-checked')
                    text: root.capture.recording ? root.t('Stop recording') : root.t('Record')
                    keys: root.padConnected ? '' : root.key('capture-game-record')
                    onClicked: root.capture.toggleRecording()
                }
                Action {
                    id: shotButton
                    objectName: 'game-hub-screenshot'
                    icon: root.icon('media/photo-camera')
                    text: root.t('Screenshot')
                    keys: root.padConnected ? '' : root.key('capture-game-screenshot')
                    // The hub steps aside first, so the picture shows the game alone.
                    onClicked: root.capture.screenshotAfterOverlay()
                }
                Action {
                    id: reelButton
                    objectName: 'game-hub-reel'
                    // It is on Replays too, so it gives way to what the moment asks for.
                    visible: !!root.gameHub && !killcamButton.visible && !playButton.visible && !turnOnButton.visible
                    icon: root.icon('activity/movie-edit')
                    text: root.gameHub && root.gameHub.reelState === 'working' ? root.t('Making highlights') : root.gameHub && root.gameHub.reelState === 'few' ? root.t('Not enough clips today') : root.t('Highlights of the day')
                    enabled: !!root.gameHub && root.gameHub.reelState !== 'working'
                    onClicked: root.gameHub.makeReel()
                }
            }
            GameHubLevels {
                id: levels
                objectName: 'game-hub-levels'
                anchors.right: actions.beside ? parent.right : undefined
                y: actions.beside ? Math.round((saveButton.implicitHeight - height) / 2) : buttons.height + Metrics.space4
                opacity: actions.beside || actions.under ? 1 : 0
                enabled: opacity > 0
                services: root.services
                presented: root.presented
                zoom: root.zoom
                tokens: root.tokens
                focusedItem: root.focusedItem
                levelWidth: root.compact ? 120 : 150
            }
        }
    }
}
