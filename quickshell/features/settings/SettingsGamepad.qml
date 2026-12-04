pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/gamepad.mjs" as Rules

// Settings → Games → Gamepad, under its switch: the pads the shell reads now (services/Gamepad.qml),
// or why one cannot be read.
Item {
    id: root
    required property var services
    readonly property var gamepad: services.gamepad || null
    readonly property var status: Rules.gamepadStatus({ connected: gamepad ? gamepad.connected : [], denied: gamepad ? gamepad.denied : 0 })
    readonly property string line: services.text(status.text, status.args)
    objectName: "settings-panel-gamepad"
    implicitHeight: rows.implicitHeight
    visible: !!gamepad && gamepad.enabled

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            width: rows.width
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
    }
}
