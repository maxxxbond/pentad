pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// The foot of the tool template: at most one accent action that fills the row (Run, Save, Make)
// and round icon buttons after it for what you do with the result (Copy, Use in another tool,
// Show in folder). A live tool that computes as you type has no primary, only the icons.
Item {
    id: root
    property string primaryText: ''
    property bool primaryEnabled: true
    property bool primaryPending: false
    // [{ id, symbol, name, enabled? }]; `symbol` is a path under assets/icons/material/.
    property var actions: []
    signal primaryClicked()
    signal activated(string id)

    implicitWidth: 340
    implicitHeight: Metrics.controlMedium

    Row {
        id: icons
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Metrics.space2
        Repeater {
            model: root.actions
            delegate: PentadButton {
                required property var modelData
                objectName: 'action-bar-' + modelData.id
                controlHeight: Metrics.controlMedium
                width: Metrics.controlMedium
                iconSource: Qt.resolvedUrl('../assets/icons/material/' + modelData.symbol + '-symbolic.svg')
                iconSize: Metrics.exposedIcon
                accessibleName: modelData.name
                requestedEnabled: modelData.enabled !== false
                onClicked: root.activated(modelData.id)
                PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
            }
        }
    }
    PentadButton {
        objectName: 'action-bar-primary'
        visible: root.primaryText !== ''
        anchors { left: parent.left; right: icons.left; rightMargin: root.actions.length ? Metrics.space2 : 0; verticalCenter: parent.verticalCenter }
        text: root.primaryText
        variant: 'primary'
        requestedEnabled: root.primaryEnabled
        pending: root.primaryPending
        onClicked: root.primaryClicked()
    }
}
