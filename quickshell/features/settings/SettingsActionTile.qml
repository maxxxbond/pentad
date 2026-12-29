import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// One action drawn as a tile, like the switch tiles beside it (SettingsToggleTile.qml): its icon in
// a round well, its name under it and an optional quiet line. It runs `clicked` and keeps no state;
// `pending` shows the work in progress in the well.
AbstractButton {
    id: tile
    property string label: ""
    property string caption: ""
    property url iconSource
    property bool pending: false
    implicitHeight: Metrics.settingsTileHeight
    padding: Metrics.space3
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.description: caption
    Accessible.onPressAction: if (enabled) clicked()

    background: ContinuousSurface {
        fill: Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.text,
            tile.down ? Metrics.statePressed : tile.hovered && tile.enabled ? Metrics.stateHover : 0))
        edge: tile.visualFocus ? Theme.tokens.text : "transparent"
        edgeWidth: Metrics.focusRing
        extent: well.width / 2 + tile.padding
    }
    contentItem: Item {
        opacity: tile.enabled ? 1 : 0.5
        Rectangle {
            id: well
            width: Metrics.controlSmall + Metrics.space1
            height: width
            radius: width / 2
            color: Qt.alpha(Theme.tokens.text, Metrics.stateSelected)
            PentadIcon {
                anchors.centerIn: parent
                visible: !tile.pending
                source: tile.iconSource
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.text
            }
            PentadActionFeedback {
                anchors.centerIn: parent
                visible: tile.pending
                width: Metrics.panelIcon
                height: width
                phase: "pending"
            }
        }
        Column {
            x: 0
            y: parent.height - height
            width: parent.width
            PentadText {
                width: parent.width
                text: tile.label
                textFormat: Text.PlainText
                color: Theme.tokens.text
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadText {
                width: parent.width
                visible: tile.caption !== ""
                text: tile.caption
                textFormat: Text.PlainText
                role: "caption"
                color: Theme.tokens.textMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
    }
    HoverHandler { cursorShape: tile.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
}
