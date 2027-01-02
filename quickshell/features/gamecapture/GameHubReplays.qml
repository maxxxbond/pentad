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
    readonly property bool compact: width < 720
    // The folder of one game ('' for all), from the chips or the library's Clips button.
    property string game: ''
    signal closeRequested

    readonly property var capture: services.instantReplay
    readonly property var games: Library.captureGames(capture.captures)
    readonly property var shownCaptures: Library.capturesOf(capture.captures, game)
    // One tile per clip: its trimmed, vertical, 10 MB and GIF versions fold into it (Rules.groupVersions).
    readonly property var gameGroups: Rules.groupVersions(shownCaptures)
    // What game adapters caught ('3 kills', 'Ace'): a caption on the tile and a second row of chips that
    // keeps the clips with one of them ('' for all).
    property string tag: ''
    readonly property var moments: capture.moments || ({})
    readonly property var tags: Library.captureTags(gameGroups, moments)
    readonly property string shownTag: tags.some(item => item.tag === tag) ? tag : ''
    readonly property var shownGroups: Library.groupsTagged(gameGroups, moments, shownTag)
    // Compute before moment filtering so an identity doesn't change when a tag hides a namesake.
    readonly property var cardNotes: Rules.replayLabelNotes(gameGroups.map(group => group.lead), root.cardLabel,
        clip => {
            const precise = root.whenLabel(clip.modified, true);
            const size = root.sizeLabel(clip);
            return [precise, size ? [precise, size].filter(Boolean).join('  ·  ') : ''];
        }, count => root.t('Capture {count}', { count: count }))
    // A sibling changes the selected path, not this group or its focusable delegates.
    readonly property string editingGroup: editingPath ? Rules.versionKey(editingPath) : ''
    readonly property var editingVersions: editingGroup ? Rules.versionsForKey(capture.captures, editingGroup) : []
    readonly property var versionNotes: Rules.replayLabelNotes(editingVersions, clip => root.versionName(clip.path),
        clip => {
            const size = root.sizeLabel(clip);
            const precise = root.whenLabel(clip.modified, true);
            return [size, precise, size && precise ? size + '  ·  ' + precise : ''];
        }, count => root.t('Version {count}', { count: count }))
    readonly property string editingPath: capture.editing
    readonly property var editingCapture: editingPath ? (capture.captures.find(item => item.path === editingPath) || {
            path: editingPath,
            kind: Rules.captureKind(editingPath) || 'clip',
            modified: 0,
            bytes: 0
        }) : null
    readonly property int columns: Math.max(2, Math.floor(compact
        ? (width - 2 * Metrics.space2 + Metrics.space4) / (180 + Metrics.space4)
        : (width + Metrics.space4) / (300 + Metrics.space4)))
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
    function whenLabel(modified, seconds = false) {
        if (!(modified > 0))
            return '';
        const date = new Date(modified);
        if (!Number.isFinite(date.getTime()))
            return '';
        const time = Qt.formatTime(date, seconds ? 'hh:mm:ss' : 'hh:mm');
        const today = Library.dayOf(new Date());
        return Library.dayOf(date) === today ? time : date.toLocaleDateString(services.i18n ? services.i18n.locale : Qt.locale(), 'd MMM') + ' ' + time;
    }
    function cardTitle(clip) {
        return clip.game || root.kindLabel(clip.kind);
    }
    function cardLabel(clip) {
        return [root.cardTitle(clip), root.whenLabel(clip.modified)].filter(Boolean).join('  ·  ');
    }
    function sizeLabel(clip) {
        // The replay size formatter rounds up to 1 MB; avoid showing that for smaller files.
        return clip.bytes >= 1000000 ? Rules.formatBytes(clip.bytes) : '';
    }
    function versionName(path) {
        return root.madeLabel(path) || (Rules.captureKind(path) === 'gif' ? root.t('GIF') : root.t('Original'));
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
            objectName: 'game-replay-filters'
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space4
            spacing: Metrics.space1
            PentadFilterChip {
                id: allChip
                width: Math.min(implicitWidth, filters.width)
                text: root.t('All')
                selected: root.game === ''
                count: root.capture.captures.length
                externalFocus: root.focusedItem === allChip
                onActivated: root.game = ''
            }
            Repeater {
                id: chips
                model: root.games
                delegate: PentadFilterChip {
                    id: chip
                    required property var modelData
                    width: Math.min(implicitWidth, filters.width)
                    text: modelData.game
                    selected: root.game === modelData.game
                    count: modelData.count
                    externalFocus: root.focusedItem === chip
                    onActivated: root.game = chip.modelData.game
                }
            }
        }
        // Independent, optional single moment filter. Flow wraps long translated tags instead of clipping them.
        Flow {
            id: tagRow
            objectName: 'game-replay-tags'
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space4
            anchors.top: filters.bottom
            anchors.topMargin: visible ? Metrics.space2 : 0
            height: visible ? implicitHeight : 0
            visible: root.tags.length > 0
            spacing: Metrics.space1
            Item {
                width: Metrics.panelIcon
                height: Metrics.controlSmall
                PentadIcon {
                    rasterScale: root.zoom
                    anchors.centerIn: parent
                    source: root.icon('activity/trophy')
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                }
            }
            Repeater {
                id: tagChips
                model: root.tags
                delegate: PentadFilterChip {
                    id: tagChip
                    required property var modelData
                    width: Math.min(implicitWidth, tagRow.width)
                    selectionMode: "singleOptional"
                    text: modelData.tag
                    selected: root.shownTag === modelData.tag
                    count: modelData.count
                    externalFocus: root.focusedItem === tagChip
                    onActivated: root.tag = root.shownTag === tagChip.modelData.tag ? '' : tagChip.modelData.tag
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
                objectName: 'game-replay-make-highlight'
                iconSource: root.compact ? root.icon('activity/movie-edit') : ''
                leadingIcon: root.icon('activity/movie-edit')
                text: root.services.gameHub && root.services.gameHub.reelState === 'working' ? root.t('Making highlights') : root.services.gameHub && root.services.gameHub.reelState === 'few' ? root.t('Not enough clips today') : root.t('Highlights of the day')
                width: root.compact ? controlHeight : implicitWidth
                requestedEnabled: !!root.services.gameHub && root.services.gameHub.reelState !== 'working'
                pending: root.compact && !!root.services.gameHub && root.services.gameHub.reelState === 'working'
                feedbackDescription: pending ? text : ''
                PentadToolTip {
                    anchorItem: reelButton
                    text: reelButton.text
                    visible: root.compact && (reelButton.hovered || reelButton.visualFocus)
                }
                onClicked: root.services.gameHub.makeReel()
                HubFocusRing { shown: root.focusedItem === reelButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: folderButton
                objectName: 'game-replay-open-folder'
                iconSource: root.compact ? root.icon('tools/folder-open') : ''
                leadingIcon: root.icon('tools/folder-open')
                text: root.t('Open folder')
                width: root.compact ? controlHeight : implicitWidth
                enabled: root.capture.directory !== ''
                PentadToolTip {
                    anchorItem: folderButton
                    text: folderButton.text
                    visible: root.compact && (folderButton.hovered || folderButton.visualFocus)
                }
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
            objectName: 'game-replay-grid'
            anchors.top: tagRow.bottom
            anchors.topMargin: root.compact ? Metrics.space2 : Metrics.space5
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
                        readonly property string identity: root.cardNotes[tile.capture.path] || ''
                        signal clicked
                        width: tileFlow.tileWidth
                        height: picture.height + Metrics.space2 + caption.implicitHeight
                        onClicked: root.openCapture(tile.capture)
                        Accessible.role: Accessible.Button
                        Accessible.name: [root.kindLabel(tile.capture.kind), tile.capture.game, tile.identity || root.whenLabel(tile.capture.modified),
                            root.madeLabel(tile.capture.path), tile.tag,
                            tile.versionCount > 1 ? root.plural(tile.versionCount, '{count} version', '{count} versions') : ''].filter(Boolean).join(', ')
                        Accessible.onPressAction: tile.clicked()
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
                                objectName: 'game-replay-thumbnail'
                                anchors.fill: parent
                                source: root.capture.thumbnailFor(tile.capture)
                                sourceSize.width: Math.ceil(tileFlow.tileWidth * 2)
                                fillMode: Image.PreserveAspectCrop
                                // Only the requested width is specified in sourceSize. Once ready,
                                // the implicit dimensions describe the decoded image; read them
                                // once instead of binding fillMode back to Qt's image geometry.
                                onStatusChanged: if (status === Image.Ready) Qt.callLater(updateFillMode)
                                function updateFillMode() {
                                    if (status === Image.Ready)
                                        fillMode = implicitHeight > implicitWidth ? Image.PreserveAspectFit : Image.PreserveAspectCrop;
                                }
                                asynchronous: true
                                cache: false
                            }
                            // A file made from a clip here: Vertical, 10 MB, Trimmed or GIF.
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: Metrics.space2
                                visible: madeText.text !== ''
                                width: Math.min(madeText.implicitWidth + 2 * Metrics.space3, Math.max(0, parent.width - 2 * Metrics.space2))
                                height: Metrics.controlSmall
                                radius: height / 2
                                color: Theme.tokens.glass
                                PentadText {
                                    id: madeText
                                    anchors.centerIn: parent
                                    width: Math.max(0, parent.width - 2 * Metrics.space3)
                                    role: 'caption'
                                    solid: true
                                    color: Theme.tokens.onGlass
                                    text: root.madeLabel(tile.capture.path)
                                    textFormat: Text.PlainText
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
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
                        Column {
                            id: caption
                            anchors.top: picture.bottom
                            anchors.topMargin: Metrics.space2
                            width: parent.width
                            spacing: Metrics.space1
                            PentadText {
                                width: parent.width
                                role: 'body'
                                solid: true
                                color: Theme.tokens.text
                                text: tile.identity !== '' ? root.cardTitle(tile.capture) : root.cardLabel(tile.capture)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                            PentadText {
                                objectName: 'game-replay-identity-detail'
                                visible: text !== ''
                                width: parent.width
                                role: 'caption'
                                solid: true
                                color: Theme.tokens.textMuted
                                text: tile.identity
                                textFormat: Text.PlainText
                                elide: Text.ElideLeft
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                            Item {
                                id: metadata
                                objectName: 'game-replay-tile-metadata'
                                visible: tile.tag !== '' || tile.versionCount > 1
                                width: parent.width
                                height: visible ? Math.max(moment.height, versions.height) : 0
                                // Secondary facts share the caption; neither covers the frame.
                                PentadText {
                                    id: moment
                                    visible: text !== ''
                                    width: Math.max(0, versions.visible ? versions.x - Metrics.space1 : parent.width)
                                    role: 'caption'
                                    color: Theme.tokens.textMuted
                                    text: tile.tag
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    id: versions
                                    visible: tile.versionCount > 1
                                    x: moment.visible ? parent.width - width : 0
                                    width: Math.min(implicitWidth, moment.visible ? parent.width / 2 : parent.width)
                                    role: 'caption'
                                    color: Theme.tokens.textMuted
                                    text: root.plural(tile.versionCount, '{count} version', '{count} versions')
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
                                }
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
            viewportHeight: root.height
            capture: root.editingCapture
            presented: root.presented
            versions: root.editingVersions
            versionLabel: path => root.versionName(path)
            versionClue: path => root.versionNotes[path] || ''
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
