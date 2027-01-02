pragma ComponentBehavior
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-chips.mjs" as Chips

// Multi-select chips. The first chip is the sentinel ("Auto"); picking any language
// chip leaves it, clearing the last language returns to it. Chips are capsules told apart
// by tonal fill and a check mark, never by an outline.
FocusScope {
    id: root
    property var choices: []
    property var value: undefined
    property string sentinel: "auto"
    property string sentinelLabel: "Auto"
    property bool sentinelAllowed: true
    property string accessibleName: ""
    signal activated(var value)

    readonly property var selected: Chips.selectedChoices(value)
    readonly property bool auto: Chips.isSentinel(value, sentinel)
    readonly property alias repeater: chips

    // A long list (emoji has thirty-odd languages) keeps three rows of chips in view and scrolls
    // inside them, so the card keeps its height.
    property int maxRows: 3
    readonly property real rowStep: Metrics.controlSmall + flow.spacing
    readonly property real maxHeight: maxRows * rowStep - flow.spacing
    implicitWidth: 320
    implicitHeight: Math.min(flow.implicitHeight, maxHeight)
    Accessible.name: accessibleName
    Accessible.role: Accessible.List

    component ChoiceChip: PentadSelectionChip {
        id: chip
        Accessible.onPressAction: if (enabled)
            toggled()
        HoverHandler {
            enabled: chip.enabled
            cursorShape: Qt.PointingHandCursor
        }
    }

    Flickable {
        id: view
        anchors.fill: parent
        contentWidth: width
        contentHeight: flow.implicitHeight
        interactive: contentHeight > height + 0.5
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
            policy: view.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }
        Flow {
            id: flow
            width: view.width
            spacing: Metrics.space1
            layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
            ChoiceChip {
                objectName: "chip_" + root.sentinel
                visible: root.sentinelAllowed
                text: root.sentinelLabel
                checked: root.auto
                font.weight: Font.Medium
                onToggled: if (!root.auto)
                    root.activated(root.sentinel)
            }
            Repeater {
                id: chips
                model: root.choices
                delegate: ChoiceChip {
                    required property var modelData
                    objectName: "chip_" + modelData.value
                    text: modelData.label
                    checked: root.selected.indexOf(modelData.value) >= 0
                    onToggled: root.activated(Chips.toggleChoice(root.value, modelData.value, root.sentinel))
                }
            }
        }
    }
}
