pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library
import "../../logic/instant-replay.mjs" as Rules

// The game hub's "Games" tab, a console shelf: one row of covers along the top, the focused one a
// size larger; under it the focused game's name, its numbers, Play and Clips, and its newest clips.
// The hub (GameHubView.qml) spreads the focused game's picture over the whole screen behind it
// (`shown`). Games come from Steam, Heroic and Lutris (tools/pentad_sources.py games) and the
// desktop entries that are games; hours from the play-time record (services/GameHub.qml). A game
// with no art gets a cover made from its name (Library.coverTitle) in the theme's accent.
HubTab {
    id: root
    property var library: []
    property var featured: null
    signal launchRequested(var game)
    signal clipsRequested(string game)
    signal closeRequested

    readonly property var capture: services.instantReplay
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
    // The clip the actions under the clips work on: the one the focus was on last, else the newest.
    property var pickedClip: null
    readonly property var actionClip: pickedClip && clips.some(item => item.path === pickedClip.path) ? pickedClip : clips.length ? clips[0] : null
    property string copiedPath: ''
    // Plays the clip right here, in the hub's player on Replays (B comes back).
    function watch(item) {
        if (item) capture.watchCapture(item.path, 'games');
    }
    function copy(item) {
        if (item && capture.copyCapture(item.path)) copiedPath = item.path;
    }
    // An export of the clip as a job ('share': at most 10 MB for a chat; 'verticalWhole': 9:16 with the
    // whole picture over a blurred copy); the hub stays open and its button shows how far it is.
    function exportClip(kind, item) {
        const job = Rules.exportJob(kind, item, null, 0);
        if (!job || !services.jobs) return;
        job.label = t(job.label);
        services.jobs.start(job);
    }
    // `busy` while that export of the picked clip is being made (the island shows how far), else `idle`.
    function exportText(kind, busy, idle) {
        const jobs = services.jobs;
        return jobs && actionClip && Rules.activeExport(jobs.jobs, actionClip.path, kind, jobs.progress) ? busy : idle;
    }
    function showInFolder(item) {
        if (!item) return;
        capture.openCapture(String(item.path).replace(/\/[^/]*$/, ''));
        closeRequested();
    }
    function clipLength(item) {
        const seconds = capture && capture.durations ? capture.durations[item.path] : 0;
        if (!(seconds > 0))
            return '';
        const whole = Math.round(seconds);
        return Math.floor(whole / 60) + ':' + String(whole % 60).padStart(2, '0');
    }

    rows: [tiles, [playButton, clipsButton], clipTiles, clipActions.visible ? clipActions.buttons : []]
    focusRow: 0
    onFocusedItemChanged: {
        if (focusedItem && focusedItem.clip)
            pickedClip = focusedItem.clip;
        if (focusedItem && focusedItem.game) {
            picked = focusedItem.game;
            shelf.reveal(focusedItem);
        }
    }
    onLibraryChanged: if (picked && !library.some(game => game.id === picked.id))
        picked = null
    onSecondary: if (root.shown)
        root.clipsRequested(root.shown.title)

    // ---- the shelf ----
    Flickable {
        id: shelf
        objectName: 'game-hub-shelf'
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: bigHeight + 2 * Metrics.space2
        readonly property int smallWidth: 132
        readonly property int smallHeight: 176
        readonly property int bigWidth: 168
        readonly property int bigHeight: 224
        contentWidth: coverRow.width + 2 * Metrics.space2
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // Scrolls the focused cover into view.
        function reveal(item) {
            const left = item.x + Metrics.space2;
            const right = left + shelf.bigWidth;
            if (left - Metrics.space2 < contentX)
                contentX = Math.max(0, left - Metrics.space2);
            else if (right + Metrics.space2 > contentX + width)
                contentX = Math.min(Math.max(0, contentWidth - width), right + Metrics.space2 - width);
        }
        Behavior on contentX {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
        Row {
            id: coverRow
            x: Metrics.space2
            y: Metrics.space2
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
                    signal clicked
                    // The focused cover is the large one; while the focus is on the row the others step back.
                    opacity: focused || root.focusRow !== 0 ? 1 : 0.7
                    Behavior on opacity {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    width: focused ? shelf.bigWidth : shelf.smallWidth
                    height: focused ? shelf.bigHeight : shelf.smallHeight
                    // The covers stand on one line.
                    y: shelf.bigHeight - height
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
                        id: face
                        anchors.fill: parent
                        extent: Metrics.radiusMedium
                        fill: Theme.tokens.surfaceRaised
                        // A made cover: a glow of the accent, the game's icon and its name.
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
                            spacing: Metrics.space3
                            visible: picture.status !== Image.Ready
                            PentadIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                source: tile.game.icon ? tile.game.icon : tile.game.iconName ? 'image://icon/' + tile.game.iconName : root.icon('activity/sports-esports')
                                symbolic: !tile.game.icon && !tile.game.iconName
                                pixelSize: Metrics.textHero
                                color: Theme.tokens.textStrong
                            }
                            PentadText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: 'body'
                                solid: true
                                font.weight: Font.Bold
                                color: Theme.tokens.textStrong
                                text: tile.made.name
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                            PentadText {
                                width: parent.width
                                visible: text !== ''
                                horizontalAlignment: Text.AlignHCenter
                                role: 'caption'
                                solid: true
                                color: Theme.tokens.text
                                text: tile.made.detail
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        Image {
                            id: picture
                            anchors.fill: parent
                            source: tile.game.cover || tile.game.image || tile.game.hero
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.height: shelf.bigHeight * 2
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

    // ---- the focused game ----
    Column {
        id: details
        objectName: 'game-hub-details'
        anchors.top: shelf.bottom
        anchors.topMargin: Metrics.space6 * 2
        anchors.left: parent.left
        width: Math.min(parent.width, 880)
        spacing: Metrics.space3
        visible: !!root.shown
        PentadText {
            role: 'body'
            solid: true
            color: Theme.tokens.text
            text: root.shown ? root.storeName(root.shown) + (root.shown.today > 0 ? '  ·  ' + root.t('Played today') : '') : ''
        }
        PentadText {
            objectName: 'game-hub-title'
            width: parent.width
            solid: true
            font.pixelSize: Metrics.textHero * 1.5
            font.weight: Font.Bold
            font.letterSpacing: -Metrics.space1 / 2
            // Opaque: a translucent ink goes grey over the game's picture.
            color: Qt.alpha(Theme.tokens.textStrong, 1)
            text: root.shown ? root.shown.title : ''
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
        Item {
            width: 1
            height: Metrics.space3
        }
        // Its numbers: this week, all the time, clips.
        Row {
            spacing: Metrics.space6 + Metrics.space3
            Repeater {
                model: !root.shown ? [] : [
                    { value: root.shown.week >= 60 ? root.duration(root.shown.week) : '—', label: root.t('this week') },
                    { value: root.shown.total >= 60 ? root.duration(root.shown.total) : '—', label: root.t('in all') },
                    { value: String(root.shown.clips || 0), label: root.t('clips') }
                ]
                delegate: Column {
                    id: fact
                    required property var modelData
                    spacing: Metrics.space1
                    PentadText {
                        role: 'title'
                        solid: true
                        font.pixelSize: Metrics.textTitle + Metrics.space1
                        font.weight: Font.Bold
                        color: Qt.alpha(Theme.tokens.textStrong, 1)
                        text: fact.modelData.value
                    }
                    PentadText {
                        role: 'body'
                        solid: true
                        color: Theme.tokens.text
                        text: fact.modelData.label
                    }
                }
            }
        }
        Item {
            width: 1
            height: Metrics.space5
        }
        Row {
            spacing: Metrics.space3
            PentadButton {
                id: playButton
                objectName: 'game-hub-play'
                variant: 'primary'
                controlHeight: Metrics.controlLarge
                leadingIcon: root.icon('media/play-arrow')
                text: root.t('Play game')
                onClicked: root.launchRequested(root.shown)
                HubFocusRing { shown: root.focusedItem === playButton }
            }
            PentadButton {
                id: clipsButton
                controlHeight: Metrics.controlLarge
                leadingIcon: root.icon('tools/movie')
                text: root.t('Clips')
                onClicked: root.clipsRequested(root.shown ? root.shown.title : '')
                HubFocusRing { shown: root.focusedItem === clipsButton }
            }
        }
    }

    // ---- its newest clips ----
    Column {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        spacing: Metrics.space3
        visible: root.clips.length > 0
        PentadText {
            role: 'body'
            solid: true
            font.weight: Font.DemiBold
            color: Theme.tokens.text
            text: root.t('Latest clips from this game')
        }
        Row {
            spacing: Metrics.space4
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
                    width: 272
                    height: Math.round(width * 9 / 16)
                    onClicked: root.watch(clip.modelData)
                    Behavior on scale {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: root.t('Watch clip')
                    ContinuousSurface {
                        id: still
                        anchors.fill: parent
                        extent: Metrics.radiusMedium
                        fill: Theme.tokens.layerWell
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: thumb.status !== Image.Ready
                            source: root.icon('tools/movie')
                            pixelSize: Metrics.statusIcon
                            color: Theme.tokens.textFaint
                        }
                        Image {
                            id: thumb
                            anchors.fill: parent
                            source: root.capture.thumbnailFor(clip.modelData)
                            sourceSize.width: 544
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }
                        Rectangle {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Metrics.space2
                            visible: length.text !== ''
                            width: length.implicitWidth + 2 * Metrics.space2
                            height: length.implicitHeight + Metrics.space1
                            radius: height / 2
                            color: Theme.tokens.glass
                            PentadText {
                                id: length
                                anchors.centerIn: parent
                                role: 'caption'
                                solid: true
                                color: Theme.tokens.onGlass
                                font.features: { 'tnum': 1 }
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
        // What to do with the clip: watch it, edit it, share it.
        Row {
            id: clipActions
            objectName: 'game-hub-clip-actions'
            readonly property var buttons: [watchButton, editButton, copyButton, shareButton, verticalButton, folderButton]
            spacing: Metrics.space3
            visible: !!root.actionClip
            PentadButton {
                id: watchButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('media/play-arrow')
                text: root.t('Watch clip')
                onClicked: root.watch(root.actionClip)
                HubFocusRing { shown: root.focusedItem === watchButton }
            }
            PentadButton {
                id: editButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('controls/edit')
                text: root.t('Trim')
                onClicked: if (root.actionClip) root.capture.watchCapture(root.actionClip.path, 'games', true)
                HubFocusRing { shown: root.focusedItem === editButton }
            }
            PentadButton {
                id: copyButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('screenshot/content-copy')
                text: root.actionClip && root.copiedPath === root.actionClip.path ? root.t('Copied') : root.t('Copy')
                onClicked: root.copy(root.actionClip)
                HubFocusRing { shown: root.focusedItem === copyButton }
            }
            PentadButton {
                id: shareButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('notifications/send')
                text: root.exportText('share', root.t('Making a copy for chat'), root.t('10 MB for chat'))
                enabled: !!root.services.jobs
                onClicked: root.exportClip('share', root.actionClip)
                HubFocusRing { shown: root.focusedItem === shareButton }
            }
            PentadButton {
                id: verticalButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('tools/aspect-ratio')
                text: root.exportText('verticalWhole', root.t('Making vertical video'), root.t('Vertical video'))
                enabled: !!root.services.jobs
                onClicked: root.exportClip('verticalWhole', root.actionClip)
                HubFocusRing { shown: root.focusedItem === verticalButton }
            }
            PentadButton {
                id: folderButton
                controlHeight: Metrics.controlMedium
                leadingIcon: root.icon('tools/folder-open')
                text: root.t('Show in folder')
                onClicked: root.showInFolder(root.actionClip)
                HubFocusRing { shown: root.focusedItem === folderButton }
            }
        }
    }
}
