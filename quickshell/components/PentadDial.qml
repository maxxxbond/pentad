pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// The mode dial of the tool template: modes in a row of round icons, the chosen one centred,
// larger and filled with accent, the others fading towards the edges. Click, drag, scroll or the
// arrow keys turn it. Use it when one input can be changed in two or more ways and the result is
// shown live above it; a long list of plain values (languages, units) belongs in a dropdown.
ListView {
    id: root
    // [{ id, label, symbol }]; `symbol` is a path under assets/icons/material/ without the suffix.
    property var modes: []
    property string current: ''
    property int cell: 76
    property string accessibleName: ''
    signal picked(string id)

    readonly property int chosenIndex: Math.max(0, modes.findIndex(item => item.id === current))
    readonly property bool calm: Theme.tokens.reducedMotion

    function icon(symbol) { return Qt.resolvedUrl('../assets/icons/material/' + symbol + '-symbolic.svg'); }
    function step(delta) {
        const next = Math.max(0, Math.min(modes.length - 1, chosenIndex + delta));
        if (next !== chosenIndex && interactive) picked(modes[next].id);
    }

    visible: modes.length > 1
    implicitWidth: 340
    implicitHeight: visible ? Metrics.controlLarge + Metrics.space1 + 2 * Metrics.space4 + Metrics.space1 : 0
    orientation: ListView.Horizontal
    clip: true
    model: modes
    currentIndex: chosenIndex
    highlightRangeMode: ListView.StrictlyEnforceRange
    preferredHighlightBegin: (width - cell) / 2
    preferredHighlightEnd: (width + cell) / 2
    highlightMoveDuration: calm ? 0 : Motion.mediumDuration
    snapMode: ListView.SnapToItem
    boundsBehavior: Flickable.StopAtBounds
    activeFocusOnTab: true
    keyNavigationEnabled: false
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Accessible.role: Accessible.PageTabList
    Accessible.name: accessibleName
    // A drag ends where it settles: that mode becomes the chosen one.
    onMovementEnded: if (currentIndex !== chosenIndex && modes[currentIndex]) picked(modes[currentIndex].id)
    onChosenIndexChanged: if (currentIndex !== chosenIndex) currentIndex = chosenIndex
    // The range only moves the view when the current item changes, so a dial that gets its width
    // after its modes (every first layout) would leave the chosen mode off centre.
    function centre() { if (width > 0 && count > 0) positionViewAtIndex(chosenIndex, ListView.Center); }
    onWidthChanged: Qt.callLater(centre)
    onCountChanged: Qt.callLater(centre)

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real gathered: 0
        onWheel: function(event) {
            gathered += event.angleDelta.y !== 0 ? -event.angleDelta.y : event.angleDelta.x;
            if (Math.abs(gathered) < 120) return;
            root.step(gathered > 0 ? 1 : -1);
            gathered = 0;
        }
    }

    delegate: Item {
        id: cellItem
        required property var modelData
        required property int index
        readonly property bool chosen: modelData.id === root.current
        // Fades with distance from the centre of the dial.
        readonly property real away: Math.abs(x - root.contentX + width / 2 - root.width / 2) / (root.width / 2)
        objectName: 'dial-' + modelData.id
        width: root.cell
        height: root.height
        opacity: chosen ? 1 : Math.max(0.25, 0.9 - 0.55 * away)
        Accessible.role: Accessible.PageTab
        Accessible.name: modelData.label
        Accessible.selected: chosen

        ContinuousSurface {
            anchors.horizontalCenter: parent.horizontalCenter
            y: cellItem.chosen ? 0 : (Metrics.controlLarge - Metrics.controlMedium) / 2
            width: cellItem.chosen ? Metrics.controlLarge : Metrics.controlMedium
            height: width
            extent: width / 2
            fill: cellItem.chosen ? Theme.tokens.accent : hover.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            Behavior on width { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
            Behavior on y { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
            PentadIcon {
                anchors.centerIn: parent
                source: root.icon(cellItem.modelData.symbol || 'tools/pages')
                pixelSize: cellItem.chosen ? Metrics.statusIcon : Metrics.exposedIcon
                color: cellItem.chosen ? Theme.tokens.onAccent : Theme.tokens.textMuted
            }
        }
        PentadText {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Metrics.controlLarge + Metrics.space1 }
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cellItem.modelData.label
            role: 'caption'
            font.weight: cellItem.chosen ? Font.DemiBold : Font.Normal
            color: cellItem.chosen ? Theme.tokens.textStrong : Theme.tokens.textMuted
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            lineHeight: 0.9
        }
        HoverHandler { id: hover; enabled: root.interactive; cursorShape: cellItem.chosen ? Qt.ArrowCursor : Qt.PointingHandCursor }
        TapHandler {
            enabled: root.interactive
            onTapped: if (!cellItem.chosen) root.picked(cellItem.modelData.id)
        }
    }
}
