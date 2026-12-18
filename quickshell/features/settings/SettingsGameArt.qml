pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings → Games → Games shelf (also the hub's Games sheet): the model that cuts the characters out
// of a game's art for the hub (services/GameLaunch.qml, tools/pentad_game_art.py). It is downloaded
// once into Pentad's own folder, with no password: a Python environment with rembg and the ISNet
// model, about 400 MB. Without it the art stays inside its frame.
Item {
    id: root
    required property var services
    readonly property var launch: services.gameLaunch || null
    readonly property bool ready: !!launch && launch.cutoutsReady === true
    readonly property bool installing: !!launch && launch.installingCutouts
    readonly property string error: launch ? launch.cutoutError : ""
    objectName: "settings-panel-game-art"
    implicitHeight: column.implicitHeight
    Component.onCompleted: if (launch && typeof launch.checkCutouts === "function")
        launch.checkCutouts()

    function t(source, args) {
        return services.text(source, args);
    }
    function buttonText() {
        if (installing)
            return launch.cutoutProgress > 0 ? t("Downloading… {percent}%", { percent: Math.round(launch.cutoutProgress * 100) }) : t("Downloading…");
        return error !== "" ? t("Try again") : t("Download");
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            objectName: "settings-game-art-model"
            width: column.width
            label: root.t("Cut-out model")
            helpText: root.t("Finds the characters in a game's art, on this PC. About 400 MB, downloaded once.")
            error: root.error !== ""
            errorText: root.error === "network" ? root.t("The download could not start. Check the connection and try again.")
                : root.error !== "" ? root.t("The model was not installed. Try again.") : ""
            PentadText {
                visible: root.ready
                width: parent ? parent.width : implicitWidth
                text: root.t("Installed")
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
            }
            PentadButton {
                objectName: "settings-game-art-download"
                visible: !root.ready && !!root.launch && root.launch.cutoutsReady !== null
                anchors.right: parent ? parent.right : undefined
                controlHeight: Metrics.controlSmall
                pending: root.installing
                pendingProgress: root.installing && root.launch.cutoutProgress > 0 ? root.launch.cutoutProgress : -1
                keepPendingLabel: true
                feedbackDescription: root.installing ? text : ""
                requestedEnabled: !root.installing && !root.services.preview
                text: root.buttonText()
                onClicked: root.launch.installCutouts()
            }
        }
    }
}
