import QtQuick
import QtQuick.Shapes
import qs.components
import qs.theme
import '../center'
import '../../logic/lyrics.mjs' as LyricsLogic
import '../../logic/center-panel.mjs' as CenterLogic
import '../../logic/continuous-corners.mjs' as CornerGeometry

// Karaoke under the island as a small notch: the song's item in the bar is a tab, and a card hangs
// from it with the line being sung and the next one, in the cover's colour (continuous-corners.mjs
// notchGeometry, the same outline as the centre's notch). The bar's colour around it is the island's
// overhang surface. With the pointer on it the card grows to hold the player.
Item {
    id: root
    required property var services
    required property var player
    property string consumerId: ''
    property var lines: []
    property int lineIndex: -1
    property int gap: 0
    property real position: 0
    property var text: function (source) { return source; }
    property var plural: function (count, one, other) { return (count === 1 ? one : other).replace("{count}", count); }
    // 0..1: how far the island has grown into karaoke, and how far the pointer's player has come in.
    property real progress: 1
    property real hover: 0
    // The card under the tab, as tall as the host makes it (the lines, or the player on hover).
    property real cardHeight: linesHeight
    readonly property real linesHeight: lyricColumn.implicitHeight + 2 * Metrics.space3
    readonly property real focusHeight: focusCard.implicitHeight
    readonly property real cardTop: CenterLogic.TAB_HEIGHT + CenterLogic.NOTCH_GAP
    readonly property color accent: focusCard.accent
    readonly property color tint: Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(accent, 0.24))
    readonly property var shape: CornerGeometry.notchGeometry(width, cardTop + cardHeight, Metrics.radiusBlock,
        tab.litX, tab.litWidth, CenterLogic.TAB_HEIGHT, CenterLogic.NOTCH_GAP)
    height: Math.max(0, (cardTop + cardHeight) * progress)
    opacity: Math.max(0, 2 * progress - 1)
    visible: opacity > 0
    clip: true
    Shape {
        width: root.width
        height: root.cardTop + root.cardHeight
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: 'transparent'
            fillGradient: LinearGradient {
                x1: 0; y1: root.cardTop
                x2: 0; y2: root.cardTop + root.cardHeight
                GradientStop { position: 0; color: root.tint }
                GradientStop { position: 1; color: Theme.tokens.surfaceRaised }
            }
            PathSvg { path: root.shape.path || 'M 0 0' }
        }
    }
    NotchTabs {
        id: tab
        width: root.width
        height: implicitHeight
        // The shape above draws the tab with the card; this only lays the item out.
        tabFill: 'transparent'
        enabled: false
        tabs: [{ key: 'music', kind: 'music', activity: null }]
        current: 'music'
        musicCover: focusCard.artworkSource
        musicTitle: root.player ? root.player.title || '' : ''
        text: root.text
        plural: root.plural
    }
    // The line being sung, and the next one smaller under it.
    Column {
        id: lyricColumn
        objectName: 'island-lyrics'
        x: Metrics.space4
        y: root.cardTop + Metrics.space3
        width: root.width - 2 * x
        spacing: Metrics.space1
        opacity: 1 - root.hover
        visible: opacity > 0
        transform: Translate { y: -4 * root.hover }
        KaraokeLine {
            objectName: 'island-karaoke-line'
            width: parent.width
            accent: root.accent
            fadeColor: root.tint
            text: root.gap > 0 ? '♪ ' + root.gap : root.lineIndex >= 0 && root.lineIndex < root.lines.length ? root.lines[root.lineIndex].text : ''
            progress: root.gap > 0 ? 0 : LyricsLogic.lyricProgress(root.lines, root.position, root.services.lyrics.offsetMs)
        }
        PentadText {
            width: parent.width
            visible: root.lineIndex + 1 < root.lines.length
            role: 'caption'
            color: Theme.tokens.textMuted
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.lineIndex + 1 < root.lines.length ? root.lines[root.lineIndex + 1].text : ''
        }
    }
    // The player, on the card's colour with no fill of its own.
    KaraokeFocusCard {
        id: focusCard
        objectName: 'island-focus-card'
        opacity: root.hover
        visible: opacity > 0
        scale: 0.97 + 0.03 * root.hover
        y: root.cardTop
        width: root.width
        height: implicitHeight
        extent: Metrics.radiusBlock
        fill: 'transparent'
        services: root.services
        player: root.player
        consumerId: root.consumerId
    }
}
