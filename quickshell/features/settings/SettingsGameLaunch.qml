pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/game-graphics.mjs" as Graphics

// Settings → Games → Graphics, under the switches: where Pentad's launch option stands in each game
// launcher (services/GameLaunch.qml). Shown only while some game would change, or while a launcher
// still waits to be closed. Each launcher row ends on a short status; the last row gives the launch
// option for any other launcher. The panel shares the Graphics card, so it draws the row separator
// above its first row itself.
Item {
    id: root
    required property var services
    readonly property var launch: services.gameLaunch || null
    readonly property bool wanted: !!launch && launch.wanted
    readonly property var rows: launch ? Graphics.launcherRows({
        launchers: launch.launchers
    }, wanted) : []
    readonly property bool failed: !!launch && launch.reason !== "" && launch.reason !== "failed"
    objectName: "settings-panel-game-launch"
    implicitHeight: visible ? column.implicitHeight : 0
    visible: !!launch && (wanted || launch.waiting) && (rows.length > 0 || launch.launchOption !== "" || failed)

    function t(source, args) {
        return services.text(source, args);
    }
    function status(row) {
        return row.other !== "" && typeof services.plural === "function" ? services.plural(row.count, row.one, row.other, row.args) : t(row.status, row.args);
    }

    Rectangle {
        objectName: "settings-game-launch-separator"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.leftMargin: Metrics.settingsRowInset
        anchors.right: parent.right
        anchors.rightMargin: Metrics.settingsRowInset
        height: 1
        z: 1
        color: Theme.tokens.outline
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width
        Repeater {
            model: root.rows
            delegate: SettingsRow {
                id: launcherRow
                required property var modelData
                objectName: "settings-game-launcher-" + modelData.id
                width: column.width
                label: modelData.name
                helpText: root.t(modelData.help, modelData.args)
                error: modelData.error
                errorText: modelData.error ? root.t(modelData.help, modelData.args) : ""
                PentadText {
                    width: parent ? parent.width : implicitWidth
                    text: root.status(launcherRow.modelData)
                    color: Theme.tokens.textMuted
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
        }
        SettingsRow {
            objectName: "settings-game-launch-reason"
            visible: root.failed
            width: column.width
            label: root.t("Game launchers")
            error: true
            errorText: root.launch && root.launch.reason === "pentad is not installed" ? root.t("The pentad command is not installed, so launchers cannot start games through it.") : root.t("Pentad could not change the launchers.")
        }
        SettingsRow {
            id: optionRow
            objectName: "settings-game-launch-option"
            visible: !!root.launch && root.launch.launchOption !== ""
            width: column.width
            label: root.t("Launch option")
            helpText: root.t("Other launchers reach these settings when this goes in front of the game's command.")
            PentadText {
                width: parent ? parent.width : implicitWidth
                text: root.launch ? root.launch.launchOption : ""
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
                wrapMode: Text.NoWrap
            }
        }
    }
}
