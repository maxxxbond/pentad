import QtQuick
import qs.components
import qs.theme
import '../../logic/island-activities.mjs' as IslandLogic

// The bubble: a second activity beside the main island, drawn like the compact sideArea.island. It grows out
// of the main island's edge, swells with it while a change waits, and has its own card below the bar.
// Part of LiveIsland, which owns its state and sizes.
Item {
    id: sideArea
    required property var island
    readonly property bool hovered: sideHover.hovered
    // The row's width as it would like to be, and the most it may take.
    readonly property real rowImplicitWidth: sideRow.implicitWidth
    readonly property real rowMaximumWidth: sideRow.maximumWidth
    objectName: 'island-side'
    x: sideArea.island.sideX
    width: sideArea.island.sideWidth
    height: Metrics.space6
    anchors.verticalCenter: parent.verticalCenter
    opacity: sideArea.island.sideShown
    visible: opacity > 0
    transform: [
        Scale {
            origin.x: 0
            origin.y: sideArea.height / 2
            xScale: 0.6 + 0.4 * sideArea.island.sideShown
            yScale: 0.6 + 0.4 * sideArea.island.sideShown
        },
        Scale {
            origin.x: sideArea.width / 2
            origin.y: sideArea.height / 2
            xScale: 1 + sideArea.island.pressure * (0.05 + 0.012 * Math.sin(sideArea.island.trembling))
            yScale: 1 + sideArea.island.pressure * (0.08 - 0.02 * Math.sin(sideArea.island.trembling))
        }
    ]
    Rectangle {
        objectName: 'island-side-capsule'
        anchors.fill: parent
        radius: Metrics.radiusPill
        color: sideArea.island.sideHovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
        scale: sideArea.island.sideTransient ? sideArea.island.arrivalScale : 1
        Behavior on color { ColorAnimation { duration: Motion.state } }
    }
    IslandActivity {
        id: sideRow
        objectName: 'island-side-activity'
        anchors.fill: parent
        clip: true
        presentation: sideArea.island.sideView
        hovered: sideArea.island.sideHovered
        maximumWidth: 160
        scale: sideArea.island.sideTransient ? sideArea.island.arrivalScale : 1
        visible: active
    }
    MouseArea {
        cursorShape: Qt.PointingHandCursor
        anchors.fill: parent
        objectName: 'island-side-trigger'
        enabled: !!sideArea.island.sideActivity
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: IslandLogic.spokenName(sideArea.island.sideView, null, sideArea.island.text)
        Accessible.onPressAction: sideArea.island.press(Qt.LeftButton, 'side')
        Keys.onPressed: function(event) { sideArea.island.keyPress(event, 'side') }
        onActiveFocusChanged: sideArea.island.keyFocus('side', activeFocus)
        onPressed: function(mouse) { sideArea.island.press(mouse.button, 'side') }
        onWheel: function(wheel) { sideArea.island.handleWheel(wheel, 'side') }
    }
    HoverHandler { id: sideHover; blocking: false; enabled: !!sideArea.island.sideActivity }
}
