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
    signal modeChosen(string id)

    width: row.implicitWidth + 2 * padding
    height: Metrics.controlSmall + 2 * padding
    extent: height / 2
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false

    Row {
        id: row
        x: root.padding
        y: root.padding
        spacing: Metrics.space1 / 2
        Repeater {
            model: Capture.captureModes
            delegate: ScreenshotIconButton {
                id: modeButton
                required property var modelData
                objectName: 'capture-mode-' + modelData.id
                text: root.services.text(modelData.label)
                iconSource: Qt.resolvedUrl('../../assets/icons/material/' + modelData.icon)
                accessibleName: text
                checkable: true
                checked: root.current === modelData.id
                onClicked: {
                    checked = Qt.binding(function () {
                        return root.current === modeButton.modelData.id;
                    });
                    root.modeChosen(modelData.id);
                }
            }
        }
    }
}
