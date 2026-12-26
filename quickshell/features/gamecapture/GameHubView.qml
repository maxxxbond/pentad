pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library
import "../../logic/spotlight-sources.mjs" as Sources
import "../../logic/gamepad.mjs" as Pad
import "../../logic/game-hub.mjs" as Hub
import "../../logic/theme.mjs" as ThemeLogic
import "../../logic/wallpaper-palette.mjs" as Palette

// The game hub over the whole screen (shell/GameOverlayHost.qml): Now, Games, Replays and Stats
// (logic/game-library.mjs). Alt+Z opens it on Now, the gamepad's guide button on Now during a game
// and on Games otherwise. A gamepad (services/Gamepad.qml hubCommand), the keyboard and the mouse
// all work: the bumpers or Tab change the tab, the d-pad or the arrow keys move the focus, A or
// Enter presses, B or Esc goes back and then closes.
Item {
    id: root
    required property var services
    property bool presented: true
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property string tab: Library.hubTab(capture.hubTab) || 'now'
    readonly property bool padConnected: !!services.gamepad && services.gamepad.connected.length > 0
    readonly property string padFamily: services.gamepad ? services.gamepad.family || 'xbox' : 'xbox'
    property double now: Date.now()
    readonly property string today: Library.dayOf(new Date(now))
    readonly property var playTime: services.gameHub ? services.gameHub.playTime : ({ games: {} })
    readonly property var library: Library.libraryGames(services.gameLaunch ? services.gameLaunch.games : [],
        services.spotlight ? Sources.gameApps(services.spotlight.catalog || [], services.gameLaunch ? services.gameLaunch.games : []) : [],
        playTime, capture.captures, today)
    readonly property var featured: Library.featuredGame(library, playTime)
    readonly property var hubSettings: Hub.hubSettings(services.config && services.config.documents ? services.config.documents.interface : null)

    // ---- the colour of the hub ----
    // On Now and Games the page takes the main colour of the shown game's art (Settings → Games → Colour of a
    // game's page): the shell's palette grown from that colour, as the wallpaper's colours grow it, so
    // every contrast rule still holds. A grey picture, or "From the shell", keeps the shell's colours.
    readonly property var shownGame: tab === 'games' ? gamesTab.shown : null
    readonly property var colourGame: tab === 'now' ? nowTab.art : shownGame
    readonly property string colourSource: colourGame ? (colourGame.hero || colourGame.cover || colourGame.image || '') : ''
    property var colours: ({})
    readonly property string gameColour: hubSettings.colour === 'game' && colourSource !== '' ? (colours[colourSource] || '') : ''
    readonly property var tokens: {
        if (gameColour === '') return ThemeLogic.farTokens(Theme.tokens);
        try {
            return ThemeLogic.farTokens(ThemeLogic.resolveTheme(Object.assign({}, Theme.config, { accent: gameColour, palette: 'wallpaper' })));
        } catch (error) {
            return Theme.tokens;
        }
    }
    // A small copy of the art is read pixel by pixel once per picture.
    Canvas {
        id: sampler
        objectName: 'game-hub-colour-sampler'
        width: 48
        height: 27
        opacity: 0
        enabled: false
        property string asked: ''
        readonly property string wanted: root.presented && root.hubSettings.colour === 'game' && root.colourSource !== '' && root.colours[root.colourSource] === undefined ? 'file://' + root.colourSource : ''
        onWantedChanged: if (wanted !== '') { asked = wanted; loadImage(wanted); if (isImageLoaded(wanted)) requestPaint(); }
        onImageLoaded: requestPaint()
        onPaint: {
            if (asked === '' || !isImageLoaded(asked)) return;
            const context = getContext('2d');
            context.clearRect(0, 0, width, height);
            context.drawImage(asked, 0, 0, width, height);
            const pixels = context.getImageData(0, 0, width, height).data;
            const found = Palette.accentCandidates(pixels, { appearance: Theme.config.appearance, count: 1 });
            const path = asked.replace(/^file:\/\//, '');
            root.colours = Object.assign({}, root.colours, { [path]: found.length ? found[0].hex : '' });
            unloadImage(asked);
            asked = '';
        }
    }
    // On Now the running game stays in view: the hub is only a deck over its lower part, and
    // shell/GameOverlayHost.qml leaves its sheet out. The settings and the other tabs stand on the sheet.
    readonly property bool overGame: tab === 'now' && nowTab.onScreen && !settingsOpen
    // The settings sheet of the tab in view (GameHubSettingsSheet.qml); Menu or ≡ opens it.
    property bool settingsOpen: false
    // The row the sheet opens at (GameHubSettingsSheet.qml startRow), for this opening only.
    property string settingsRow: ''
    onTabChanged: settingsOpen = false
    onPresentedChanged: {
        if (!presented) settingsOpen = false;
        else takeSettingsRequest();
    }
    // A Settings search hit asks for the sheet; it opens once the hub is on screen.
    function takeSettingsRequest() {
        if (!presented || !capture.hubSettingsRequested) return;
        capture.hubSettingsRequested = false;
        Qt.callLater(function() { root.settingsOpen = true; });
    }
    Connections {
        target: root.capture
        ignoreUnknownSignals: true
        function onHubSettingsRequestedChanged() { root.takeSettingsRequest(); }
    }
    // An install or the anti-cheat setup asks for the password in a terminal: the hub makes way for it.
    Connections {
        target: root.services.gameLaunch || null
        ignoreUnknownSignals: true
        function onInstallingStoreChanged() { if (root.presented && root.services.gameLaunch.installingStore !== '') root.closeRequested(); }
        function onAnticheatStepChanged() { if (root.presented && root.services.gameLaunch.anticheatStep === 'setup') root.closeRequested(); }
    }
    readonly property var tabLabels: ({ now: t('Now'), games: t('Games'), replays: t('Replays'), stats: t('Stats') })
    readonly property var current: tab === 'now' ? nowTab : tab === 'games' ? gamesTab : tab === 'replays' ? replaysTab : statsTab

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    // What A does on the focused item when it says so itself (a clip to play, a trim handle to
    // pick up), for the button hints; '' when it has nothing to say, 'none' when A does nothing.
    readonly property string focusHint: current.focusedItem && typeof current.focusedItem.hint === 'string' ? current.focusedItem.hint : ''
    function hintText(hint) {
        return hint === 'play' ? t('Play the clip') : hint === 'pause' ? t('Pause the clip') : hint === 'move' ? t('Pick up') : hint === 'done' ? t('Put down') : hint === 'save' ? t('Save clip') : hint === 'adjust' ? t('Adjust') : hint === 'copy' ? t('Copy') : '';
    }
    function showTab(name) {
        capture.hubTab = Library.hubTab(name) || 'now';
    }
    // One command from the gamepad or the keyboard.
    function command(name) {
        if (settingsOpen) {
            if (name === 'tab-previous' || name === 'tab-next') {
                settingsOpen = false;
            } else {
                sheet.command(name);
                return;
            }
        }
        if (name === 'settings') {
            if (!capture.editing)
                settingsOpen = true;
            return;
        }
        if (name === 'tab-previous' || name === 'tab-next') {
            if (!capture.editing)
                showTab(Library.stepTab(tab, name === 'tab-previous' ? -1 : 1));
            return;
        }
        if (current.command(name))
            return;
        if (name === 'back')
            closeRequested();
    }
    function launch(game) {
        const argv = Library.launchCommand(game);
        if (!argv.length || services.preview || services.safeMode)
            return;
        closeRequested();
        if (services.gameLaunch)
            services.gameLaunch.warnAnticheat(Library.anticheatProblem(services.i18n, game, services.gameLaunch.anticheat));
        capture.launchGame(argv);
    }
    function openGuide() {
        const guide = services.gameLaunch && services.gameLaunch.anticheat ? services.gameLaunch.anticheat.guide : '';
        if (typeof guide === 'string' && guide.startsWith('https://') && !services.preview) {
            closeRequested();
            Qt.openUrlExternally(guide);
        }
    }

    focus: true
    onSettingsOpenChanged: if (!settingsOpen) {
        settingsRow = '';
        root.forceActiveFocus();
    }
    Keys.onPressed: event => {
        // The sheet's controls take the keys themselves; Esc closes it.
        if (root.settingsOpen) {
            if (event.key === Qt.Key_Escape) {
                root.settingsOpen = false;
                event.accepted = true;
            }
            return;
        }
        if (typeof root.current.keyHandler === 'function' && root.current.keyHandler(event) === true) {
            event.accepted = true;
            return;
        }
        const keys = {
            [Qt.Key_Left]: 'left',
            [Qt.Key_Right]: 'right',
            [Qt.Key_Up]: 'up',
            [Qt.Key_Down]: 'down',
            [Qt.Key_Return]: 'accept',
            [Qt.Key_Enter]: 'accept',
            [Qt.Key_Escape]: 'back',
            [Qt.Key_Tab]: 'tab-next',
            [Qt.Key_Backtab]: 'tab-previous'
        };
        const name = keys[event.key];
        if (!name)
            return;
        event.accepted = true;
        root.command(event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier) ? 'tab-previous' : name);
    }
    Component.onCompleted: {
        if (services.gameLaunch && typeof services.gameLaunch.loadGames === 'function')
            services.gameLaunch.loadGames();
    }

    Connections {
        target: root.services.gamepad || null
        ignoreUnknownSignals: true
        function onHubCommand(command) {
            root.command(command);
        }
    }
    // A clip made from the hub (ClipExports.qml) shows up on Replays as soon as it is ready.
    Connections {
        target: root.services.jobs || null
        ignoreUnknownSignals: true
        function onJobFinished(jobId) {
            const job = root.services.jobs.find(jobId);
            if (root.presented && job && job.source === 'clip' && job.state === 'done')
                root.capture.refreshCaptures();
        }
    }
    Timer {
        interval: 15000
        repeat: true
        running: root.presented
        onTriggered: root.now = Date.now()
    }

    // ---- on Games, the page in the game's colours: its art, blurred, glowing through the surface ----
    Rectangle {
        anchors.fill: parent
        color: root.tokens.surface
        visible: root.tab === 'games'
    }
    Item {
        id: backdrop
        objectName: 'game-hub-backdrop'
        anchors.fill: parent
        readonly property var game: root.shownGame
        readonly property string art: game ? (game.hero || game.image || game.cover || '') : ''
        opacity: art !== '' && picture.status === Image.Ready ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
        // Small on purpose: it is blurred anyway, and a small source blurs cheaply.
        Image {
            id: picture
            anchors.fill: parent
            source: backdrop.art
            fillMode: Image.PreserveAspectCrop
            horizontalAlignment: Image.AlignRight
            asynchronous: true
            sourceSize.width: 24
            smooth: true
            visible: false
        }
        MultiEffect {
            anchors.fill: picture
            source: picture
            blurEnabled: true
            blurMax: 64
            blur: 1
            saturation: 0.2
            opacity: root.gameColour !== '' ? 0.2 : 0.1
        }
        // Darker towards the bottom, where the quests and the clips sit.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: 'transparent' }
                GradientStop { position: 0.55; color: 'transparent' }
                GradientStop { position: 1; color: Qt.alpha(root.tokens.surface, 0.7) }
            }
        }
    }

    // ---- on Now, the shade under the header and the deck ----
    // Over the game itself, or over the art of the game last played when no game has the screen.
    Item {
        id: shade
        objectName: 'game-hub-shade'
        anchors.fill: parent
        visible: root.tab === 'now'
        readonly property color ground: Qt.alpha(root.tokens.surface, 1)
        readonly property var game: root.overGame ? null : nowTab.art
        readonly property string art: game ? (game.hero || game.image || '') : ''
        // Where the deck starts, on this screen.
        readonly property real deck: (page.y + nowTab.deckTop) * stage.zoom
        Rectangle {
            anchors.fill: parent
            visible: !root.overGame
            color: shade.ground
        }
        Image {
            id: cover
            anchors.fill: parent
            source: shade.art
            visible: cover.status === Image.Ready && !root.overGame
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Math.ceil(width)
        }
        Rectangle {
            width: parent.width
            height: (stage.compact ? 120 : 250) * stage.zoom
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(shade.ground, 0.93) }
                GradientStop { position: 0.36; color: Qt.alpha(shade.ground, 0.84) }
                GradientStop { position: 1; color: Qt.alpha(shade.ground, 0) }
            }
        }
        Rectangle {
            id: fade
            readonly property real reach: 190 * stage.zoom
            width: parent.width
            y: Math.max(0, shade.deck - reach)
            height: parent.height - y
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(shade.ground, 0) }
                GradientStop { position: Math.min(0.5, 0.92 * fade.reach / Math.max(1, fade.height)); color: Qt.alpha(shade.ground, 0.74) }
                GradientStop { position: Math.min(0.75, 1.7 * fade.reach / Math.max(1, fade.height)); color: Qt.alpha(shade.ground, 0.95) }
                GradientStop { position: 1; color: Qt.alpha(shade.ground, 0.985) }
            }
        }
    }

    // The hub is laid out for a 1920×1080 screen and scaled up as one picture on a larger one, so a
    // 1440p or 4K screen sees the same proportions instead of small type in empty space.
    Item {
        id: stage
        readonly property real zoom: Math.max(1, Math.min(root.width / 1920, root.height / 1080))
        width: root.width / zoom
        height: root.height / zoom
        scale: zoom
        transformOrigin: Item.TopLeft

        readonly property bool compact: width < 1160 || height < 600
        readonly property int sideInset: compact ? (width < 480 ? Metrics.space3 : Metrics.space5) : 2 * Metrics.space6

        // Two rails only on the narrowest outputs. No tab, bumper or settings control can be
        // pushed outside the screen by the controller status or the fixed couch-scale strip.
        Item {
            id: header
            objectName: 'game-hub-header'
            readonly property bool stacked: stage.compact && width < 520
            readonly property int rowHeight: stage.compact ? Metrics.controlMedium : Metrics.controlLarge + Metrics.space2
            readonly property real utilitiesY: stacked ? rowHeight + Metrics.space1 : 0
            readonly property bool bumperHints: root.padConnected && (!stage.compact || width >= 380)
            readonly property int couchTabWidth: 520
            readonly property real couchTabScale: 1.2
            x: stage.sideInset
            y: stage.compact ? Metrics.space3 : Metrics.space6
            width: Math.max(0, parent.width - 2 * stage.sideInset)
            height: utilitiesY + rowHeight

            Row {
                id: nav
                y: (header.rowHeight - height) / 2
                spacing: Metrics.space2
                HubButtonHint {
                    id: previousTab
                    objectName: 'game-hub-tab-previous'
                    family: root.padFamily
                    anchors.verticalCenter: parent.verticalCenter
                    visible: header.bumperHints
                    disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                    button: 'lb'
                    zoom: stage.zoom
                    onClicked: root.command('tab-previous')
                }
                Item {
                    id: tabsSlot
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property real bumperWidth: header.bumperHints ? previousTab.width + nextTab.width + 2 * nav.spacing : 0
                    readonly property real utilitiesWidth: header.stacked ? 0 : header.width - status.x + nav.spacing
                    width: stage.compact ? Math.max(0, header.width - bumperWidth - utilitiesWidth) : header.couchTabWidth * header.couchTabScale
                    height: tabs.height * tabs.scale
                    PentadSmoothTabs {
                        id: tabs
                        objectName: 'game-hub-tabs'
                        segmentObjectName: 'game-hub-tab-'
                        width: stage.compact ? tabsSlot.width : header.couchTabWidth
                        scale: stage.compact ? 1 : header.couchTabScale
                        rasterScale: stage.zoom * scale
                        transformOrigin: Item.TopLeft
                        // Quiet, so the accent on each tab is left to its own main action.
                        fill: 'transparent'
                        pillFill: Qt.alpha(root.tokens.text, 0.14)
                        selectedInk: root.tokens.text
                        focusColor: root.tokens.accent
                        panelHeight: 0
                        activateOnPress: true
                        accessibleName: root.t('Game hub')
                        options: [
                            { value: 'now', label: root.t('Now') },
                            { value: 'games', label: root.t('Games') },
                            { value: 'replays', label: root.t('Replays') },
                            { value: 'stats', label: root.t('Stats') }
                        ]
                        currentIndex: Library.HUB_TABS.indexOf(root.tab)
                        onActivated: index => root.showTab(Library.HUB_TABS[index])
                    }
                }
                HubButtonHint {
                    id: nextTab
                    objectName: 'game-hub-tab-next'
                    family: root.padFamily
                    anchors.verticalCenter: parent.verticalCenter
                    visible: header.bumperHints
                    disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                    button: 'rb'
                    zoom: stage.zoom
                    onClicked: root.command('tab-next')
                }
            }

            // At couch size settings stays beside the tabs; in the compact header it shares the
            // status lane without taking any space from the nav rail on the narrowest screen.
            PentadButton {
                id: settingsButton
                objectName: 'game-hub-settings'
                x: stage.compact ? header.width - width : nav.width + Metrics.space2
                y: header.utilitiesY + (header.rowHeight - height) / 2
                controlHeight: stage.compact ? Metrics.controlMedium : Metrics.controlLarge
                width: controlHeight
                iconSource: Qt.resolvedUrl('../../assets/icons/material/controls/settings-symbolic.svg')
                iconRasterScale: stage.zoom
                restFill: root.tab === 'now' ? Qt.alpha(root.tokens.text, 0.12) : Theme.tokens.surfaceRaised
                accessibleName: root.t('{tab} settings', { tab: root.tabLabels[root.tab] || '' })
                checked: root.settingsOpen
                onClicked: root.settingsOpen = !root.settingsOpen
            }
            Row {
                id: status
                objectName: 'game-hub-status'
                anchors.right: parent.right
                anchors.rightMargin: stage.compact ? settingsButton.width + Metrics.space2 : 0
                y: header.utilitiesY + (header.rowHeight - height) / 2
                spacing: stage.compact ? Metrics.space2 : Metrics.space5
                PentadText {
                    id: padStatus
                    readonly property var pad: root.services.gamepad && (root.services.gamepad.pads || []).length > 0 ? root.services.gamepad.pads[0] : null
                    readonly property bool hasBattery: !!pad && Number.isFinite(pad.battery)
                    readonly property bool low: hasBattery && pad.battery <= 20 && !pad.charging
                    readonly property string name: pad ? Pad.shortPadName(pad.name) : ''
                    readonly property string charge: hasBattery ? pad.battery + '%' : ''
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== ''
                    width: Math.min(implicitWidth, stage.compact ? 96 : Math.max(0, header.width - settingsButton.x - settingsButton.width - clock.width - (way.visible ? way.width + status.spacing : 0) - 2 * status.spacing))
                    role: stage.compact ? 'caption' : 'body'
                    solid: true
                    color: low ? Theme.tokens.error : Theme.tokens.text
                    text: stage.compact && !header.stacked ? charge : [name, charge].filter(Boolean).join('  ·  ')
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    Accessible.name: [name, charge].filter(Boolean).join(', ')
                }
                // The way back, with its key; the pad's hints tell it at the bottom.
                Item {
                    id: way
                    objectName: 'game-hub-back'
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.padConnected && !stage.compact
                    width: wayRow.width
                    height: Metrics.controlLarge
                    Accessible.role: Accessible.Button
                    Accessible.name: wayWords.text
                    Accessible.onPressAction: root.command('back')
                    Row {
                        id: wayRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space3
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: wayKey.implicitWidth + 2 * Metrics.space2 + 2
                            height: Metrics.controlSmall
                            radius: Metrics.radiusMedium
                            color: Qt.alpha(root.tokens.text, wayHover.hovered ? 0.24 : 0.16)
                            HubCentredText {
                                id: wayKey
                                anchors.centerIn: parent
                                font.pixelSize: Metrics.textBody + 1
                                font.weight: Font.Medium
                                color: root.tokens.text
                                text: 'Esc'
                            }
                        }
                        HubCentredText {
                            id: wayWords
                            anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: Metrics.textTitle
                            color: root.tokens.text
                            text: root.capture.editing || root.settingsOpen ? root.t('Back') : root.overGame ? root.t('Back to the game') : root.t('Close')
                        }
                    }
                    HoverHandler { id: wayHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.command('back') }
                }
                HubCentredText {
                    id: clock
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: stage.compact ? Metrics.textBody : Metrics.textTitle
                    font.weight: Font.DemiBold
                    font.features: { 'tnum': 1 }
                    color: Qt.alpha(Theme.tokens.textStrong, 1)
                    text: Qt.formatTime(new Date(root.now), 'hh:mm')
                }
            }
        }

        // ---- the tabs ----
        Item {
            id: page
            anchors.top: header.bottom
            anchors.topMargin: stage.compact ? Metrics.space3 : Metrics.space6
            anchors.bottom: stage.compact && !root.padConnected ? parent.bottom : footer.top
            anchors.bottomMargin: stage.compact ? Metrics.space2 : Metrics.space5
            x: header.x
            width: header.width

            GameHubNow {
                id: nowTab
                zoom: stage.zoom
                tokens: root.tokens
                compact: stage.compact
                padConnected: root.padConnected
                padFamily: root.padFamily
                anchors.fill: parent
                visible: root.tab === 'now'
                services: root.services
                presented: root.presented && visible
                library: root.library
                featured: root.featured
                onLaunchRequested: game => root.launch(game)
                onTabRequested: name => root.showTab(name)
                onCloseRequested: root.closeRequested()
            }
            GameHubLibrary {
                id: gamesTab
                zoom: stage.zoom
                tokens: root.tokens
                cutouts: root.hubSettings.cutouts
                anchors.fill: parent
                visible: root.tab === 'games'
                services: root.services
                presented: root.presented && visible
                library: root.library
                featured: root.featured
                onLaunchRequested: game => root.launch(game)
                onGuideRequested: root.openGuide()
                onSetupRequested: {
                    root.settingsRow = 'settings-game-store-anticheat';
                    root.settingsOpen = true;
                }
                onCloseRequested: root.closeRequested()
                onClipsRequested: title => {
                    replaysTab.showGame(title);
                    root.showTab('replays');
                }
            }
            GameHubReplays {
                id: replaysTab
                zoom: stage.zoom
                anchors.fill: parent
                visible: root.tab === 'replays'
                services: root.services
                presented: root.presented && visible
                onCloseRequested: root.closeRequested()
            }
            GameHubStats {
                id: statsTab
                zoom: stage.zoom
                anchors.fill: parent
                visible: root.tab === 'stats'
                services: root.services
                presented: root.presented && visible
            }
        }

        // ---- the settings of the tab in view ----
        GameHubSettingsSheet {
            id: sheet
            anchors.top: header.bottom
            anchors.bottom: root.padConnected ? footer.top : parent.bottom
            anchors.bottomMargin: root.padConnected ? -Metrics.space3 : 0
            anchors.left: parent.left
            anchors.right: parent.right
            services: root.services
            tab: root.tab
            tabLabel: root.tabLabels[root.tab] || ''
            startRow: root.settingsRow
            open: root.settingsOpen && root.presented
            zoom: stage.zoom
            onCloseRequested: root.settingsOpen = false
        }

        // ---- what the buttons do here ----
        Row {
            id: footer
            objectName: 'game-hub-pad-hints'
            readonly property var shownHints: [acceptHint, secondaryHint, settingsHint, backHint].filter(hint => hint.visible)
            readonly property real wordsWidth: shownHints.reduce((sum, hint) => sum + hint.labelledWidth, 0)
                + Math.max(0, shownHints.length - 1) * spacing
            readonly property bool showWords: wordsWidth <= header.width
            anchors.right: header.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: stage.compact ? Metrics.space2 : Metrics.space6
            spacing: stage.compact ? Metrics.space2 : Metrics.space3
            visible: root.padConnected
            height: stage.compact ? Metrics.controlMedium + Metrics.space1 : Metrics.space6 + Metrics.space4
            HubButtonHint {
                id: acceptHint
                family: root.padFamily
                anchors.verticalCenter: parent.verticalCenter
                button: 'a'
                zoom: stage.zoom
                disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                showLabel: footer.showWords
                label: root.settingsOpen ? root.t('Select') : root.focusHint === 'none' ? '' : root.focusHint ? root.hintText(root.focusHint) : root.tab === 'games' && gamesTab.focusRow <= 1 ? root.t('Play game') : root.tab === 'stats' ? '' : root.t('Select')
                onClicked: root.command('accept')
                visible: label !== ''
            }
            HubButtonHint {
                id: secondaryHint
                family: root.padFamily
                anchors.verticalCenter: parent.verticalCenter
                button: 'x'
                zoom: stage.zoom
                disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                showLabel: footer.showWords
                onClicked: root.command('secondary')
                label: root.settingsOpen ? '' : root.current.secondaryHint && root.current.secondaryHint === root.focusHint ? '' : root.current.secondaryHint ? root.hintText(root.current.secondaryHint) : root.tab === 'games' ? root.t('Clips') : ''
                visible: label !== ''
            }
            // The pad's menu key opens the settings; told here with the other keys, not beside the
            // settings button, where it read as a second settings button.
            HubButtonHint {
                id: settingsHint
                family: root.padFamily
                anchors.verticalCenter: parent.verticalCenter
                button: 'menu'
                zoom: stage.zoom
                disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                showLabel: footer.showWords
                label: root.t('Settings')
                visible: !root.settingsOpen && !root.capture.editing
                onClicked: root.command('settings')
            }
            HubButtonHint {
                id: backHint
                family: root.padFamily
                anchors.verticalCenter: parent.verticalCenter
                button: 'b'
                zoom: stage.zoom
                disc: stage.compact ? Metrics.controlSmall : Metrics.space6 + Metrics.space2
                showLabel: footer.showWords
                label: root.capture.editing || root.settingsOpen ? root.t('Back') : root.t('Close')
                onClicked: root.command('back')
            }
        }
    }
}
