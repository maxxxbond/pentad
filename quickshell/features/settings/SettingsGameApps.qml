pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/game-mode.mjs" as Games

// Settings → Games → Which apps are games: one row per app with a rule, per game met this session
// and per app open now, each with Automatic, Game or Not a game. Automatic leaves the answer to
// Pentad (Steam, Gamescope, the window's content type, the app's category). A choice is stored in
// interface.gameRules through the settings controller, so it is validated and can be undone.
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var rules: documents.interface && documents.interface.gameRules ? documents.interface.gameRules : ({})
    readonly property var gameMode: services.gameMode || null
    readonly property var apps: Games.knownGames((gameMode ? gameMode.seen : []).concat(gameMode ? gameMode.openApps : []), rules)
    readonly property var choices: [
        {
            value: "auto",
            label: t("Automatic")
        },
        {
            value: "game",
            label: t("Game")
        },
        {
            value: "never",
            label: t("Not a game")
        }
    ]
    readonly property var item: ({
            key: "gameRules",
            kind: "select",
            document: "interface",
            path: "gameRules"
        })
    objectName: "settings-panel-game-apps"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function choose(key, rule) {
        if (!services.settings)
            return;
        services.settings.commit(root.item, Games.withGameRule(root.rules, key, rule));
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
        SettingsRow {
            visible: root.apps.length === 0
            width: rows.width
            label: root.t("No apps yet")
            helpText: root.t("Open the game, then come back here to mark it.")
        }
        Repeater {
            model: root.apps
            delegate: SettingsRow {
                id: appRow
                required property var modelData
                width: rows.width
                label: modelData.name
                helpText: modelData.rule === "game" ? root.t("Always treated as a game.") : modelData.rule === "never" ? root.t("Never treated as a game.") : ""
                modified: modelData.rule !== "auto"
                PentadComboBox {
                    id: ruleBox
                    objectName: "settings-game-rule-" + appRow.modelData.key
                    width: ruleBox.parent ? ruleBox.parent.width : 160
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: root.choices
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: Math.max(0, root.choices.findIndex(choice => choice.value === appRow.modelData.rule))
                    accessibleName: root.t("Game rule for {app}", {
                        app: appRow.modelData.name
                    })
                    enabled: !!root.services.settings && !root.services.safeMode
                    onActivated: function (index) {
                        root.choose(appRow.modelData.key, root.choices[index].value);
                        ruleBox.currentIndex = Qt.binding(() => Math.max(0, root.choices.findIndex(choice => choice.value === appRow.modelData.rule)));
                    }
                }
            }
        }
    }
}
