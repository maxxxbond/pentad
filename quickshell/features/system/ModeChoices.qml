pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/modes.mjs" as Model

Column {
    id: root
    required property var services
    readonly property var modes: services.modes
    spacing: Metrics.space2
    Repeater {
        model: [{ id: '', name: root.services.text("Off"), icon: Model.icons[0] }].concat(root.modes.items)
        delegate: PentadButton {
            required property var modelData
            objectName: "control-center-mode-" + (modelData.id || 'off')
            width: root.width
            text: modelData.id ? root.modes.nameOf(modelData) : modelData.name
            leadingIcon: Qt.resolvedUrl("../../assets/icons/" + modelData.icon)
            checked: root.modes.activeId === modelData.id
            requestedEnabled: root.modes.writable && !root.modes.busy && !root.modes.recovering
            onClicked: modelData.id ? root.modes.turnOn(modelData.id) : root.modes.turnOff()
        }
    }
    PentadText {
        width: root.width
        visible: root.modes.lastError !== '' || root.modes.skipped.length > 0
        text: root.modes.lastError || root.modes.skippedText()
        color: root.modes.lastError ? Theme.tokens.error : Theme.tokens.textMuted
        role: "caption"
    }
    PentadButton {
        visible: root.modes.recovering
        text: root.services.text("Try again")
        requestedEnabled: root.modes.writable && !root.modes.busy
        onClicked: root.modes.retry()
    }
}
