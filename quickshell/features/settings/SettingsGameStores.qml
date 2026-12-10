pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings → Games → Game stores (also the hub's Games sheet): installs Epic's own launcher
// (services/GameLaunch.qml, tools/pentad_epic.py), and says whether this PC is ready for games
// guarded by Easy Anti-Cheat for Linux, such as Fortnite (tools/pentad_anticheat.py), with a way to
// the steps. Installing needs no password; the check only reads.
Item {
    id: root
    required property var services
    readonly property var launch: services.gameLaunch || null
    readonly property var epic: launch ? launch.epic : null
    readonly property bool installed: !!epic && epic.installed === true
    readonly property bool installing: !!launch && launch.installingEpic
    readonly property string error: launch ? launch.epicError : ""
    readonly property var report: launch ? launch.anticheat : null
    readonly property var missing: report && Array.isArray(report.checks) ? report.checks.filter(check => check && check.state === "missing") : []
    objectName: "settings-panel-game-stores"
    implicitHeight: column.implicitHeight
    Component.onCompleted: if (launch && typeof launch.loadGames === "function")
        launch.loadGames()

    function t(source, args) {
        return services.text(source, args);
    }
    function installText() {
        if (!installing)
            return error !== "" ? t("Try again") : t("Install");
        if (launch.epicProgress < 0 || launch.epicProgress >= 1)
            return t("Installing…");
        return t("Installing… {percent}%", {
            percent: Math.round(launch.epicProgress * 100)
        });
    }
    function errorText() {
        if (error === "network")
            return t("Epic's server could not be reached. Check the connection and try again.");
        if (error === "disk")
            return t("There is not enough room on the disk for the launcher.");
        return error !== "" ? t("The download was not the launcher. Try again later.") : "";
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            objectName: "settings-game-store-epic"
            width: column.width
            label: root.t("Epic Games Launcher")
            helpText: root.t("Fortnite and your Epic library. Pentad downloads the launcher from Epic.")
            error: root.error !== ""
            errorText: root.errorText()
            PentadText {
                visible: root.installed
                width: parent ? parent.width : implicitWidth
                text: root.t("Installed")
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
            }
            PentadButton {
                objectName: "settings-game-store-epic-install"
                visible: !root.installed && root.epic !== null
                anchors.right: parent ? parent.right : undefined
                controlHeight: Metrics.controlSmall
                variant: "primary"
                pending: root.installing
                requestedEnabled: !root.installing && !root.services.preview
                text: root.installText()
                onClicked: root.launch.installEpic()
            }
        }
        SettingsRow {
            objectName: "settings-game-store-anticheat"
            visible: root.installed && root.report !== null
            width: column.width
            label: root.t("Easy Anti-Cheat (Fortnite)")
            helpText: root.t("Fortnite and some other games check how the PC started and close at start when something is missing.")
            error: root.missing.length > 0
            errorText: root.missing.length > 0 ? root.t("Can't play yet. Missing: {list}", {
                list: root.missing.map(check => check.label).join(", ")
            }) : ""
            PentadText {
                visible: root.missing.length === 0
                width: parent ? parent.width : implicitWidth
                text: root.report && root.report.ready === true ? root.t("Ready") : root.t("Unknown")
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
            }
            PentadButton {
                objectName: "settings-game-store-anticheat-fix"
                visible: root.missing.length > 0
                anchors.right: parent ? parent.right : undefined
                controlHeight: Metrics.controlSmall
                text: root.t("How to fix")
                onClicked: if (root.report && typeof root.report.guide === "string" && root.report.guide.indexOf("https://") === 0)
                    Qt.openUrlExternally(root.report.guide)
            }
        }
    }
}
