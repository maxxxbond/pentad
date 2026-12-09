import QtQuick
import qs.components
import qs.theme

// Small pictures for picture cards (SettingsOptionCards): a screen-like well with the choice drawn
// in it from tone blocks, so the picture follows the theme. `art` names the picture.
Item {
    id: root
    property string art: ""
    property bool selected: false
    readonly property color ink: selected ? Theme.tokens.text : Theme.tokens.textMuted
    readonly property color block: selected ? Theme.tokens.layerHover : Theme.tokens.layerTrack
    readonly property color window: Theme.tokens.surfaceOverlay
    readonly property real pad: Metrics.space2

    // The screen.
    Rectangle {
        id: screen
        anchors.fill: parent
        radius: Metrics.radiusSmall
        color: Theme.tokens.surface
    }

    // Windows: side by side, or over each other.
    Repeater {
        model: root.art === "windows-tile" ? 2 : 0
        delegate: Rectangle {
            required property int index
            x: root.pad + index * (width + root.pad / 2)
            y: root.pad
            width: (root.width - 2.5 * root.pad) / 2
            height: root.height - 2 * root.pad
            radius: Metrics.radiusTag
            color: root.window
        }
    }
    Repeater {
        model: root.art === "windows-float" ? 2 : 0
        delegate: Rectangle {
            required property int index
            x: root.pad + index * root.width * 0.28
            y: root.pad + index * root.height * 0.22
            width: root.width * 0.52
            height: root.height * 0.56
            radius: Metrics.radiusTag
            // The one in front has the window tone, the one behind sits back.
            color: index ? root.window : Theme.tokens.surfaceRaised
        }
    }

    // Notifications in the corner of the screen: an icon disc and text lines in a card.
    Rectangle {
        id: notice
        readonly property bool line: root.art === "notice-line"
        readonly property bool large: root.art === "notice-bold"
        readonly property real lineHeight: Metrics.space1 - 1
        visible: root.art.indexOf("notice-") === 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        width: parent.width * (line ? 0.62 : large ? 0.7 : 0.6)
        height: line ? Metrics.space3 : large ? parent.height - 2 * root.pad : parent.height * 0.55
        radius: line ? height / 2 : Metrics.radiusTag
        color: Theme.tokens.surfaceOverlay
        Rectangle {
            id: noticeIcon
            x: notice.line ? Metrics.space1 / 2 : Metrics.space1
            y: notice.line ? (notice.height - height) / 2 : Metrics.space1
            width: notice.line ? Metrics.space2 : Metrics.space3
            height: width
            radius: width / 2
            color: root.block
        }
        Column {
            x: noticeIcon.x + noticeIcon.width + Metrics.space1
            y: notice.line ? (notice.height - height) / 2 : noticeIcon.y + (root.art === "notice-source" ? 0 : Metrics.space1 / 2)
            width: notice.width - x - Metrics.space1
            spacing: notice.lineHeight
            Rectangle {
                visible: root.art === "notice-source"
                width: parent.width * 0.35
                height: notice.lineHeight / 2 + 1
                radius: height / 2
                color: Theme.tokens.textMuted
            }
            Rectangle {
                width: parent.width * 0.8
                height: notice.large ? Metrics.space1 : notice.lineHeight
                radius: height / 2
                color: root.ink
            }
            Rectangle {
                visible: !notice.line
                width: parent.width * 0.6
                height: notice.lineHeight
                radius: height / 2
                color: root.block
            }
            Rectangle {
                visible: notice.large
                width: parent.width * 0.7
                height: notice.lineHeight
                radius: height / 2
                color: root.block
            }
        }
    }

    // The bar clock, drawn with real text.
    Column {
        visible: root.art === "clock-stacked" || root.art === "clock-emphasis"
        anchors.centerIn: parent
        spacing: 0
        PentadText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "14:26"
            textFormat: Text.PlainText
            role: root.art === "clock-emphasis" ? "title" : "body"
            font.weight: Font.Medium
            color: root.ink
        }
        PentadText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.locale().toString(new Date(2026, 11, 9), "ddd d")
            textFormat: Text.PlainText
            role: "caption"
            color: Theme.tokens.textMuted
        }
    }
    PentadText {
        visible: root.art === "clock-inline"
        anchors.centerIn: parent
        text: "14:26  " + Qt.locale().toString(new Date(2026, 11, 9), "ddd d")
        textFormat: Text.PlainText
        role: "body"
        font.weight: Font.Medium
        color: root.ink
    }
}
