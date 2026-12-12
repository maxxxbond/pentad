import QtQuick
import qs.theme
import qs.components
import "../../logic/overview-layout.mjs" as Layout

// The empty card at the end of a section while a window is dragged: dropping the window here opens
// a new workspace of that section's kind (an ordinary one, or a Play space) and moves it there.
// It has the cards' size and header, so the section simply reads as one card longer.
Rectangle {
    id: root
    required property var services
    required property var navigation
    // Where a drop leads: the board's lowest free workspace of this kind.
    required property string workspaceId
    required property var workarea
    property bool play: false
    property int cellPadding: Metrics.space2
    property int headerHeight: 0
    property bool dropHover: false
    readonly property bool takes: !!navigation && navigation.canDrop(navigation.dragToken, workspaceId)
    readonly property string label: services.text(play ? 'New Play space' : 'New workspace')
    // Play cards have no header: the label stands in the middle of the field instead.
    readonly property var screenFit: Layout.fitPreview(workarea.width, workarea.height,
        Math.max(1, width - 2 * cellPadding), Math.max(1, height - headerHeight - 2 * cellPadding))
    objectName: play ? 'overview-new-play-field' : 'overview-new-workspace-field'
    radius: Metrics.radiusRow
    color: dropHover ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover) : Theme.tokens.surfaceRaised
    opacity: takes || dropHover ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.tokens.reducedMotion ? 0 : Motion.short } }
    Behavior on color { ColorAnimation { duration: Motion.short } }
    Accessible.role: Accessible.Button
    Accessible.name: label

    PentadText {
        visible: !root.play
        x: root.cellPadding + Metrics.space2; y: root.cellPadding
        width: Math.max(0, root.width - 2 * x); height: Math.max(0, root.headerHeight - Metrics.space1)
        verticalAlignment: Text.AlignVCenter
        role: 'title'; font.weight: Font.DemiBold
        text: root.label
        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
        color: root.dropHover ? Theme.tokens.text : Theme.tokens.textMuted
    }
    // The screen the window will land on, empty: a dashed rim, like every workspace that takes it.
    Item {
        id: screen
        x: (root.width - width) / 2
        y: root.play ? (root.height - height) / 2
            : root.headerHeight + root.cellPadding + (root.height - root.headerHeight - 2 * root.cellPadding - height) / 2
        width: root.play ? root.width - 2 * root.cellPadding : root.screenFit.width
        height: root.play ? root.height - 2 * root.cellPadding : root.screenFit.height
        DropOutline {
            anchors.fill: parent
            anchors.margins: Metrics.space1
            extent: Math.max(Metrics.radiusTag, Metrics.radiusRow - root.cellPadding - Metrics.space1)
            active: root.dropHover
        }
        Column {
            anchors.centerIn: parent
            spacing: Metrics.space2
            PentadIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                pixelSize: Metrics.statusIcon
                source: Qt.resolvedUrl(root.play ? '../../assets/icons/spotlight/game.svg'
                    : '../../assets/icons/material/controls/add-symbolic.svg')
                color: root.dropHover ? Theme.tokens.accent : Theme.tokens.textMuted
            }
            PentadText {
                visible: root.play
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.label
                textFormat: Text.PlainText; wrapMode: Text.NoWrap
                color: root.dropHover ? Theme.tokens.text : Theme.tokens.textMuted
            }
        }
    }
    DropArea {
        anchors.fill: parent
        keys: ['pentad-window']
        onEntered: drag => {
            drag.accepted = !!drag.source && root.navigation.canDrop(drag.source.windowToken, root.workspaceId);
            root.dropHover = drag.accepted;
            if (drag.accepted) drag.accept(Qt.MoveAction);
        }
        onExited: root.dropHover = false
        onDropped: drag => {
            root.dropHover = false;
            if (drag.source && root.navigation.drop(drag.source.windowToken, root.workspaceId, null))
                drag.accept(Qt.MoveAction);
            else drag.accepted = false;
        }
    }
    Connections {
        target: root.navigation
        function onDragTokenChanged() { if (!root.navigation.dragToken) root.dropHover = false; }
    }
}
