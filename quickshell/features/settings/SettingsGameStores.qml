pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings → Games → Game stores (also the hub's Games sheet): installs Steam, Heroic and Lutris
// through a terminal (tools/pentad_stores.py; pacman asks for the password there) and Epic's own
// launcher (services/GameLaunch.qml, tools/pentad_epic.py), and says whether this PC is ready for games
// guarded by Easy Anti-Cheat for Linux, such as Fortnite (tools/pentad_anticheat.py), with a way to
// the steps. Epic's launcher needs no password; the check only reads.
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
    function store(id) {
        const list = launch && Array.isArray(launch.stores) ? launch.stores : [];
        return list.find(entry => entry && entry.id === id) || null;
    }
    function storeErrorText(id) {
        const found = store(id);
        if (found && !found.installed && found.way === "")
            return t("Pentad can't install it on this system. Install it with your package manager.");
        if (!launch || launch.installingStore !== "" || launch.storeError === "" || storeTried !== id)
            return "";
        if (launch.storeError === "no-terminal")
            return t("No terminal app was found to install it in.");
        return t("It was not installed. Try again.");
    }
    // The store whose install was asked last, so an error shows on its row only.
    property string storeTried: ""

    component StoreRow: SettingsRow {
        id: row
        required property string storeId
        readonly property var entry: root.store(storeId)
        readonly property bool busy: !!root.launch && root.launch.installingStore === storeId
        visible: entry !== null
        width: column.width
        error: root.storeErrorText(storeId) !== ""
        errorText: root.storeErrorText(storeId)
        PentadText {
            visible: !!row.entry && row.entry.installed
            width: parent ? parent.width : implicitWidth
            text: root.t("Installed")
            color: Theme.tokens.textMuted
            horizontalAlignment: Text.AlignRight
        }
        PentadButton {
            objectName: "settings-game-store-" + row.storeId + "-install"
            visible: !!row.entry && !row.entry.installed && row.entry.way !== ""
            anchors.right: parent ? parent.right : undefined
            controlHeight: Metrics.controlSmall
            pending: row.busy
            requestedEnabled: !!root.launch && root.launch.installingStore === "" && !root.services.preview
            text: row.busy ? root.t("Installing…") : root.t("Install")
            onClicked: {
                root.storeTried = row.storeId;
                root.launch.installStore(row.storeId);
            }
        }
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
        StoreRow {
            objectName: "settings-game-store-steam"
            storeId: "steam"
            label: root.t("Steam")
            helpText: root.t("Valve's store, with Proton for Windows games. Opens a terminal: type your password there.")
        }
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
        StoreRow {
            objectName: "settings-game-store-heroic"
            storeId: "heroic"
            label: root.t("Heroic Games Launcher")
            helpText: root.t("Epic, GOG and Amazon games in one app. Games with Easy Anti-Cheat for Linux, like Fortnite, need Epic's own launcher above.")
        }
        StoreRow {
            objectName: "settings-game-store-lutris"
            storeId: "lutris"
            label: root.t("Lutris")
            helpText: root.t("Install scripts for games from Battle.net, EA, Ubisoft and other stores.")
        }
    }
}
