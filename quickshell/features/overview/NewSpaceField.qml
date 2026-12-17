import QtQuick
import qs.theme
import qs.components

// The wide strip under a section while a window is dragged: dropping the window here opens a new
// workspace of that section's kind (an ordinary one, or a Play space) and moves it there. It spans
// the whole section, so it is an easy target from anywhere along the cards.
Rectangle {
    id: root
    required property var services
    required property var navigation
    // Where a drop leads: the board's lowest free workspace of this kind.
    required property string workspaceId
    property bool play: false
    property bool dropHover: false
    readonly property bool takes: !!navigation && navigation.canDrop(navigation.dragToken, workspaceId)
    readonly property string label: services.text(play ? 'New Play space' : 'New workspace')
    objectName: play ? 'overview-new-play-field' : 'overview-new-workspace-field'
    radius: Metrics.radiusRow
    color: dropHover ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
    opacity: takes || dropHover ? 1 : 0
    // Lifts toward the window like a workspace card does.
    scale: dropHover ? 1.02 : 1
    z: dropHover ? 2 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.tokens.reducedMotion ? 0 : Motion.short } }
    Behavior on color { ColorAnimation { duration: Motion.short } }
    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
    Accessible.role: Accessible.Button
    Accessible.name: label

    // The rim of a drop target, concentric with the strip.
    DropOutline {
        anchors.fill: parent
        anchors.margins: Metrics.space2
        extent: Math.max(Metrics.radiusTag, Metrics.radiusRow - Metrics.space2)
        active: root.dropHover
    }
    Row {
        anchors.centerIn: parent
        spacing: Metrics.space3
        ContinuousSurface {
            width: Metrics.controlSmall + Metrics.space2; height: width
            capsule: true
            fill: root.dropHover ? Theme.tokens.layerSelected : Theme.tokens.layerHover
            PentadIcon {
                anchors.centerIn: parent
                pixelSize: Metrics.statusIcon
                source: Qt.resolvedUrl(root.play ? '../../assets/icons/spotlight/game.svg'
                    : '../../assets/icons/material/controls/add-symbolic.svg')
                color: root.dropHover ? Theme.tokens.text : Theme.tokens.textMuted
            }
        }
        PentadText {
            visible: root.width >= 2 * Metrics.space6 + implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            role: 'section'
            font.weight: root.dropHover ? Font.DemiBold : Font.Medium
            text: root.label
            textFormat: Text.PlainText; wrapMode: Text.NoWrap
            color: root.dropHover ? Theme.tokens.text : Theme.tokens.textMuted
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
