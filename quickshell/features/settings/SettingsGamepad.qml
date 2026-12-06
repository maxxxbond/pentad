pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/gamepad.mjs" as Rules

// Settings → Games → Gamepad, under its switch: the pads the shell reads now (services/Gamepad.qml),
// one row each with its family's icon, its connection and battery, and a vibration test of that pad alone; or why one
// cannot be read.
Item {
    id: root
    required property var services
    readonly property var gamepad: services.gamepad || null
    readonly property var pads: gamepad ? gamepad.pads || [] : []
    readonly property var status: Rules.gamepadStatus({ connected: gamepad ? gamepad.connected : [], denied: gamepad ? gamepad.denied : 0 })
    readonly property string line: services.text(status.text, status.args)
    objectName: "settings-panel-gamepad"
    implicitHeight: rows.implicitHeight
    visible: !!gamepad && gamepad.enabled

    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        // Nothing connected, or a pad that cannot be read.
        SettingsRow {
            width: rows.width
            visible: root.status.error || root.pads.length === 0
            label: root.services.text("Connected")
            error: root.status.error
            errorText: root.status.error ? root.line : ""
            PentadText {
                objectName: "settings-gamepad-names"
                visible: !root.status.error
                text: root.line
                role: "body"
                color: Theme.tokens.textMuted
                elide: Text.ElideRight
                maximumLineCount: 1
                width: Math.min(implicitWidth, rows.width / 2)
            }
        }
        Repeater {
            model: root.pads
            delegate: SettingsRow {
                id: padRow
                required property var modelData
                objectName: "settings-gamepad-pad"
                width: rows.width
                label: modelData.name
                iconSource: root.icon(Rules.familyIcon(modelData.family))
                iconColor: modelData.battery !== null && modelData.battery <= 20 && !modelData.charging ? Theme.tokens.error : Theme.tokens.textStrong
                Row {
                    spacing: Metrics.space3
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Rules.padDetail(padRow.modelData, root.services.text)
                        role: "body"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                    }
                    PentadButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: padRow.modelData.rumble === true
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.services.text("Vibrate")
                        enabled: padRow.modelData.id !== ""
                        onClicked: root.gamepad.rumble("confirm", true, padRow.modelData.id)
                    }
                }
            }
        }
    }
}
