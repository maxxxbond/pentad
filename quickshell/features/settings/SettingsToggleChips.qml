pragma ComponentBehavior: Bound
import QtQuick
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
            delegate: PentadSelectionChip {
                id: chip
                required property var modelData
                readonly property bool confirmed: !!Bindings.readValue(root.documents, modelData)
                property bool hasDesired: false
                property bool desired: false
                property string requestId: ""
                objectName: "settings-chip-" + String(modelData.key)
                checked: hasDesired ? desired : confirmed
                text: root.t(modelData.chipLabel !== undefined ? modelData.chipLabel : modelData.label, modelData.labelArgs)
                enabled: !root.blocked || requestId !== ""
                Accessible.description: modelData.help !== undefined ? root.t(modelData.help) : ""
                Accessible.onPressAction: requestChange()
                onToggled: requestChange()
                function requestChange() {
                    if (!enabled || root.blocked) return;
                    const value = !checked;
                    const id = root.controller.commit(modelData, value);
                    if (id) {
                        requestId = id;
                        desired = value;
                        hasDesired = true;
                    }
                }
                Connections {
                    target: root.controller
                    function onPendingIdChanged() {
                        if (chip.requestId !== "" && root.controller.pendingId !== chip.requestId) {
                            chip.hasDesired = false;
                            chip.requestId = "";
                        }
                    }
                }
                HoverHandler { enabled: chip.enabled; cursorShape: Qt.PointingHandCursor }
            }
        }
    }
}
