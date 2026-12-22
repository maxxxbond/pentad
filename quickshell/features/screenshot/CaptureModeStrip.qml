pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/capture.mjs" as Capture

// The capture overlay's modes, shown at the bottom of the screen until an area is chosen: what letting
// go of the area does (logic/capture.mjs captureModes). The current mode is checked; picking Color
// leaves the overlay for the live color picker.
ContinuousSurface {
    id: root
    required property var services
    property string current: 'screenshot'
    readonly property int padding: Metrics.space2 - 2
    // Measured independently of the visible delegates: switching to icons must not change
    // the decision about whether all four translated labels have room.
    readonly property real availableWidth: parent ? Math.max(0, parent.width - 2 * Metrics.space2) : Number.POSITIVE_INFINITY
    readonly property var labels: Capture.captureModes.map(mode => services.text(mode.label))
    readonly property real buttonGap: Metrics.space1 / 2
    readonly property real gaps: Math.max(0, labels.length - 1) * buttonGap
    readonly property real labelWidth: 2 * padding + gaps + labels.reduce((sum, label) =>
        sum + Metrics.exposedIcon + Metrics.space2 + 2 * Metrics.space2 + Math.ceil(labelMetrics.advanceWidth(label)), 0)
    readonly property bool compact: labelWidth > availableWidth
    readonly property real compactButtonWidth: Math.max(0, Math.min(Metrics.controlLarge - Metrics.space1,
        (availableWidth - 2 * padding - gaps) / Math.max(1, labels.length)))
    readonly property real compactModesWidth: 2 * padding + gaps + labels.length * compactButtonWidth
    readonly property bool showCurrentLabel: compact && availableWidth >= compactModesWidth + Metrics.space3 + 2 * Metrics.controlLarge
    readonly property bool rtl: row.effectiveLayoutDirection === Qt.RightToLeft
    signal modeChosen(string id)

    FontMetrics {
        id: labelMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textBody
    }

    width: compact
        ? Math.min(availableWidth, compactModesWidth + (showCurrentLabel ? Metrics.space3 + 3 * Metrics.controlLarge : 0))
        : row.implicitWidth + 2 * padding
    height: Metrics.controlSmall + 2 * padding
    extent: height / 2
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false

    function focusMode(index) {
        const button = modes.itemAt((index + modes.count) % modes.count);
        if (button)
            button.forceActiveFocus(Qt.TabFocusReason);
    }

    Row {
        id: row
        x: root.rtl && root.showCurrentLabel ? root.width - root.padding - width : root.padding
        y: root.padding
        spacing: root.buttonGap
        Repeater {
            id: modes
            model: Capture.captureModes
            delegate: ScreenshotIconButton {
                id: modeButton
                required property var modelData
                required property int index
                objectName: 'capture-mode-' + modelData.id
                text: root.compact ? '' : accessibleName
                width: root.compact ? root.compactButtonWidth : implicitWidth
                iconSource: Qt.resolvedUrl('../../assets/icons/material/' + modelData.icon)
                accessibleName: root.labels[index]
                checkable: true
                checked: root.current === modelData.id
                onClicked: {
                    checked = Qt.binding(function () {
                        return root.current === modeButton.modelData.id;
                    });
                    root.modeChosen(modelData.id);
                }
                Keys.onPressed: function (event) {
                    if (event.modifiers !== Qt.NoModifier)
                        return;
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                        modeButton.clicked();
                    else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right)
                        root.focusMode(index + ((event.key === Qt.Key_Right) !== root.rtl ? 1 : -1));
                    else if (event.key === Qt.Key_Home)
                        root.focusMode(0);
                    else if (event.key === Qt.Key_End)
                        root.focusMode(modes.count - 1);
                    else
                        return;
                    event.accepted = true;
                }
            }
        }
    }

    // Fixed short lane: selecting another mode never shifts the four icon targets.
    Rectangle {
        visible: root.showCurrentLabel
        x: root.rtl ? row.x - Metrics.space3 / 2 : row.x + row.width + Metrics.space3 / 2
        anchors.verticalCenter: parent.verticalCenter
        width: 1
        height: Metrics.controlSmall - Metrics.space3
        color: Theme.tokens.layerTrack
        Accessible.ignored: true
    }
    PentadText {
        objectName: 'capture-mode-current-label'
        visible: root.showCurrentLabel
        x: root.rtl ? root.padding : row.x + row.width + Metrics.space3
        width: Math.max(0, root.width - row.width - 2 * root.padding - Metrics.space3)
        anchors.verticalCenter: parent.verticalCenter
        role: 'caption'
        font.weight: Font.Medium
        color: Theme.tokens.accent
        horizontalAlignment: root.rtl ? Text.AlignRight : Text.AlignLeft
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        text: root.services.text(Capture.captureMode(root.current).label)
        Accessible.ignored: true
    }
}
