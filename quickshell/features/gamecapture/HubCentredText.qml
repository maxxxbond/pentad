import QtQuick
import qs.theme
import qs.components

// One line of text in the game hub set level by its ink, not by the font's line box: the box keeps
// room for descenders under the letters, so a box-centred label sits high in its capsule or disc.
// By default the middle of the capitals goes on the item's middle (a label in a capsule); `byInk`
// centres the text's own ink both ways instead (a single glyph in a disc, a number in a chip).
Item {
    id: line
    property alias text: words.text
    property alias color: words.color
    property alias font: words.font
    property bool byInk: false
    implicitWidth: byInk ? Math.ceil(own.tightBoundingRect.width) : words.implicitWidth
    implicitHeight: Math.ceil(capital.tightBoundingRect.height)

    TextMetrics {
        id: capital
        font: words.font
        text: 'H'
    }
    TextMetrics {
        id: own
        font: words.font
        text: words.text
    }
    PentadText {
        id: words
        wrapMode: Text.NoWrap
        readonly property rect ink: line.byInk ? own.tightBoundingRect : capital.tightBoundingRect
        x: line.byInk ? Math.round((line.width - ink.width) / 2 - ink.x) : 0
        y: Math.round((line.height - ink.height) / 2 - ink.y - baselineOffset)
    }
}
