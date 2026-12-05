pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library

// The game hub's "Games" tab: a banner for the game the focus is on, with Play and its clips, over
// one row of covers. Games come from Steam, Heroic and Lutris (tools/pentad_sources.py games) and
// the desktop entries that are games; hours from the play-time record (services/GameHub.qml).
HubTab {
    id: root
    property var library: []
    property var featured: null
    signal launchRequested(var game)
    signal clipsRequested(string game)

    // The game the banner shows: the focused cover's, kept while the focus is on the buttons.
    property var picked: null
    readonly property var shown: picked || featured
    readonly property var tiles: {
        const list = [];
        for (let index = 0; index < covers.count; index++)
            list.push(covers.itemAt(index));
        return list.filter(Boolean);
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

    rows: [[playButton, clipsButton], tiles]
    focusRow: 1
    onFocusedItemChanged: {
        if (focusedItem && focusedItem.game) {
            picked = focusedItem.game;
            shelf.reveal(focusedItem);
        }
    }
    onLibraryChanged: if (picked && !library.some(game => game.id === picked.id))
        picked = null
    onSecondary: if (root.shown)
        root.clipsRequested(root.shown.title)

    // ---- the banner ----
    ContinuousSurface {
        id: banner
        objectName: 'game-hub-banner'
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Math.max(220, parent.height - shelfBlock.height - Metrics.space6)
        extent: Metrics.radiusLarge
        fill: Theme.tokens.surfaceRaised
        Image {
            anchors.fill: parent
            source: root.shown ? (root.shown.hero || root.shown.image || root.shown.cover) : ''
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 1920
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.short }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(Theme.tokens.scrim, 0.85) }
                GradientStop { position: 0.6; color: Qt.alpha(Theme.tokens.scrim, 0.1) }
                GradientStop { position: 1; color: 'transparent' }
            }
        }
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Metrics.space6
            spacing: Metrics.space3
            visible: !!root.shown
            PentadText {
                role: 'body'
                solid: true
                color: Theme.tokens.text
                text: root.shown ? root.storeName(root.shown) + (root.shown.today > 0 ? '  ·  ' + root.t('Played today') : '') : ''
            }
            PentadText {
                objectName: 'game-hub-banner-title'
                width: parent.width
                role: 'display'
                solid: true
                font.weight: Font.Bold
                color: Theme.tokens.textStrong
                text: root.shown ? root.shown.title : ''
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadText {
                width: parent.width
                role: 'section'
                solid: true
                color: Theme.tokens.text
                text: !root.shown ? '' : [root.shown.week > 0 ? root.t('{time} this week', { time: root.duration(root.shown.week) }) : root.t('Not played this week'),
                    root.shown.clips > 0 ? root.t('{count} clips', { count: root.shown.clips }) : ''].filter(Boolean).join('  ·  ')
            }
            Item {
                width: 1
                height: Metrics.space2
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
    }

    // ---- the covers ----
    Column {
        id: shelfBlock
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Metrics.space3
        PentadText {
            role: 'section'
            solid: true
            color: Theme.tokens.textStrong
            text: root.library.length ? root.t('Library') + '  ' : root.t('No games found')
            PentadText {
                anchors.left: parent.right
                anchors.baseline: parent.baseline
                role: 'body'
                color: Theme.tokens.textMuted
                visible: root.library.length > 0
                text: root.t('{count} games', { count: root.library.length })
            }
        }
        Flickable {
            id: shelf
            width: parent.width
            height: tileHeight + Metrics.space2 * 2 + captionHeight
            readonly property int tileWidth: 168
            readonly property int tileHeight: 252
            readonly property int captionHeight: 40
            contentWidth: coverRow.width + 2 * Metrics.space2
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            // Scrolls the focused cover into view.
            function reveal(item) {
                const left = item.x + Metrics.space2;
                const right = left + item.width;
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
                spacing: Metrics.space4
                Repeater {
                    id: covers
                    model: root.library
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property var game: modelData
                        signal clicked
                        width: shelf.tileWidth
                        height: shelf.tileHeight + shelf.captionHeight
                        onClicked: root.launchRequested(tile.game)
                        Accessible.role: Accessible.Button
                        Accessible.name: tile.game.title
                        ContinuousSurface {
                            id: face
                            width: parent.width
                            height: shelf.tileHeight
                            extent: Metrics.radiusMedium
                            fill: Theme.tokens.layerWell
                            // A game without a tall cover shows its wide picture, or its icon and name.
                            Image {
                                id: picture
                                anchors.fill: parent
                                source: tile.game.cover || tile.game.image || tile.game.hero
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.height: shelf.tileHeight * 2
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
                                    color: Theme.tokens.textMuted
                                }
                                PentadText {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    role: 'body'
                                    color: Theme.tokens.text
                                    text: tile.game.title
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        HubFocusRing {
                            anchors.fill: face
                            cornerRadius: Metrics.radiusMedium
                            shown: root.focusedItem === tile
                        }
                        Column {
                            anchors.top: face.bottom
                            anchors.topMargin: Metrics.space2
                            width: parent.width
                            spacing: Metrics.space1
                            PentadText {
                                width: parent.width
                                role: 'body'
                                solid: true
                                color: root.focusedItem === tile ? Theme.tokens.textStrong : Theme.tokens.text
                                text: tile.game.title
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            PentadText {
                                width: parent.width
                                role: 'caption'
                                solid: true
                                color: Theme.tokens.textMuted
                                text: (tile.game.week > 0 ? root.duration(tile.game.week) + ' · ' : '') + root.storeName(tile.game)
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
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
    }
}
