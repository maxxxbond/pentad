pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings

// Several switches of one kind as one row of chips (logic/settings-groups.mjs): each chip is its
// own setting and commits on its own. On is a raised tone with a check, off the well tone; chips
// are capsules and never outlined (the focus edge is for the keyboard only).
FocusScope {
    id: root
    required property var items
    required property var controller
    property var documents: ({})
    property var services: null
    readonly property bool blocked: controller.pendingId !== ""
    implicitWidth: 320
    implicitHeight: flow.implicitHeight
    Accessible.role: Accessible.List

    function t(source, args) {
        return services && services.text ? services.text(source, args) : source;
    }

    Flow {
        id: flow
        width: parent.width
        spacing: Metrics.space1
        layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
        Repeater {
            model: root.items
            delegate: Control {
                id: chip
                required property var modelData
                readonly property bool confirmed: !!Bindings.readValue(root.documents, modelData)
                property bool hasDesired: false
                property bool desired: false
                property string requestId: ""
                readonly property bool on: hasDesired ? desired : confirmed
                readonly property string label: root.t(modelData.chipLabel !== undefined ? modelData.chipLabel : modelData.label, modelData.labelArgs)
                objectName: "settings-chip-" + String(modelData.key)
                width: content.implicitWidth + 2 * Metrics.space3
                height: Metrics.controlSmall
                activeFocusOnTab: true
                enabled: !root.blocked || requestId !== ""
                Accessible.role: Accessible.CheckBox
                Accessible.name: label
                Accessible.checked: on
                Accessible.description: modelData.help !== undefined ? root.t(modelData.help) : ""
                Accessible.onPressAction: toggle()
                function toggle() {
                    if (root.blocked) return;
                    const value = !on;
                    const id = root.controller.commit(modelData, value);
                    if (id) {
                        requestId = id;
                        desired = value;
                        hasDesired = true;
                    }
                }
                // The hub sheet and other pad paths press a focused control through click().
                function click() { toggle(); }
                Connections {
                    target: root.controller
                    function onPendingIdChanged() {
                        if (chip.requestId !== "" && root.controller.pendingId !== chip.requestId) {
                            chip.hasDesired = false;
                            chip.requestId = "";
                        }
                    }
                }
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        chip.toggle();
                        event.accepted = true;
                    }
                }
                ContinuousSurface {
                    anchors.fill: parent
                    fill: chip.on ? Theme.tokens.surfaceOverlay : hover.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWash
                    edge: chip.visualFocus ? Theme.tokens.accent : "transparent"
                    edgeWidth: Metrics.focusRing
                    capsule: true
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                Row {
                    id: content
                    anchors.centerIn: parent
                    spacing: Metrics.space1
                    PentadIcon {
                        visible: chip.on
                        anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.accent
                        Accessible.ignored: true
                    }
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.label
                        textFormat: Text.PlainText
                        role: "caption"
                        font.weight: chip.on ? Font.Medium : Font.Normal
                        color: chip.on || hover.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                    }
                }
                HoverHandler { id: hover; enabled: chip.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: chip.enabled; onTapped: { chip.forceActiveFocus(); chip.toggle(); } }
            }
        }
    }
}
