pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/game-library.mjs" as Library

// The game hub's "Replays" tab: clips, recordings and screenshots of the clips folder (the newest
// 48), by game; a clip opens in the player and editor (ClipEditor.qml), a screenshot in the picture
// viewer (PictureViewer.qml), both here in the hub and both worked by the gamepad too.
HubTab {
    id: root
    // The folder of one game ('' for all), from the chips or the library's Clips button.
    property string game: ''
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var games: Library.captureGames(capture.captures)
    readonly property var shownCaptures: Library.capturesOf(capture.captures, game)
    // One tile per clip: its trimmed, vertical, 10 MB and GIF versions fold into it (Rules.groupVersions).
    readonly property var gameGroups: Rules.groupVersions(shownCaptures)
    // What game adapters caught ('3 kills', 'Ace'): a tag on the tile and a second row of chips that
    // keeps the clips with one of them ('' for all).
    property string tag: ''
    readonly property var moments: capture.moments || ({})
    readonly property var tags: Library.captureTags(gameGroups, moments)
    readonly property string shownTag: tags.some(item => item.tag === tag) ? tag : ''
    readonly property var shownGroups: Library.groupsTagged(gameGroups, moments, shownTag)
    // The versions of the open clip, for the editor's switcher.
    readonly property var editingVersions: editingPath ? Rules.versionsOf(capture.captures, editingPath) : []
    readonly property string editingPath: capture.editing
    readonly property var editingCapture: editingPath ? (capture.captures.find(item => item.path === editingPath) || {
            path: editingPath,
            kind: Rules.captureKind(editingPath) || 'clip',
            modified: 0,
            bytes: 0
        }) : null
    readonly property int columns: Math.max(2, Math.floor((width + Metrics.space4) / (300 + Metrics.space4)))
    readonly property var chipItems: {
        const list = [];
        for (let index = 0; index < chips.count; index++)
            list.push(chips.itemAt(index));
        return [allChip].concat(list.filter(Boolean));
    }
    readonly property var tagItems: {
        const list = [];
        for (let index = 0; index < tagChips.count; index++)
            list.push(tagChips.itemAt(index));
        return list.filter(Boolean);
    }
    readonly property var tileItems: {
        const list = [];
        for (let index = 0; index < tiles.count; index++)
            list.push(tiles.itemAt(index));
        return list.filter(Boolean);
    }

    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function kindLabel(kind) {
        return kind === 'recording' ? t('Recording') : kind === 'screenshot' ? t('Screenshot') : kind === 'gif' ? t('GIF') : t('Clip');
    }
    // What a file made from a clip in the hub is (Rules.madeAs), for the mark on its tile.
    function madeLabel(path) {
        const made = Rules.madeAs(path);
        return made === 'vertical' ? t('Vertical') : made === 'share' ? t('10 MB') : made === 'trim' ? t('Trimmed') : made === 'gif' ? t('GIF') : '';
    }
    function plural(count, one, other) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, { count: count }) : (count === 1 ? one : other).replace('{count}', count);
    }
    // Moves a capture to the trash; the clip stays open on another of its versions when it has one.
    function trashCapture(path) {
        const others = Rules.versionsOf(capture.captures, path).filter(item => item.path !== path);
        if (editingPath === path && others.length)
            capture.editing = others[0].path;
        capture.trashCapture(path);
    }
    function whenLabel(modified) {
        if (!(modified > 0))
            return '';
        const date = new Date(modified);
        const today = Library.dayOf(new Date());
        return Library.dayOf(date) === today ? Qt.formatTime(date, 'hh:mm') : date.toLocaleDateString(services.i18n ? services.i18n.locale : Qt.locale(), 'd MMM') + ' ' + Qt.formatTime(date, 'hh:mm');
    }
    readonly property bool viewingPicture: !!editingCapture && Rules.isPicture(editingCapture.kind)
    readonly property var viewer: viewerLoader.item
    function openCapture(item) {
        capture.watchCapture(item.path, '');
    }
    // Back to the list, on the tile of the clip or picture that was open.
    function closeViewer() {
        const path = editingPath;
        capture.closeEditor();
        Qt.callLater(() => {
            const key = Rules.versionKey(path);
            const tile = tileItems.find(item => item.capture && (item.capture.path === path || item.capture.kind !== 'screenshot' && Rules.versionKey(item.capture.path) === key));
            if (tile)
                root.focusOn(tile);
        });
    }
    // Shows one game's captures, if it has any.
    function showGame(title) {
        const wanted = Library.normalTitle(title);
        const found = games.find(entry => Library.normalTitle(entry.game) === wanted);
        game = found ? found.game : '';
    }

    rows: editingPath ? (viewer && viewer.rows ? viewer.rows : []) : [chipItems].concat(tagItems.length ? [tagItems] : []).concat([[reelButton, folderButton]]).concat(Library.gridRows(tileItems.length, columns).map((length, row) => tileItems.slice(row * columns, row * columns + length)))
    focusRow: 2
    backHandler: function () {
        if (!root.editingPath)
            return false;
        root.closeViewer();
        return true;
    }
    // X plays or pauses a clip from anywhere in the editor, and copies a picture.
    onSecondary: {
        if (!viewer)
            return;
        if (viewingPicture)
            viewer.copyPicture();
        else
            viewer.togglePlay();
    }
    // A clip's player keys (ClipEditor.handleKey), whichever stop the focus is on.
    keyHandler: function (event) {
        return !!viewer && !viewingPicture && typeof viewer.handleKey === 'function' && viewer.handleKey(event) === true;
    }
    secondaryHint: !viewer ? '' : viewingPicture ? 'copy' : viewer.player && viewer.player.playing ? 'pause' : 'play'
    onFocusedItemChanged: if (focusedItem && focusedItem.capture)
        grid.reveal(focusedItem)
    onGameChanged: grid.contentY = 0
    onShownTagChanged: grid.contentY = 0

    // ---- the list ----
    Item {
        anchors.fill: parent
        visible: !root.editingPath
        Flow {
            id: filters
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space4
            spacing: Metrics.space2
            PentadChip {
                id: allChip
                text: root.t('All')
                checked: root.game === ''
                count: root.capture.captures.length
                onToggled: root.game = ''
                HubFocusRing { shown: root.focusedItem === allChip }
            }
            Repeater {
                id: chips
                model: root.games
                delegate: PentadChip {
                    id: chip
                    required property var modelData
                    text: modelData.game
                    checked: root.game === modelData.game
                    count: modelData.count
                    onToggled: root.game = chip.modelData.game
                    HubFocusRing { shown: root.focusedItem === chip }
                }
            }
        }
        // The moments caught in these clips, most common first.
        Row {
            id: tagRow
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space4
            anchors.top: filters.bottom
            anchors.topMargin: visible ? Metrics.space2 : 0
            height: visible ? Metrics.controlSmall + 2 * Metrics.space1 : 0
            visible: root.tags.length > 0
            spacing: Metrics.space2
            PentadIcon {
                rasterScale: root.zoom
                anchors.verticalCenter: parent.verticalCenter
                source: root.icon('activity/trophy')
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.textMuted
            }
            Repeater {
                id: tagChips
                model: root.tags
                delegate: PentadChip {
                    id: tagChip
                    required property var modelData
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    text: modelData.tag
                    checked: root.shownTag === modelData.tag
                    count: modelData.count
                    onToggled: root.tag = root.shownTag === tagChip.modelData.tag ? '' : tagChip.modelData.tag
                    HubFocusRing { shown: root.focusedItem === tagChip }
                }
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: Metrics.space2
            PentadButton {
                iconRasterScale: root.zoom
                id: reelButton
                visible: !!root.services.gameHub
                leadingIcon: root.icon('activity/movie-edit')
                text: root.services.gameHub && root.services.gameHub.reelState === 'working' ? root.t('Making highlights') : root.services.gameHub && root.services.gameHub.reelState === 'few' ? root.t('Not enough clips today') : root.t('Highlights of the day')
                enabled: !!root.services.gameHub && root.services.gameHub.reelState !== 'working'
                onClicked: root.services.gameHub.makeReel()
                HubFocusRing { shown: root.focusedItem === reelButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: folderButton
                leadingIcon: root.icon('tools/folder-open')
                text: root.t('Open folder')
                enabled: root.capture.directory !== ''
                onClicked: {
                    root.capture.showFolder();
                    root.closeRequested();
                }
                HubFocusRing { shown: root.focusedItem === folderButton }
            }
        }
        PentadText {
            anchors.top: tagRow.bottom
            anchors.topMargin: Metrics.space6
            visible: root.shownCaptures.length === 0
            width: parent.width
            role: 'section'
            color: Theme.tokens.textMuted
            text: root.t('Clips, recordings and screenshots appear here.')
        }
        Flickable {
            id: grid
            anchors.top: tagRow.bottom
            anchors.topMargin: Metrics.space5
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            contentHeight: tileFlow.height + 2 * Metrics.space2
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            function reveal(item) {
                const top = item.y + Metrics.space2;
                if (top - Metrics.space2 < contentY)
                    contentY = Math.max(0, top - Metrics.space2);
                else if (top + item.height + Metrics.space2 > contentY + height)
                    contentY = Math.min(Math.max(0, contentHeight - height), top + item.height + Metrics.space2 - height);
            }
            Behavior on contentY {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
            }
            Flow {
                id: tileFlow
                x: Metrics.space2
                y: Metrics.space2
                width: grid.width - 2 * Metrics.space2
                spacing: Metrics.space4
                readonly property real tileWidth: Math.floor((width - (root.columns - 1) * spacing) / root.columns)
                Repeater {
                    id: tiles
                    model: root.shownGroups
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property var capture: modelData.lead
                        readonly property int versionCount: modelData.versions.length
                        readonly property string tag: Library.tagOf(modelData, root.moments)
                        signal clicked
                        width: tileFlow.tileWidth
                        height: picture.height + Metrics.space2 + label.height
                        onClicked: root.openCapture(tile.capture)
                        Accessible.role: Accessible.Button
                        Accessible.name: root.kindLabel(tile.capture.kind) + ' ' + root.whenLabel(tile.capture.modified) + (tile.tag ? ', ' + tile.tag : '') + (tile.versionCount > 1 ? ', ' + root.plural(tile.versionCount, '{count} version', '{count} versions') : '')
                        ContinuousSurface {
                            rasterScale: root.zoom
                            id: picture
                            width: parent.width
                            height: Math.round(width * 9 / 16)
                            extent: Metrics.radiusMedium
                            fill: Theme.tokens.layerWell
                            PentadIcon {
                                rasterScale: root.zoom
                                anchors.centerIn: parent
                                visible: thumb.status !== Image.Ready
                                source: root.icon(Rules.isPicture(tile.capture.kind) ? 'tools/image' : 'tools/movie')
                                pixelSize: Metrics.statusIcon
                                color: Theme.tokens.textFaint
                            }
                            Image {
                                id: thumb
                                anchors.fill: parent
                                source: root.capture.thumbnailFor(tile.capture)
                                sourceSize.width: Math.ceil(tileFlow.tileWidth * 2)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                            }
                            // A file made from a clip here: Vertical, 10 MB, Trimmed or GIF.
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: Metrics.space2
                                visible: madeText.text !== ''
                                width: madeText.implicitWidth + 2 * Metrics.space3
                                height: Metrics.controlSmall
                                radius: height / 2
                                color: Theme.tokens.glass
                                PentadText {
                                    id: madeText
                                    anchors.centerIn: parent
                                    role: 'caption'
                                    solid: true
                                    color: Theme.tokens.onGlass
                                    text: root.madeLabel(tile.capture.path)
                                    wrapMode: Text.NoWrap
                                }
                            }
                            // What a game adapter caught in it.
                            Rectangle {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: Metrics.space2
                                visible: tile.tag !== ''
                                width: Math.min(tagText.implicitWidth + Metrics.panelIcon + Metrics.space1 + 2 * Metrics.space3, parent.width / 2)
                                height: Metrics.controlSmall
                                radius: height / 2
                                color: Theme.tokens.glass
                                PentadIcon {
                                    id: tagIcon
                                    rasterScale: root.zoom
                                    anchors.left: parent.left
                                    anchors.leftMargin: Metrics.space3 - 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: root.icon('activity/trophy')
                                    pixelSize: Metrics.panelIcon
                                    color: Theme.tokens.onGlass
                                }
                                PentadText {
                                    id: tagText
                                    anchors.left: tagIcon.right
                                    anchors.leftMargin: Metrics.space1
                                    anchors.right: parent.right
                                    anchors.rightMargin: Metrics.space3
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: 'caption'
                                    solid: true
                                    color: Theme.tokens.onGlass
                                    text: tile.tag
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                            }
                            // How many versions were made of this clip.
                            Rectangle {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                anchors.margins: Metrics.space2
                                visible: tile.versionCount > 1
                                width: versionText.implicitWidth + 2 * Metrics.space3
                                height: Metrics.controlSmall
                                radius: height / 2
                                color: Theme.tokens.glass
                                PentadText {
                                    id: versionText
                                    anchors.centerIn: parent
                                    role: 'caption'
                                    solid: true
                                    color: Theme.tokens.onGlass
                                    text: root.plural(tile.versionCount, '{count} version', '{count} versions')
                                    wrapMode: Text.NoWrap
                                }
                            }
                            // What a press does.
                            Rectangle {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: Metrics.space2
                                width: Metrics.controlSmall
                                height: width
                                radius: width / 2
                                color: Theme.tokens.glass
                                PentadIcon {
                                    rasterScale: root.zoom
                                    anchors.centerIn: parent
                                    source: root.icon(Rules.isPicture(tile.capture.kind) ? 'controls/open-in-full' : 'media/play-arrow')
                                    pixelSize: Metrics.panelIcon
                                    color: Theme.tokens.onGlass
                                }
                            }
                        }
                        HubFocusRing {
                            lift: true
                            shown: root.focusedItem === tile
                        }
                        PentadText {
                            id: label
                            anchors.top: picture.bottom
                            anchors.topMargin: Metrics.space2
                            width: parent.width
                            role: 'body'
                            solid: true
                            color: Theme.tokens.textMuted
                            text: (tile.capture.game ? tile.capture.game : root.kindLabel(tile.capture.kind)) + '  ·  ' + root.whenLabel(tile.capture.modified)
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                        MouseArea {
                            anchors.fill: picture
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.focusOn(tile)
                            onClicked: tile.clicked()
                        }
                    }
                }
            }
        }
    }

    // ---- a clip or a picture ----
    Loader {
        id: viewerLoader
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 960)
        active: !!root.editingPath
        visible: active
        sourceComponent: root.viewingPicture ? pictureViewer : clipEditor
        // The first stop once its rows exist: the picture, or the clip (playing) or its first handle.
        onLoaded: Qt.callLater(() => {
            if (item && item.firstStop)
                root.focusOn(item.firstStop);
        })
    }
    Component {
        id: clipEditor
        ClipEditor {
            services: root.services
            zoom: root.zoom
            capture: root.editingCapture
            presented: root.presented
            versions: root.editingVersions
            versionLabel: path => root.madeLabel(path) || (Rules.captureKind(path) === 'gif' ? root.t('GIF') : root.t('Original'))
            autoplay: root.capture.editingPlays
            playFrom: root.capture.editingFrom || 0
            focusedItem: root.focusedItem
            onBackRequested: root.closeViewer()
            onVersionRequested: path => root.capture.watchCapture(path, root.capture.editingReturn)
            onDeleteRequested: path => root.trashCapture(path)
            // The hub stays open while the video is made (ClipEditor lists it); a ready one plays here.
            onWatchRequested: path => root.capture.watchCapture(path, root.capture.editingReturn)
            onFolderRequested: path => {
                root.capture.revealCapture(path);
                root.closeRequested();
            }
        }
    }
    Component {
        id: pictureViewer
        PictureViewer {
            services: root.services
            zoom: root.zoom
            capture: root.editingCapture
            captures: root.shownCaptures
            focusedItem: root.focusedItem
            onBackRequested: root.closeViewer()
            onMoveRequested: path => root.capture.editing = path
            onDeleteRequested: path => root.trashCapture(path)
            onCloseRequested: root.closeRequested()
        }
    }
}
