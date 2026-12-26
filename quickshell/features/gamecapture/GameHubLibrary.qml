pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library
import "../../logic/game-hub.mjs" as Hub

// The game hub's "Games" tab, a console shelf: one row of games along the top (tall covers, or square
// tiles: Settings → Games → Games in the hub), the focused one a size larger; under it the focused
// game's name, its numbers, Play and Clips; at the bottom its newest clips (only the clips: what to
// do with one is in the player and on Replays). What belongs together stands close (the name and
// its numbers; the clips and their heading) and the groups stand far apart.
// The hub (GameHubView.qml) spreads the focused game's picture over the whole screen behind it
// (`shown`). Games come from Steam, Heroic and Lutris (tools/pentad_sources.py games) and the
// desktop entries that are games; hours from the play-time record (services/GameHub.qml). A game
// with no art gets a cover made from its name (Library.coverTitle) in the theme's accent.
// A game that Easy Anti-Cheat would close at start says what the PC misses, with a way to the steps
// (Library.anticheatMissing). Epic's launcher is installed from Settings → Games → Game stores.
HubTab {
    id: root
    property var library: []
    property var featured: null
    signal launchRequested(var game)
    signal guideRequested
    // The Games settings sheet, where Game stores has the next step of the anti-cheat setup.
    signal setupRequested
    signal clipsRequested(string game)
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var launcher: services.gameLaunch || null
    // Whether the characters of a game's art may step out of its frame (Settings → Games).
    property bool cutouts: true
    // The page is two columns: the shelf, the game and its Steam achievements on the left; its art and its clips
    // on the right. Both columns start and end on the same lines.
    readonly property int gutter: Metrics.space6 + Metrics.space2
    readonly property int leftWidth: Math.round(width * 0.42)
    readonly property int rightX: leftWidth + gutter
    readonly property int rightWidth: width - rightX
    // The clips: three side by side across the right column, under their heading.
    readonly property int clipGap: Metrics.space5 - Metrics.space1
    readonly property int questInset: Metrics.space5 + Metrics.space1
    readonly property int clipTileWidth: Math.floor((rightWidth - 2 * clipGap) / 3)
    readonly property var cutout: shown && shown.hero && launcher && launcher.art[shown.hero] ? launcher.art[shown.hero] : null
    readonly property string cutoutPath: cutouts && cutout && cutout.cutout ? cutout.cutout : ''
    readonly property string appId: Library.steamAppId(shown)
    readonly property var steamAchievements: appId !== '' && launcher && launcher.achievements[appId] ? launcher.achievements[appId] : null
    // The trophy shelf: as many pictures as fit across the card.
    readonly property int trophySize: Metrics.space6 + Metrics.space2
    readonly property int trophyGap: Metrics.space2 + Metrics.space1
    readonly property int shelfCount: Math.max(0, Math.floor((leftWidth - 2 * questInset + trophyGap) / (trophySize + trophyGap)))
    readonly property var showcase: Library.achievementShowcase(steamAchievements, shelfCount)
    // How it starts here and how it runs for others (tools/pentad_launch_advice.py): two more facts
    // and, when it needs one, a tip.
    readonly property var launchAdvice: Library.launchAdvice(appId !== '' && launcher && launcher.advice ? launcher.advice[appId] : null)
    onShownChanged: askArt()
    onPresentedChanged: askArt()
    onCutoutsChanged: askArt()
    function askArt() {
        if (presented && shown && launcher && typeof launcher.requestArt === 'function')
            launcher.requestArt(shown, cutouts);
    }
    readonly property string problem: launcher ? Library.anticheatMissing(services.i18n, shown, launcher.anticheat) : ''
    readonly property bool blocked: problem !== ''
    readonly property var unmetNames: blocked ? Library.unmetRequirementNames(shown, launcher.anticheat) : []
    // With CachyOS's eac-setup the first button is the next step instead of the guide; a restart asks twice.
    readonly property var step: blocked ? Library.anticheatStep(services.i18n, launcher.anticheat) : null
    readonly property bool restartsToPlay: step !== null && step.action === 'restart'
    property bool confirmingRestart: false
    onStepChanged: confirmingRestart = false
    Timer {
        interval: 6000
        running: root.confirmingRestart
        onTriggered: root.confirmingRestart = false
    }
    function fix() {
        if (!step) root.guideRequested();
        else if (!restartsToPlay) root.setupRequested();
        else if (!confirmingRestart) confirmingRestart = true;
        else {
            confirmingRestart = false;
            launcher.takeAnticheatStep('restart');
        }
    }
    readonly property string requirementsGame: shown ? shown.id : ''
    readonly property bool narrowWarning: blocked && width < 560
    property bool requirementsExpanded: false
    onRequirementsGameChanged: requirementsExpanded = false
    onVisibleChanged: if (!visible) requirementsExpanded = false
    backHandler: function() {
        if (!requirementsExpanded) return false;
        requirementsExpanded = false;
        focusOn(requirementsButton);
        Qt.callLater(pageViewport.revealFocus);
        return true;
    }
    readonly property bool squares: Hub.hubSettings(services.config && services.config.documents ? services.config.documents.interface : null).shelf === 'icons'
    readonly property bool padConnected: !!services.gamepad && services.gamepad.connected.length > 0
    readonly property string padFamily: services.gamepad ? services.gamepad.family || 'xbox' : 'xbox'
    // The game the page shows: the focused cover's, kept while the focus is on the buttons or clips.
    property var picked: null
    readonly property var shown: picked || featured
    readonly property var clips: shown ? Library.recentClipsOf(capture ? capture.captures : [], shown.title, 3) : []
    readonly property var tiles: {
        const list = [];
        for (let index = 0; index < covers.count; index++)
            list.push(covers.itemAt(index));
        return list.filter(Boolean);
    }
    // Filled after the clips change, not bound: the clips follow the focus, and a bound row would
    // feed the focus back into itself.
    property var clipTiles: []
    function collectClips() {
        const list = [];
        for (let index = 0; index < clipRepeater.count; index++)
            list.push(clipRepeater.itemAt(index));
        clipTiles = list.filter(Boolean);
    }

    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function duration(seconds) {
        return Library.playHistoryLabel(root.services.i18n, seconds, !!root.services.gameHub
            && root.services.gameHub.countPlayTime === true);
    }
    function storeName(game) {
        return game.store || t('Shortcut');
    }
    // Plays the clip right here, in the hub's player on Replays (B comes back).
    function watch(item) {
        if (item) capture.watchCapture(item.path, 'games');
    }
    function clipLength(item) {
        const seconds = capture && capture.durations ? capture.durations[item.path] : 0;
        if (!(seconds > 0))
            return '';
        const whole = Math.round(seconds);
        return Math.floor(whole / 60) + ':' + String(whole % 60).padStart(2, '0');
    }

    // The buttons follow the shown game; like the clips they are filled afterwards, not bound,
    // because the shown game follows the focus.
    property var actionRows: []
    function collectActions() {
        actionRows = blocked ? [[requirementsButton], [guideButton, playButton, clipsButton]] : [[playButton, clipsButton]];
    }
    onBlockedChanged: {
        if (!blocked) {
            requirementsExpanded = false;
            if (pageViewport) pageViewport.contentY = 0;
        }
        Qt.callLater(collectActions);
    }
    Component.onCompleted: collectActions()

    rows: [tiles].concat(actionRows, [clipTiles])
    focusRow: 0
    onFocusedItemChanged: {
        if (focusedItem && focusedItem.game) {
            picked = focusedItem.game;
            shelf.reveal(focusedItem);
        }
        if (blocked && pageViewport) Qt.callLater(pageViewport.revealFocus);
    }
    onLibraryChanged: if (picked && !library.some(game => game.id === picked.id))
        picked = null
    onSecondary: if (root.shown)
        root.clipsRequested(root.shown.title)

    // A small screen must not leave the warning or its actions underneath the hub footer.
    // Normal game pages retain their previous coordinates. Only an overflowing warning page scrolls.
    Flickable {
        id: pageViewport
        objectName: 'game-hub-warning-viewport'
        anchors.fill: parent
        contentWidth: width
        readonly property real tail: Math.max(questCard.visible ? questCard.height : 0, clipBlock.visible ? clipBlock.height : 0)
        contentHeight: root.blocked ? Math.max(height,
            Math.max(details.y + details.height, heroCard.visible ? heroCard.y + heroCard.height : 0)
            + (tail ? tail + root.gutter : 0) + Metrics.space2) : height
        interactive: root.blocked && contentHeight > height
        clip: root.blocked
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        function revealFocus() {
            const item = root.focusedItem;
            if (!root.blocked || !item || !item.visible || !height) return;
            const top = item.mapToItem(contentItem, 0, 0).y;
            const pad = Metrics.space2;
            if (top < contentY + pad) contentY = Math.max(0, top - pad);
            else if (top + item.height > contentY + height - pad)
                contentY = Math.min(contentHeight - height, top + item.height + pad - height);
        }
        onContentHeightChanged: if (contentY > contentHeight - height) contentY = Math.max(0, contentHeight - height)
    }

    // ---- the shelf ----
    Flickable {
        id: shelf
        parent: pageViewport.contentItem
        objectName: 'game-hub-shelf'
        anchors.left: parent.left
        anchors.top: parent.top
        width: root.leftWidth
        height: bigHeight + 2 * Metrics.space4
        // Covers are the stores' 2:3 box art (Steam's 600×900), whole, so the art's own title is never
        // cut; tiles are square, like a console's home row.
        readonly property int smallWidth: root.squares ? 108 : 100
        readonly property int smallHeight: root.squares ? smallWidth : smallWidth * 3 / 2
        readonly property int bigWidth: smallWidth + Metrics.space3
        readonly property int bigHeight: root.squares ? bigWidth : bigWidth * 3 / 2
        readonly property int edgeInset: Metrics.space1
        readonly property int smallRadius: root.squares ? Metrics.radiusLarge + Metrics.space1 : Metrics.radiusLarge
        readonly property int bigRadius: root.squares ? Metrics.radiusLarge + Metrics.space3 : Metrics.radiusLarge + Metrics.space1
        contentWidth: Math.max(width, coverRow.width + 2 * edgeInset)
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // Scrolls the focused cover into view.
        function reveal(item) {
            if (width <= 0 || !item || item.parent !== coverRow)
                return;
            const left = item.x + coverRow.x - edgeInset;
            const right = item.x + coverRow.x + item.width + edgeInset;
            if (left < contentX)
                contentX = Math.max(0, left);
            else if (right > contentX + width)
                contentX = Math.min(Math.max(0, contentWidth - width), right - width);
        }
        onWidthChanged: if (root.focusedItem && root.focusedItem.game) reveal(root.focusedItem)
        Behavior on contentX {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
        Row {
            id: coverRow
            x: shelf.edgeInset
            y: Metrics.space4
            height: shelf.bigHeight
            // A small cover has the old 16 px gap. When the face grows, only its own slot is
            // used, not the next hit target; rapidly changing focus cannot make faces collide.
            spacing: Metrics.space1
            Repeater {
                id: covers
                model: root.library
                delegate: Item {
                    id: tile
                    required property var modelData
                    readonly property var game: modelData
                    readonly property bool focused: root.focusedItem === tile
                    readonly property var made: Library.coverTitle(game.title)
                    // Easy Anti-Cheat would close it at start: a red lock on the cover says so.
                    readonly property bool blocked: !!root.launcher && Library.anticheatMissing(null, game, root.launcher.anticheat) !== ''
                    signal clicked
                    // The focused game is the large one; while the focus is on the row the others step back.
                    opacity: focused || root.focusRow !== 0 ? 1 : 0.8
                    Behavior on opacity {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    width: shelf.bigWidth
                    height: shelf.bigHeight
                    onClicked: root.launchRequested(tile.game)
                    Accessible.role: Accessible.Button
                    Accessible.name: tile.game.title
                    Accessible.onPressAction: tile.clicked()
                    ContinuousSurface {
                        rasterScale: root.zoom
                        id: face
                        anchors.horizontalCenter: parent.horizontalCenter
                        // Tall covers share a bottom line, square tiles share a center line.
                        y: root.squares ? (tile.height - height) / 2 : tile.height - height
                        width: tile.focused ? shelf.bigWidth : shelf.smallWidth
                        height: tile.focused ? shelf.bigHeight : shelf.smallHeight
                        extent: tile.focused ? shelf.bigRadius : shelf.smallRadius
                        fill: root.tokens.surfaceRaised
                        Behavior on width {
                            enabled: !Theme.tokens.reducedMotion
                            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                        }
                        Behavior on height {
                            enabled: !Theme.tokens.reducedMotion
                            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                        }
                        // A made cover: a glow of the accent, the game's own icon (or else its first
                        // letter, large) and its name.
                        Rectangle {
                            anchors.fill: parent
                            visible: picture.status !== Image.Ready
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.alpha(root.tokens.accent, 0.42) }
                                GradientStop { position: 1; color: Qt.alpha(root.tokens.accent, 0.06) }
                            }
                        }
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 2 * Metrics.space3
                            spacing: Metrics.space2
                            visible: picture.status !== Image.Ready
                            PentadIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: !!(tile.game.icon || tile.game.iconName)
                                source: tile.game.icon ? tile.game.icon : tile.game.iconName ? 'image://icon/' + tile.game.iconName : ''
                                symbolic: false
                                pixelSize: Metrics.space6 + Metrics.space2
                                rasterScale: root.zoom
                            }
                            PentadText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: !tile.game.icon && !tile.game.iconName
                                solid: true
                                font.pixelSize: Metrics.textHero
                                font.weight: Font.Bold
                                color: Qt.alpha(root.tokens.textStrong, 0.9)
                                text: tile.made.name.charAt(0).toLocaleUpperCase()
                            }
                            PentadText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: 'caption'
                                solid: true
                                font.weight: Font.DemiBold
                                color: root.tokens.textStrong
                                text: tile.made.name
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        // Square tiles take the game's wide art (cropped to its middle) where covers take
                        // the tall box art.
                        Image {
                            id: picture
                            anchors.fill: parent
                            source: root.squares ? (tile.game.image || tile.game.hero || tile.game.cover) : (tile.game.cover || tile.game.image || tile.game.hero)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.height: Math.ceil(shelf.bigHeight * root.zoom)
                        }
                    }
                    Rectangle {
                        objectName: 'game-hub-cover-lock'
                        visible: tile.blocked
                        // Concentric with the cover's corner: inset = the corner's radius minus the disc's.
                        anchors.right: face.right
                        anchors.top: face.top
                        anchors.margins: Math.max(Metrics.space2, face.extent - width / 2)
                        width: Metrics.space6 + Metrics.space1
                        height: width
                        radius: width / 2
                        color: root.tokens.error
                        PentadIcon {
                            anchors.centerIn: parent
                            source: root.icon('controls/lock')
                            pixelSize: Metrics.space4 + Metrics.space1
                            rasterScale: root.zoom
                            color: root.tokens.onAccent
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.focusOn(tile)
                        onClicked: tile.clicked()
                    }
                }
            }
        }
    }
    PentadText {
        parent: pageViewport.contentItem
        anchors.top: shelf.bottom
        anchors.topMargin: Metrics.space6
        anchors.left: parent.left
        visible: root.library.length === 0
        role: 'title'
        color: root.tokens.textMuted
        text: root.t('No games found')
    }

    // ---- the focused game: where it is from, its name and numbers, then what to do ----
    Column {
        id: details
        parent: pageViewport.contentItem
        objectName: 'game-hub-details'
        anchors.top: shelf.bottom
        anchors.topMargin: root.squares ? Metrics.space6 + Metrics.space5 : Metrics.space6 + Metrics.space2
        anchors.left: parent.left
        width: root.narrowWarning ? root.width : root.leftWidth
        spacing: 0
        visible: !!root.shown
        PentadText {
            solid: true
            font.pixelSize: Metrics.textSection + Metrics.space1 / 2
            color: Qt.alpha(root.tokens.textStrong, 0.68)
            text: root.shown ? root.storeName(root.shown) + (root.shown.today > 0 ? '  ·  ' + root.t('Played today') : '') : ''
        }
        Item {
            width: 1
            height: Metrics.space2
        }
        // The game's name is literal text, even when the store provides a wordmark or logo.
        // Art loading cannot change its baseline or move the Play and Clips controls.
        PentadText {
            id: title
            objectName: 'game-hub-title'
            width: parent.width
            readonly property int displaySize: Math.min(root.squares ? Metrics.textHero * 2 : Math.round(Metrics.textHero * 5 / 3),
                Math.max(Metrics.textTitle + Metrics.space1, Math.round(width / 7)))
            solid: true
            font.pixelSize: displaySize
            font.weight: Font.DemiBold
            font.letterSpacing: -displaySize * 0.025
            color: Qt.alpha(root.tokens.textStrong, 1)
            text: root.shown ? root.shown.title : ''
            textFormat: Text.PlainText
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            Accessible.role: Accessible.Heading
            Accessible.name: text
            HoverHandler { id: titleHover }
            PentadToolTip {
                anchorItem: title
                visible: title.truncated && titleHover.hovered
                text: title.text
            }
        }
        Item {
            width: 1
            height: Metrics.space5 + Metrics.space1
        }
        // Its numbers: this week, all the time, clips.
        // Wraps to a second line where the column is too narrow for every fact.
        Flow {
            width: parent.width
            spacing: Metrics.space6 + Metrics.space2
            Repeater {
                model: !root.shown ? [] : [
                    { value: root.duration(root.shown.week), label: root.t('this week') },
                    { value: root.duration(root.shown.total), label: root.t('in all') },
                    { value: String(root.shown.clips || 0), label: root.t('clips') }
                ].concat(root.launchAdvice.facts.map(item => ({ value: root.t(item.value), label: root.t(item.label) })))
                delegate: Column {
                    id: fact
                    required property var modelData
                    spacing: Metrics.space2
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textTitle + Metrics.space1
                        font.weight: Font.Medium
                        font.features: { 'tnum': 1 }
                        color: Qt.alpha(root.tokens.textStrong, 0.95)
                        text: fact.modelData.value
                    }
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textSection
                        color: Qt.alpha(root.tokens.textStrong, 0.6)
                        text: fact.modelData.label
                    }
                }
            }
        }
        // What to try when it runs poorly for others, and its own launch options.
        PentadText {
            objectName: 'game-hub-launch-tip'
            visible: text !== ''
            width: parent.width
            topPadding: Metrics.space4
            font.pixelSize: Metrics.textSection
            color: Qt.alpha(root.tokens.textStrong, 0.7)
            wrapMode: Text.WordWrap
            text: [root.launchAdvice.tip ? root.t(root.launchAdvice.tip) : '',
                root.launchAdvice.options ? root.t('Launch options: {options}', { options: root.launchAdvice.options }) : ''].filter(Boolean).join('  ·  ')
        }
        Item {
            width: 1
            height: Metrics.space6
        }
        // A short disclosure, not a long warning spilling into the artwork. The names come from
        // the existing read-only report; expanding it is distinct from opening the guide or playing.
        Rectangle {
            id: blockedCard
            objectName: 'game-hub-blocked'
            visible: root.blocked
            width: parent.width
            height: warningContents.height + 2 * Metrics.space3
            radius: Metrics.radiusLarge
            color: Qt.alpha(root.tokens.error, warningHover.hovered || root.focusedItem === requirementsButton ? 0.15 : 0.09)
            Column {
                id: warningContents
                x: Metrics.space3
                y: x
                width: parent.width - 2 * x
                spacing: Metrics.space3
                Item {
                    id: requirementsButton
                    objectName: 'game-hub-requirements'
                    width: parent.width
                    height: Math.max(Metrics.controlMedium, warningTitle.height + Metrics.space1 + provider.height)
                    signal clicked
                    onClicked: {
                        root.focusOn(requirementsButton);
                        root.requirementsExpanded = !root.requirementsExpanded;
                        Qt.callLater(pageViewport.revealFocus);
                    }
                    // Read a long expanded list by gamepad before moving on to the actions.
                    function nudge(direction) {
                        if (!root.requirementsExpanded || (direction !== 'up' && direction !== 'down')) return false;
                        const top = blockedCard.y + details.y;
                        const step = Math.max(Metrics.controlMedium, pageViewport.height * 0.7);
                        const here = pageViewport.contentY;
                        const next = direction === 'down' ? Math.min(here + step, top + blockedCard.height + Metrics.space2 - pageViewport.height,
                            pageViewport.contentHeight - pageViewport.height) : Math.max(0, here - step, top - Metrics.space2);
                        if (direction === 'down' ? next <= here + 1 : next >= here - 1) return false;
                        pageViewport.contentY = next;
                        return true;
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: warningTitle.text
                    Accessible.description: provider.text + '. ' + (root.requirementsExpanded ? root.t('Hide details') : root.t('Show details'))
                    Accessible.expandable: true
                    Accessible.expanded: root.requirementsExpanded
                    Accessible.onPressAction: clicked()
                    PentadIcon {
                        id: warningGlyph
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        source: root.icon('controls/lock')
                        pixelSize: Metrics.panelIcon
                        rasterScale: root.zoom
                        color: root.tokens.error
                    }
                    Column {
                        anchors.left: warningGlyph.right
                        anchors.leftMargin: Metrics.space3
                        anchors.right: disclosureGlyph.left
                        anchors.rightMargin: Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space1
                        PentadText {
                            id: warningTitle
                            role: 'body'
                            solid: true
                            width: parent.width
                            font.weight: Font.DemiBold
                            color: root.tokens.textStrong
                            text: root.t('Cannot launch yet')
                            Accessible.ignored: true
                        }
                        PentadText {
                            id: provider
                            width: parent.width
                            role: 'caption'
                            solid: true
                            color: root.tokens.textMuted
                            text: 'Easy Anti-Cheat'
                            Accessible.ignored: true
                        }
                    }
                    PentadIcon {
                        id: disclosureGlyph
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        source: root.icon('chevron-right')
                        pixelSize: Metrics.statusIcon
                        rasterScale: root.zoom
                        rotation: root.requirementsExpanded ? 90 : 0
                        color: root.tokens.textMuted
                    }
                    HoverHandler { id: warningHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: requirementsButton.clicked() }
                }
                Column {
                    visible: root.requirementsExpanded
                    width: parent.width
                    spacing: Metrics.space2
                    Repeater {
                        model: root.requirementsExpanded ? root.unmetNames : []
                        delegate: PentadText {
                            required property string modelData
                            objectName: 'game-hub-requirement-name'
                            width: warningContents.width
                            role: 'body'
                            color: root.tokens.text
                            text: modelData
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
        Item {
            visible: root.blocked
            width: 1
            height: Metrics.space5
        }
        Flow {
            width: root.blocked ? parent.width : Math.max(parent.width, playButton.width + clipsButton.width + spacing)
            spacing: Metrics.space3
            HubActionButton {
                id: guideButton
                compact: root.blocked && details.width < 460
                tokens: root.tokens
                objectName: 'game-hub-guide'
                visible: root.blocked
                primary: true
                zoom: root.zoom
                icon: root.icon(root.restartsToPlay ? 'controls/restart-alt' : root.step ? 'controls/settings' : 'updates/open-in-new')
                text: !root.step ? root.t('How to fix') : !root.restartsToPlay ? root.t('Set up')
                    : root.confirmingRestart ? root.t('Restart now?') : root.step.label
                padButton: root.padConnected ? 'a' : ''
                padFamily: root.padFamily
                onClicked: root.fix()
                HubFocusRing { shown: root.focusedItem === guideButton; grow: guideButton.compact ? 1 : 1.08 }
            }
            HubActionButton {
                id: playButton
                compact: root.blocked && details.width < 460
                tokens: root.tokens
                objectName: 'game-hub-play'
                primary: !root.blocked
                zoom: root.zoom
                icon: root.icon('media/play-arrow')
                text: root.blocked ? root.t('Play anyway') : root.t('Play game')
                padButton: root.padConnected && !root.blocked ? 'a' : ''
                padFamily: root.padFamily
                onClicked: root.launchRequested(root.shown)
                HubFocusRing { shown: root.focusedItem === playButton; grow: playButton.compact ? 1 : 1.08 }
            }
            HubActionButton {
                id: clipsButton
                compact: root.blocked && details.width < 460
                tokens: root.tokens
                zoom: root.zoom
                icon: root.icon('tools/movie')
                text: root.t('Clips')
                count: root.shown && root.shown.clips > 0 ? String(root.shown.clips) : ''
                onClicked: root.clipsRequested(root.shown ? root.shown.title : '')
                HubFocusRing { shown: root.focusedItem === clipsButton; grow: clipsButton.compact ? 1 : 1.08 }
            }
        }
    }

    // ---- its art, the characters stepping out over the frame's top edge ----
    // The art fills a card beside the game's name, from the top of its store line to the bottom of its
    // buttons. With a cut-out (services/GameLaunch.qml art) the art is drawn larger, standing on the
    // card's bottom edge, so the characters' heads rise above the card; the cut-out is drawn again over
    // the card without its clip, above the card's top edge only.
    readonly property string heroArt: shown ? (shown.hero || shown.image || shown.cover || '') : ''
    readonly property bool stepsOut: cutoutPath !== '' && heroPicture.status === Image.Ready && cutoutPicture.status === Image.Ready
    ContinuousSurface {
        id: heroCard
        parent: pageViewport.contentItem
        objectName: 'game-hub-hero'
        rasterScale: root.zoom
        x: root.narrowWarning ? 0 : root.rightX
        y: root.narrowWarning ? details.y + details.height + root.gutter : details.y
        width: root.narrowWarning ? root.width : root.rightWidth
        height: root.narrowWarning ? Math.round(width * 9 / 16) : details.height
        extent: Metrics.radiusLarge * 2 + Metrics.space1
        fill: root.tokens.surfaceRaised
        visible: !!root.shown && (root.heroArt !== '' || heroBrand.status === Image.Ready)
        Image {
            id: heroPicture
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            // Taller than the card while the characters step out, so they reach over its top.
            height: root.cutoutPath !== '' ? Math.round(parent.height * 1.55) : parent.height
            // As wide as the art is at that height, but never narrower than the card.
            width: Math.max(parent.width, root.cutoutPath !== '' && implicitHeight > 0 ? Math.round(height * implicitWidth / implicitHeight) : 0)
            source: root.heroArt
            fillMode: Image.PreserveAspectCrop
            horizontalAlignment: Image.AlignRight
            asynchronous: true
            smooth: true
            mipmap: true
            sourceSize.height: Math.ceil(height * root.zoom)
        }
        // The name side of the card fades into the page, so the art leans away from the text.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(root.tokens.surface, 0.55) }
                GradientStop { position: 0.5; color: 'transparent' }
            }
        }
    }
    Item {
        id: stepOut
        parent: pageViewport.contentItem
        objectName: 'game-hub-hero-cutout'
        x: heroCard.x
        width: heroCard.width
        // From the top of the page to just above the card's lower corners; below that the card's own
        // picture (the same pixels) shows them.
        y: 0
        height: heroCard.y + heroCard.height - heroCard.extent
        clip: true
        visible: heroCard.visible && root.stepsOut && !root.narrowWarning
        Image {
            id: cutoutPicture
            x: heroPicture.x
            y: heroCard.y + heroPicture.y
            width: heroPicture.width
            height: heroPicture.height
            source: root.cutoutPath !== '' ? 'file://' + root.cutoutPath : ''
            fillMode: Image.PreserveAspectCrop
            horizontalAlignment: Image.AlignRight
            asynchronous: true
            smooth: true
            mipmap: true
            sourceSize.height: Math.ceil(heroPicture.height * root.zoom)
        }
    }

    // A store's logo belongs to the artwork, not the name column. Keep it bounded over the
    // quiet end of the card even when a character's cutout extends out of the picture.
    ContinuousSurface {
        anchors.fill: heroCard
        extent: heroCard.extent
        rasterScale: root.zoom
        fill: 'transparent'
        visible: heroCard.visible && heroBrand.status === Image.Ready
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: heroBrand.height + Metrics.space6
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(root.tokens.scrim, 0.50) }
                GradientStop { position: 1; color: 'transparent' }
            }
        }
        Image {
            id: heroBrand
            objectName: 'game-hub-brand-art'
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: Metrics.space4
            width: Math.min(256, Math.max(0, parent.width - 2 * Metrics.space4) / 2)
            height: Math.min(72, Math.max(0, parent.height - 2 * Metrics.space4) / 3)
            source: root.shown && root.shown.logo ? root.shown.logo : ''
            fillMode: Image.PreserveAspectFit
            horizontalAlignment: Image.AlignLeft
            verticalAlignment: Image.AlignTop
            asynchronous: true
            sourceSize.height: Math.ceil(height * root.zoom)
            Accessible.ignored: true
        }
    }

    // ---- Steam achievements, as a trophy shelf: only what Steam records ----
    // A ring of how many are unlocked; the rarest one unlocked (with the share of players who have
    // it) and the last one unlocked; under them the pictures, unlocked in colour newest first, then
    // the locked ones most players have, in grey.
    component Trophy: Item {
        id: trophy
        property string source: ''
        property int size: root.trophySize
        width: size
        height: size
        Image {
            id: trophyPicture
            anchors.fill: parent
            source: trophy.source ? 'file://' + trophy.source : ''
            sourceSize.width: Math.ceil(trophy.size * root.zoom)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        Rectangle {
            id: trophyMask
            anchors.fill: parent
            radius: Math.round(trophy.size * 0.22)
            layer.enabled: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: trophyPicture
            maskEnabled: true
            maskSource: trophyMask
            visible: trophyPicture.status === Image.Ready
        }
        Rectangle {
            anchors.fill: parent
            radius: trophyMask.radius
            visible: trophyPicture.status !== Image.Ready
            color: root.tokens.layerWell
        }
    }
    component Highlight: Row {
        id: highlight
        property var entry: null
        property string label: ''
        spacing: Metrics.space3
        Trophy {
            anchors.verticalCenter: parent.verticalCenter
            source: highlight.entry ? highlight.entry.icon : ''
            size: Metrics.space6 + Metrics.space4
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: highlight.width - Metrics.space6 - Metrics.space4 - Metrics.space3
            spacing: Metrics.space1 / 2
            PentadText {
                width: parent.width
                solid: true
                elide: Text.ElideRight
                font.pixelSize: Metrics.textSection
                color: Qt.alpha(root.tokens.accent, 1)
                text: highlight.label
            }
            PentadText {
                width: parent.width
                solid: true
                elide: Text.ElideRight
                font.pixelSize: Metrics.textSection + Metrics.space1 / 2
                font.weight: Font.Medium
                color: Qt.alpha(root.tokens.textStrong, 0.95)
                text: highlight.entry ? highlight.entry.name : ''
            }
        }
    }
    ContinuousSurface {
        id: questCard
        parent: pageViewport.contentItem
        objectName: 'game-hub-achievements'
        rasterScale: root.zoom
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: root.leftWidth
        // It hugs its content and stands on the clips' bottom line. The title's line box starts above
        // its capitals (about a fifth of the size); the inset is measured from the capitals, so that
        // the gap above the title matches the sides and the bottom.
        readonly property int titleLead: Math.round(questTitle.font.pixelSize * 0.2)
        height: questColumn.implicitHeight + 2 * root.questInset - titleLead
        extent: Metrics.radiusLarge * 2
        fill: Qt.alpha(root.tokens.accent, 0.08)
        visible: !!root.shown && !!root.showcase
        Column {
            id: questColumn
            x: root.questInset
            y: root.questInset - questCard.titleLead
            width: parent.width - 2 * x
            spacing: Metrics.space4
            Item {
                width: parent.width
                height: questTitle.implicitHeight
                PentadText {
                    id: questTitle
                    solid: true
                    font.pixelSize: Metrics.textTitle + Metrics.space1 / 2
                    font.weight: Font.DemiBold
                    color: Qt.alpha(root.tokens.textStrong, 1)
                    text: root.t('Achievements')
                }
                PentadText {
                    anchors.right: parent.right
                    anchors.baseline: questTitle.baseline
                    solid: true
                    font.pixelSize: Metrics.textSection
                    color: Qt.alpha(root.tokens.textStrong, 0.6)
                    text: root.t('from Steam')
                }
            }
            Row {
                width: parent.width
                spacing: Metrics.space5
                // How many of all are unlocked.
                Item {
                    id: tally
                    width: Metrics.space6 * 3
                    height: width
                    PentadProgressRing {
                        anchors.fill: parent
                        running: false
                        progress: root.showcase ? root.showcase.share : 0
                        accessibleName: root.t("Achievements")
                        lineWidth: Metrics.space2
                        color: root.tokens.accent
                    }
                    Column {
                        anchors.centerIn: parent
                        PentadText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            solid: true
                            font.pixelSize: Metrics.textTitle * 1.5
                            font.weight: Font.Bold
                            font.features: { 'tnum': 1 }
                            color: Qt.alpha(root.tokens.textStrong, 1)
                            text: root.showcase ? String(root.showcase.unlocked) : ''
                        }
                        PentadText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            solid: true
                            font.pixelSize: Metrics.textSection
                            font.features: { 'tnum': 1 }
                            color: Qt.alpha(root.tokens.textStrong, 0.6)
                            text: root.showcase ? root.t('of {goal}', { goal: root.showcase.total }) : ''
                        }
                    }
                }
                Column {
                    anchors.verticalCenter: tally.verticalCenter
                    width: parent.width - tally.width - parent.spacing
                    spacing: Metrics.space4
                    Highlight {
                        width: parent.width
                        visible: !!entry
                        entry: root.showcase ? root.showcase.rarest : null
                        label: entry ? root.t('Rarest · {percent} of players', { percent: Library.percentText(root.services.i18n, entry.percent) }) : ''
                    }
                    Highlight {
                        width: parent.width
                        visible: !!entry && (!root.showcase.rarest || entry.name !== root.showcase.rarest.name)
                        entry: root.showcase ? root.showcase.latest : null
                        label: entry ? root.t('Latest · {when}', { when: Library.clipWhen(root.services.i18n, entry.time, Date.now()) }) : ''
                    }
                }
            }
            // The pictures: unlocked in colour, locked in grey and dimmed.
            Row {
                // The gaps share what is left, so the row ends on the card's right inset.
                spacing: root.shelfCount > 1 ? (parent.width - root.shelfCount * root.trophySize) / (root.shelfCount - 1) : 0
                visible: !!root.showcase && root.showcase.shelf.length > 0
                Repeater {
                    model: root.showcase ? root.showcase.shelf : []
                    delegate: Trophy {
                        required property var modelData
                        source: modelData.unlocked ? modelData.icon : modelData.gray
                        opacity: modelData.unlocked ? 1 : 0.55
                    }
                }
            }
        }
    }

    // ---- its newest clips, with their heading ----
    Column {
        id: clipBlock
        parent: pageViewport.contentItem
        objectName: 'game-hub-clips'
        x: root.rightX
        anchors.bottom: parent.bottom
        spacing: Metrics.space3
        visible: root.clips.length > 0
        PentadText {
            id: clipHeading
            solid: true
            font.pixelSize: Metrics.textSection + Metrics.space1 / 2
            color: Qt.alpha(root.tokens.textStrong, 0.68)
            text: root.t('Latest clips')
        }
        Row {
            id: clipRow
            spacing: root.clipGap
            Repeater {
                id: clipRepeater
                model: root.clips
                onItemAdded: Qt.callLater(root.collectClips)
                onItemRemoved: Qt.callLater(root.collectClips)
                delegate: Item {
                    id: clip
                    required property var modelData
                    readonly property var clip: modelData
                    signal clicked
                    // Three side by side across the right column.
                    width: root.clipTileWidth
                    height: Math.round(width * 9 / 16)
                    onClicked: root.watch(clip.modelData)
                    Behavior on scale {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: root.t('Watch clip')
                    ContinuousSurface {
                        rasterScale: root.zoom
                        id: still
                        anchors.fill: parent
                        extent: Metrics.radiusLarge + Metrics.space1
                        fill: root.tokens.layerWell
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: thumb.status !== Image.Ready
                            source: root.icon('tools/movie')
                            pixelSize: Metrics.space6
                            rasterScale: root.zoom
                            color: root.tokens.textFaint
                        }
                        Image {
                            id: thumb
                            anchors.fill: parent
                            source: root.capture.thumbnailFor(clip.modelData)
                            sourceSize.width: Math.ceil(clip.width * root.zoom)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }
                        // What the clip is, over its picture: when it was saved and what kind of
                        // capture it is, on a shade that rises from the bottom edge.
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: parent.height * 0.62
                            gradient: Gradient {
                                GradientStop { position: 0; color: 'transparent' }
                                GradientStop { position: 0.45; color: Qt.alpha(root.tokens.scrim, 0.55) }
                                GradientStop { position: 1; color: Qt.alpha(root.tokens.scrim, 0.85) }
                            }
                        }
                        Column {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Metrics.space4
                            spacing: Metrics.space1 / 2
                            PentadText {
                                width: parent.width
                                solid: true
                                elide: Text.ElideRight
                                font.pixelSize: Metrics.textSection + Metrics.space1
                                font.weight: Font.DemiBold
                                font.features: { 'tnum': 1 }
                                color: root.tokens.onGlass
                                text: Library.clipWhen(root.services.i18n, clip.modelData.modified, Date.now())
                            }
                            PentadText {
                                width: parent.width
                                solid: true
                                elide: Text.ElideRight
                                font.pixelSize: Metrics.textBody
                                color: Qt.alpha(root.tokens.onGlass, 0.72)
                                text: Library.clipFacts(root.services.i18n, clip.modelData)
                            }
                        }
                        Rectangle {
                            anchors.right: parent.right
                            anchors.top: parent.top
                            // Same corner centre as the tile (radius 20): inset = 20 - the capsule's radius.
                            anchors.margins: Metrics.radiusLarge + Metrics.space1 - height / 2
                            visible: length.text !== ''
                            width: length.implicitWidth + 2 * Metrics.space3
                            height: Metrics.space6 - Metrics.space1
                            radius: height / 2
                            color: root.tokens.glass
                            HubCentredText {
                                id: length
                                anchors.fill: parent
                                byInk: true
                                font.pixelSize: Metrics.textBody
                                font.weight: Font.Medium
                                font.features: { 'tnum': 1 }
                                color: root.tokens.onGlass
                                text: root.clipLength(clip.modelData)
                            }
                        }
                    }
                    HubFocusRing {
                        lift: true
                        shown: root.focusedItem === clip
                    }
                    MouseArea {
                        anchors.fill: still
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.focusOn(clip)
                        onClicked: clip.clicked()
                    }
                }
            }
        }
    }
}
