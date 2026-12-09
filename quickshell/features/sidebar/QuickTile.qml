import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// A tool or quick-action tile: press to open, or release a drag on it to send that input there.
// `tile` is { toolId, actionId?, options?, label, symbol }.
Button {
    id: control
    required property var sidebar
    required property var tile
    property bool stacked: false
    property string description: ''
    readonly property bool dropTarget: drop.containsDrag
    // While something is dragged over the drawer, every tile that takes it shows its rim.
    readonly property bool accepting: sidebar.tileAccepts(tile, sidebar.dragHover)
    // The ones that do not take it step back, so the eye lands on those that do.
    opacity: sidebar.dragHover.mime && !accepting ? Metrics.stateDisabled : 1
    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
    objectName: 'sidebar-tile-' + tile.toolId + (tile.actionId ? '-' + tile.actionId : '')
    hoverEnabled: true
    padding: 0
    // The Basic style adds 2 px on each side unless told otherwise.
    horizontalPadding: 0
    implicitHeight: stacked ? 72 : 48
    Accessible.name: tile.label
    Accessible.description: description
    scale: down ? 0.97 : dropTarget ? 1.03 : 1
    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
    onClicked: control.sidebar.openTile(control.tile)
    PentadHint {
        text: control.description || ""
        shown: control.hovered || control.visualFocus
        delay: control.hovered ? Metrics.tooltipDelay : 0
    }
    background: ContinuousSurface {
        // A light wash at rest, so a row of tiles reads as one group without four heavy slabs.
        fill: control.dropTarget ? Theme.tokens.surfaceOverlay
            : control.down ? Theme.tokens.layerPressed
            : control.visualFocus || control.hovered ? Theme.tokens.layerHover
            : control.stacked ? Theme.tokens.surfaceRaised : Theme.tokens.layerWash
        extent: Metrics.radiusCard
        Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
        DropOutline {
            anchors.fill: parent
            anchors.margins: Metrics.space1
            extent: Metrics.radiusCard - 4
            visible: control.accepting || control.dropTarget
            active: control.dropTarget
            strokeWidth: 1.5
            dashLength: 6
            gapLength: 5
        }
    }
    contentItem: Item {
        // The glyph's well: the same 32 px plate as the catalog rows, so a tool looks the same wherever it is.
        Rectangle {
            id: well
            visible: !control.stacked
            x: Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            width: 32; height: 32
            // Concentric with the tile: radius 14 - inset 8.
            radius: Metrics.radiusSmall
            color: control.dropTarget ? Qt.alpha(Theme.tokens.accent, Metrics.stateSelected) : Theme.tokens.layerWell
        }
        PentadIcon {
            id: icon
            x: control.stacked ? (parent.width - width) / 2 : well.x + (well.width - width) / 2
            y: control.stacked ? 12 : (parent.height - height) / 2
            source: Qt.resolvedUrl('../../assets/icons/material/' + control.tile.symbol + '-symbolic.svg')
            pixelSize: control.stacked ? 24 : Metrics.statusIcon
            color: control.dropTarget ? Theme.tokens.accent
                : control.hovered || control.visualFocus || !control.stacked ? Theme.tokens.textStrong : Theme.tokens.textMuted
            Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
        }
        PentadText {
            x: control.stacked ? 6 : well.x + well.width + Metrics.space2
            width: parent.width - x - (control.stacked ? 6 : Metrics.space3)
            y: control.stacked ? icon.y + icon.height + 8 : (parent.height - height) / 2
            text: control.tile.label
            role: control.stacked ? 'caption' : 'body'
            font.weight: Font.Medium
            horizontalAlignment: control.stacked ? Text.AlignHCenter : Text.AlignLeft
            // Stacked tiles allow two solid lines (line box = font size) so longer names fit. Lines break
            // between words only, so a tool name needs words that fit the tile.
            wrapMode: control.stacked ? Text.WordWrap : Text.NoWrap
            maximumLineCount: control.stacked ? 2 : 1
            lineHeightMode: control.stacked ? Text.FixedHeight : Text.ProportionalHeight
            lineHeight: control.stacked ? Metrics.textCaption : 1
            elide: Text.ElideRight
            color: control.dropTarget || control.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong
        }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        onEntered: function(drag) { control.sidebar.offer(drag, control.sidebar.tileAccepts(control.tile, control.sidebar.enterDrag(drag, drop))); }
        onPositionChanged: function(drag) { control.sidebar.trackDrag(drag, drop); }
        onExited: control.sidebar.leaveDrag()
        onDropped: function(event) { control.sidebar.dropOnTile(event, control.tile, drop); }
    }
}
