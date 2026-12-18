import QtQuick
import qs.components
import qs.theme

// The light of important notifications: its own small capsule at the island's end, its own button.
// Part of LiveIsland, which owns its state and sizes.
Item {
    id: lightArea
    required property var island
    readonly property real cellWidth: lightCell.width
    objectName: 'island-important'
    x: lightArea.island.lightX
    width: lightArea.island.lightWidth
    height: Metrics.space6
    anchors.verticalCenter: parent.verticalCenter
    opacity: lightArea.island.lightProgress
    visible: opacity > 0
    transform: Scale {
        origin.x: 0
        origin.y: lightArea.height / 2
        xScale: 0.6 + 0.4 * lightArea.island.lightProgress
        yScale: 0.6 + 0.4 * lightArea.island.lightProgress
    }
    Rectangle {
        anchors.fill: parent
        radius: Metrics.radiusPill
        color: lightHover.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
        Behavior on color { ColorAnimation { duration: Motion.state } }
    }
    ImportantLight {
        id: lightCell
        anchors.centerIn: parent
        light: lightArea.island.importantLight
        hidden: lightArea.island.importantHidden
    }
    MouseArea {
        cursorShape: Qt.PointingHandCursor
        anchors.fill: parent
        objectName: 'island-important-trigger'
        enabled: lightArea.island.lightProgress > 0
        acceptedButtons: Qt.LeftButton
        activeFocusOnTab: enabled
        Keys.onPressed: function(event) {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return;
            lightArea.island.openScene('important');
            event.accepted = true;
        }
        Accessible.onPressAction: lightArea.island.openScene('important')
        Accessible.role: Accessible.Button
        Accessible.name: lightArea.island.importantLight ? lightArea.island.plural(lightArea.island.importantLight.count, '{count} important notification', '{count} important notifications') : ''
        onPressed: lightArea.island.openScene('important')
    }
    HoverHandler { id: lightHover; blocking: false; enabled: lightArea.island.lightProgress > 0 }
}
