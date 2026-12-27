pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

AbstractButton {
    id: root
    required property string title
    property string subtitle: ''
    property string stamp: ''
    required property url glyph
    property bool expanded: false
    property bool expandable: true
    property string hint: ''
    property Component trailingControl: null
    property color ink: Theme.tokens.textMuted
    height: Metrics.controlLarge + Metrics.space2
    hoverEnabled: true
    padding: 0
    focusPolicy: Qt.StrongFocus
    Accessible.name: [title, subtitle, stamp].filter(Boolean).join(', ')
    Accessible.description: hint
    Accessible.expandable: expandable
    Accessible.expanded: expandable && expanded
    Keys.onReturnPressed: e => { if (!e.isAutoRepeat) clicked(); }
    Keys.onEnterPressed: e => { if (!e.isAutoRepeat) clicked(); }
    // Space and accessibility press are provided once by AbstractButton.
    PentadButtonCursor {}
    background: Rectangle {
        radius: Metrics.radiusMedium
        color: root.down ? Theme.tokens.layerPressed : root.visualFocus ? Theme.tokens.layerPressed
          : root.expanded ? Qt.alpha(Theme.tokens.accent, 0.075) : root.hovered ? Theme.tokens.layerHover : 'transparent'
    }
    contentItem: Item {
        Rectangle {
            x: Metrics.space2; width: 30; height: width; radius: Metrics.radiusMedium
            anchors.verticalCenter: parent.verticalCenter
            color: root.expanded ? Qt.alpha(Theme.tokens.accent, 0.14) : Theme.tokens.layerWell
            PentadIcon { anchors.centerIn: parent; pixelSize: Metrics.exposedIcon; source: root.glyph; color: root.expanded ? Theme.tokens.accent : root.ink }
        }
        Column {
            x: 49; width: Math.max(0, Math.min(stampBox.x, tail.active ? tail.x : stampBox.x) - x - Metrics.space2)
            anchors.verticalCenter: parent.verticalCenter; spacing: Metrics.space1 / 2
            PentadText { width: parent.width; text: root.title; font.weight: Font.DemiBold; wrapMode: Text.NoWrap; elide: Text.ElideRight }
            PentadText { width: parent.width; visible: !!text; text: root.subtitle; role: 'caption'; color: root.ink; wrapMode: Text.NoWrap; elide: Text.ElideRight }
        }
        Loader {
            id: tail; active: root.trailingControl !== null; sourceComponent: root.trailingControl
            anchors { right: parent.right; rightMargin: Metrics.space1; bottom: parent.bottom }
        }
        PentadText {
            id: stampBox
            anchors { right: parent.right; rightMargin: Metrics.space2; top: parent.top; topMargin: Metrics.space2 }
            text: root.stamp; font.pixelSize: Metrics.textCaption - 1; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap
        }
    }
    PentadToolTip {
        text: [root.title, root.subtitle].filter(Boolean).join(' · ')
        // A nested action labels itself; never stack the row hint over that hint.
        visible: root.hovered && root.width < 300 && !(tail.item?.hovered || tail.item?.visualFocus)
    }
}
