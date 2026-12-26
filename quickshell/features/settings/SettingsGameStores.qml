pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/game-library.mjs" as Library

// Settings → Games → Game stores (also the hub's Games sheet): installs Steam, Heroic and Lutris
// through a terminal (tools/pentad_stores.py; pacman asks for the password there) and Epic's own
// launcher (services/GameLaunch.qml, tools/pentad_epic.py), and says whether this PC is ready for games
// guarded by Easy Anti-Cheat for Linux, such as Fortnite (tools/pentad_anticheat.py), with a way to
// the steps. Epic's launcher needs no password; the check only reads. "Everything for games" installs the
// whole set at once. Where CachyOS's eac-setup is installed, the anti-cheat row is that setup's next step
// (logic/game-library.mjs anticheatStep); a step that restarts the computer asks for a second press.
// With `picksOnly` (the recommended apps on Settings → Default apps) only the set and Epic's launcher show.
Item {
    id: root
    required property var services
    property bool picksOnly: false
    readonly property var launch: services.gameLaunch || null
    readonly property var epic: launch ? launch.epic : null
    readonly property bool installed: !!epic && epic.installed === true
    readonly property bool installing: !!launch && launch.installingEpic
    readonly property string error: launch ? launch.epicError : ""
    readonly property var report: launch ? launch.anticheat : null
    readonly property var missing: report && Array.isArray(report.checks) ? report.checks.filter(check => check && check.state === "missing") : []
    readonly property var step: Library.anticheatStep(services.i18n, report)
    readonly property var gamingSet: launch ? launch.gamingSet || null : null
    // The restart that waits for its second press; it lapses by itself.
    property bool confirming: false
    onStepChanged: confirming = false
    Timer {
        interval: 6000
        running: root.confirming
        onTriggered: root.confirming = false
    }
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
    function takeStep() {
        if (step.restarts && !confirming) {
            confirming = true;
            return;
        }
        confirming = false;
        launch.takeAnticheatStep(step.action);
    }
    function stepErrorText() {
        switch (launch ? launch.anticheatError || "" : "") {
        case "":
            return "";
        case "no-terminal":
            return t("No terminal app was found to run it in.");
        case "unavailable":
            return t("A program it needs is missing. Update the system and try again.");
        default:
            return t("It did not start. Try again.");
        }
    }
    function store(id) {
        const list = launch && Array.isArray(launch.stores) ? launch.stores : [];
        return list.find(entry => entry && entry.id === id) || null;
    }
    function storeErrorText(id) {
        const found = store(id);
        if (id !== "set" && found && !found.installed && found.way === "")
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
        visible: entry !== null && (!root.picksOnly || storeId === "steam" && root.gamingSet === null)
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
            restFill: Theme.tokens.surfaceOverlay
            pending: row.busy
            requestedEnabled: !!root.launch && root.launch.installingStore === "" && !root.services.preview
            text: row.busy ? root.t("Installing…") : root.t("Install")
            onClicked: {
                root.storeTried = row.storeId;
                root.launch.installStore(row.storeId);
            }
        }
    }

    readonly property var needs: epic && Array.isArray(epic.needs) ? epic.needs : []
    function errorText() {
        if (error === "" && installed && needs.length > 0)
            return t("It can't start without {list}. Everything for games brings it.", { list: needs.join(", ") });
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
            id: setRow
            objectName: "settings-game-store-set"
            readonly property bool busy: !!root.launch && root.launch.installingStore === "set"
            visible: root.gamingSet !== null
            width: column.width
            label: root.t("Everything for games")
            helpText: !root.gamingSet ? "" : root.gamingSet.cachyos ? root.t("CachyOS's gaming packages: Steam, Heroic, Lutris, Proton-CachyOS, Gamescope and MangoHud. Opens a terminal: type your password there.") : root.t("Steam, Lutris, Gamescope, MangoHud, GameMode and the graphics driver older games need. Opens a terminal: type your password there. It also updates the system.")
            error: root.storeErrorText("set") !== ""
            errorText: root.storeErrorText("set")
            PentadText {
                visible: !!root.gamingSet && root.gamingSet.installed
                width: parent ? parent.width : implicitWidth
                text: root.t("Installed")
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
            }
            PentadButton {
                objectName: "settings-game-store-set-install"
                visible: !!root.gamingSet && !root.gamingSet.installed
                anchors.right: parent ? parent.right : undefined
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                pending: setRow.busy
                requestedEnabled: !!root.launch && root.launch.installingStore === "" && !root.services.preview
                text: setRow.busy ? root.t("Installing…") : root.t("Install")
                onClicked: {
                    root.storeTried = "set";
                    root.launch.installStore("set");
                }
            }
        }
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
            error: errorText !== ""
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
            visible: !root.picksOnly && root.report !== null && (root.installed || root.step !== null)
            width: column.width
            label: root.t("Easy Anti-Cheat (Fortnite)")
            wideControl: root.step !== null
            helpText: root.t("Fortnite and some other games check how the PC started and close at start when something is missing.")
            error: root.step ? root.stepErrorText() !== "" : root.missing.length > 0
            errorText: root.step ? root.stepErrorText() : root.missing.length > 0 ? root.t("Can't play yet. Missing: {list}", {
                list: root.missing.map(check => check.label).join(", ")
            }) : ""
            PentadText {
                visible: root.step === null && root.missing.length === 0
                width: parent ? parent.width : implicitWidth
                text: root.report && root.report.ready === true ? root.t("Ready") : root.t("Unknown")
                color: Theme.tokens.textMuted
                horizontalAlignment: Text.AlignRight
            }
            PentadButton {
                objectName: "settings-game-store-anticheat-fix"
                visible: root.missing.length > 0 && root.step === null
                anchors.right: parent ? parent.right : undefined
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.t("How to fix")
                onClicked: if (root.report && typeof root.report.guide === "string" && root.report.guide.indexOf("https://") === 0)
                    Qt.openUrlExternally(root.report.guide)
            }
            // The next step is written out: it names what to change and what to save first.
            Column {
                visible: root.step !== null
                width: parent ? parent.width : implicitWidth
                spacing: Metrics.space2
                PentadText {
                    objectName: "settings-game-store-anticheat-help"
                    width: parent.width
                    text: root.step ? root.step.help : ""
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WordWrap
                }
                PentadButton {
                    objectName: "settings-game-store-anticheat-step"
                    readonly property bool busy: !!root.launch && typeof root.launch.anticheatStep === "string" && root.launch.anticheatStep !== ""
                    visible: !!root.step && root.step.action !== ""
                    anchors.right: parent.right
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    pending: busy
                    requestedEnabled: !busy && !root.services.preview
                    text: root.confirming ? root.t("Restart now?") : root.step ? root.step.label : ""
                    onClicked: root.takeStep()
                }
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
