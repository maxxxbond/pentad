pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Window titles can be identical. Keep output and workspace visible on every choice, not
// only the highlighted row, including narrow outputs without the adjacent preview pane.
Column {
    id: label
    required property string title
    required property string location
    property bool selected: false
    PentadText {
        width: label.width
        text: label.title; font.weight: label.selected ? Font.Medium : Font.Normal
        color: Theme.tokens.text
        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
    }
    PentadText {
        width: label.width
        text: label.location; role: 'caption'; color: Theme.tokens.textMuted
        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
    }
}
