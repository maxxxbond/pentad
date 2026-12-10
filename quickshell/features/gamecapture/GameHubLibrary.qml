pragma ComponentBehavior: Bound
import QtQuick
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
// A store whose launcher is missing (Epic) stands last as a tile whose button installs it
// (Library.storeTiles); a game that Easy Anti-Cheat would close at start says what the PC misses,
// with a way to the steps (Library.anticheatProblem).
HubTab {
    id: root
    property var library: []
    property var featured: null
    signal launchRequested(var game)
    signal guideRequested
    signal clipsRequested(string game)
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var launcher: services.gameLaunch || null
    readonly property bool storeShown: Library.isStoreTile(shown)
    readonly property string problem: launcher ? Library.anticheatMissing(services.i18n, shown, launcher.anticheat) : ''
    readonly property bool blocked: problem !== ''
    // The line over the buttons: what the store tile brings, why its install failed, or why the
    // game cannot start yet.
    readonly property string note: {
        if (storeShown) {
            const error = launcher ? launcher.epicError : '';
            if (error === 'network')
                return t("Epic's server could not be reached. Check the connection and try again.");
            if (error === 'disk')
                return t('There is not enough room on the disk for the launcher.');
            if (error !== '')
                return t('The download was not the launcher. Try again later.');
            return t('Fortnite and your Epic library. Pentad downloads the launcher from Epic.');
        }
        return '';
    }
    readonly property string installLabel: {
        if (!launcher || !launcher.installingEpic)
            return launcher && launcher.epicError !== '' ? t('Try again') : t('Install Epic Games');
        if (launcher.epicProgress < 0 || launcher.epicProgress >= 1)
            return t('Installing…');
        return t('Installing… {percent}%', {
            percent: Math.round(launcher.epicProgress * 100)
        });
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
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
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
    property var actionButtons: []
    function collectActions() {
        actionButtons = blocked ? [guideButton, playButton, clipsButton] : [playButton, storeShown ? null : clipsButton];
    }
    onStoreShownChanged: Qt.callLater(collectActions)
    onBlockedChanged: Qt.callLater(collectActions)
    Component.onCompleted: collectActions()

    rows: [tiles, actionButtons, clipTiles]
    focusRow: 0
    onFocusedItemChanged: {
        if (focusedItem && focusedItem.game) {
            picked = focusedItem.game;
            shelf.reveal(focusedItem);
        }
    }
    onLibraryChanged: if (picked && !library.some(game => game.id === picked.id))
        picked = null
    onSecondary: if (root.shown && !root.storeShown)
        root.clipsRequested(root.shown.title)

    // ---- the shelf ----
    Flickable {
        id: shelf
        objectName: 'game-hub-shelf'
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: bigHeight + 2 * Metrics.space4
        // Covers are the stores' 2:3 box art (Steam's 600×900), whole, so the art's own title is never
        // cut; tiles are square, like a console's home row.
        readonly property int smallWidth: root.squares ? 108 : 100
        readonly property int smallHeight: root.squares ? smallWidth : smallWidth * 3 / 2
        readonly property int bigWidth: root.squares ? 136 : 124
        readonly property int bigHeight: root.squares ? bigWidth : bigWidth * 3 / 2
        readonly property int smallRadius: root.squares ? Metrics.radiusLarge + Metrics.space1 : Metrics.radiusLarge
        readonly property int bigRadius: root.squares ? Metrics.radiusLarge + Metrics.space3 : Metrics.radiusLarge + Metrics.space1
        contentWidth: coverRow.width + 2 * Metrics.space4
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // Scrolls the focused cover into view.
        function reveal(item) {
            const left = item.x + Metrics.space4;
            const right = left + shelf.bigWidth;
            if (left - Metrics.space4 < contentX)
                contentX = Math.max(0, left - Metrics.space4);
            else if (right + Metrics.space4 > contentX + width)
                contentX = Math.min(Math.max(0, contentWidth - width), right + Metrics.space4 - width);
        }
        Behavior on contentX {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
        Row {
            id: coverRow
            x: 0
            y: Metrics.space4
            height: shelf.bigHeight
            spacing: Metrics.space4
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
                    width: focused ? shelf.bigWidth : shelf.smallWidth
                    height: focused ? shelf.bigHeight : shelf.smallHeight
                    // Covers stand on one line; square tiles hang on one middle line.
                    y: root.squares ? (shelf.bigHeight - height) / 2 : shelf.bigHeight - height
                    Behavior on width {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    Behavior on height {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    onClicked: root.launchRequested(tile.game)
                    Accessible.role: Accessible.Button
                    Accessible.name: tile.game.title
                    ContinuousSurface {
                        rasterScale: root.zoom
                        id: face
                        anchors.fill: parent
                        extent: tile.focused ? shelf.bigRadius : shelf.smallRadius
                        fill: Theme.tokens.surfaceRaised
                        // A made cover: a glow of the accent, the game's own icon (or else its first
                        // letter, large) and its name.
                        Rectangle {
                            anchors.fill: parent
                            visible: picture.status !== Image.Ready
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.alpha(Theme.tokens.accent, 0.42) }
                                GradientStop { position: 1; color: Qt.alpha(Theme.tokens.accent, 0.06) }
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
                                color: Qt.alpha(Theme.tokens.textStrong, 0.9)
                                text: tile.made.name.charAt(0).toLocaleUpperCase()
                            }
                            PentadText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: 'caption'
                                solid: true
                                font.weight: Font.DemiBold
                                color: Theme.tokens.textStrong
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
                        color: Theme.tokens.error
                        PentadIcon {
                            anchors.centerIn: parent
                            source: root.icon('controls/lock')
                            pixelSize: Metrics.space4 + Metrics.space1
                            rasterScale: root.zoom
                            color: Theme.tokens.onAccent
                        }
                    }
                    MouseArea {
                        anchors.fill: face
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
        anchors.top: shelf.bottom
        anchors.topMargin: Metrics.space6
        anchors.left: parent.left
        visible: root.library.length === 0
        role: 'title'
        color: Theme.tokens.textMuted
        text: root.t('No games found')
    }

    // ---- the focused game: where it is from, its name and numbers, then what to do ----
    Column {
        id: details
        objectName: 'game-hub-details'
        anchors.top: shelf.bottom
        anchors.topMargin: root.squares ? Metrics.space6 + Metrics.space5 : Metrics.space6 + Metrics.space2
        anchors.left: parent.left
        width: Math.min(parent.width, 1100)
        spacing: 0
        visible: !!root.shown
        PentadText {
            solid: true
            font.pixelSize: Metrics.textSection + Metrics.space1 / 2
            color: Qt.alpha(Theme.tokens.textStrong, 0.68)
            text: root.storeShown ? root.t('Not installed yet') : root.shown ? root.storeName(root.shown) + (root.shown.today > 0 ? '  ·  ' + root.t('Played today') : '') : ''
        }
        Item {
            width: 1
            height: Metrics.space2
        }
        // The game's logo when its store keeps one (Steam, Heroic), as a console shows it; else its name.
        Item {
            width: parent.width
            height: logo.shows ? logo.paintedHeight : title.height
            Image {
                id: logo
                readonly property bool shows: status === Image.Ready && source.toString() !== ''
                width: Math.min(parent.width, 640)
                // At most as tall as two lines of the title would be, so the page keeps its gaps.
                height: root.squares ? 144 : 128
                source: root.shown && root.shown.logo ? root.shown.logo : ''
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                verticalAlignment: Image.AlignBottom
                y: shows ? -(height - paintedHeight) : 0
                asynchronous: true
                visible: shows
                sourceSize.width: Math.ceil(width * root.zoom)
                Accessible.ignored: true
            }
            PentadText {
                id: title
                objectName: 'game-hub-title'
                width: parent.width
                visible: !logo.shows
                solid: true
                // Big but not heavy: semibold and slightly tightened.
                font.pixelSize: root.squares ? Metrics.textHero * 2 : Math.round(Metrics.textHero * 5 / 3)
                font.weight: Font.DemiBold
                font.letterSpacing: -font.pixelSize * 0.025
                // Opaque: a translucent ink goes grey over the game's picture.
                color: Qt.alpha(Theme.tokens.textStrong, 1)
                text: root.shown ? root.shown.title : ''
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
        Item {
            width: 1
            height: Metrics.space5 + Metrics.space1
        }
        // Its numbers: this week, all the time, clips.
        Row {
            visible: !root.storeShown
            spacing: Metrics.space6 + Metrics.space2
            Repeater {
                model: !root.shown ? [] : [
                    { value: root.shown.week >= 60 ? root.duration(root.shown.week) : '—', label: root.t('this week') },
                    { value: root.shown.total >= 60 ? root.duration(root.shown.total) : '—', label: root.t('in all') },
                    { value: String(root.shown.clips || 0), label: root.t('clips') }
                ]
                delegate: Column {
                    id: fact
                    required property var modelData
                    spacing: Metrics.space2
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textTitle + Metrics.space1
                        font.weight: Font.Medium
                        font.features: { 'tnum': 1 }
                        color: Qt.alpha(Theme.tokens.textStrong, 0.95)
                        text: fact.modelData.value
                    }
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textSection
                        color: Qt.alpha(Theme.tokens.textStrong, 0.6)
                        text: fact.modelData.label
                    }
                }
            }
        }
        Item {
            width: 1
            height: Metrics.space6
        }
        PentadText {
            objectName: 'game-hub-note'
            width: parent.width
            visible: root.note !== ''
            solid: true
            font.pixelSize: Metrics.textSection
            color: Qt.alpha(Theme.tokens.textStrong, 0.8)
            text: root.note
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Item {
            visible: root.note !== ''
            width: 1
            height: Metrics.space4
        }
        // A game that Easy Anti-Cheat would close at start: a red block that cannot be missed,
        // and How to fix becomes the first button.
        Rectangle {
            id: blockedCard
            objectName: 'game-hub-blocked'
            visible: root.blocked
            width: Math.min(parent.width, blockedRow.implicitWidth + 2 * Metrics.space4)
            height: blockedRow.implicitHeight + 2 * Metrics.space4
            radius: Metrics.radiusLarge + Metrics.space1
            color: Qt.alpha(Theme.tokens.error, 0.2)
            Row {
                id: blockedRow
                x: Metrics.space4
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space4
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlLarge + Metrics.space2
                    height: width
                    radius: width / 2
                    color: Theme.tokens.error
                    PentadIcon {
                        anchors.centerIn: parent
                        source: root.icon('controls/lock')
                        pixelSize: Metrics.space5 + Metrics.space1
                        rasterScale: root.zoom
                        color: Theme.tokens.onAccent
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textTitle + Metrics.space1
                        font.weight: Font.DemiBold
                        color: Qt.alpha(Theme.tokens.textStrong, 1)
                        text: root.t("Can't play yet")
                    }
                    PentadText {
                        solid: true
                        font.pixelSize: Metrics.textSection
                        color: Qt.alpha(Theme.tokens.textStrong, 0.8)
                        text: root.t('Easy Anti-Cheat will close the game. Missing: {list}', {
                            list: root.problem
                        })
                    }
                }
            }
        }
        Item {
            visible: root.blocked
            width: 1
            height: Metrics.space5
        }
        Row {
            spacing: Metrics.space3
            HubActionButton {
                id: guideButton
                objectName: 'game-hub-guide'
                visible: root.blocked
                primary: true
                zoom: root.zoom
                icon: root.icon('updates/open-in-new')
                text: root.t('How to fix')
                padButton: root.padConnected ? 'a' : ''
                padFamily: root.padFamily
                onClicked: root.guideRequested()
                HubFocusRing { shown: root.focusedItem === guideButton }
            }
            HubActionButton {
                id: playButton
                objectName: 'game-hub-play'
                primary: !root.blocked
                zoom: root.zoom
                icon: root.storeShown ? root.icon('activity/download') : root.icon('media/play-arrow')
                text: root.storeShown ? root.installLabel : root.blocked ? root.t('Play anyway') : root.t('Play game')
                padButton: root.padConnected && !root.blocked ? 'a' : ''
                padFamily: root.padFamily
                onClicked: root.launchRequested(root.shown)
                HubFocusRing { shown: root.focusedItem === playButton }
            }
            HubActionButton {
                id: clipsButton
                visible: !root.storeShown
                zoom: root.zoom
                icon: root.icon('tools/movie')
                text: root.t('Clips')
                count: root.shown && root.shown.clips > 0 ? String(root.shown.clips) : ''
                onClicked: root.clipsRequested(root.shown ? root.shown.title : '')
                HubFocusRing { shown: root.focusedItem === clipsButton }
            }
        }
    }

    // ---- its newest clips, with their heading ----
    Column {
        objectName: 'game-hub-clips'
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        spacing: Metrics.space3
        visible: root.clips.length > 0
        PentadText {
            solid: true
            font.pixelSize: Metrics.textSection + Metrics.space1 / 2
            color: Qt.alpha(Theme.tokens.textStrong, 0.68)
            text: root.t('Latest clips')
        }
        Row {
            spacing: Metrics.space5 - Metrics.space1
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
                    width: root.squares ? 400 : 360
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
                        fill: Theme.tokens.layerWell
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: thumb.status !== Image.Ready
                            source: root.icon('tools/movie')
                            pixelSize: Metrics.space6
                            rasterScale: root.zoom
                            color: Theme.tokens.textFaint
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
                                GradientStop { position: 0.45; color: Qt.alpha(Theme.tokens.scrim, 0.55) }
                                GradientStop { position: 1; color: Qt.alpha(Theme.tokens.scrim, 0.85) }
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
                                color: Theme.tokens.onGlass
                                text: Library.clipWhen(root.services.i18n, clip.modelData.modified, Date.now())
                            }
                            PentadText {
                                width: parent.width
                                solid: true
                                elide: Text.ElideRight
                                font.pixelSize: Metrics.textBody
                                color: Qt.alpha(Theme.tokens.onGlass, 0.72)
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
                            color: Theme.tokens.glass
                            HubCentredText {
                                id: length
                                anchors.fill: parent
                                byInk: true
                                font.pixelSize: Metrics.textBody
                                font.weight: Font.Medium
                                font.features: { 'tnum': 1 }
                                color: Theme.tokens.onGlass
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
