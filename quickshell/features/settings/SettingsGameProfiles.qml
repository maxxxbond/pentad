pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import "../../logic/game-graphics.mjs" as Graphics

// Settings → Games → Each game: one row per installed game (Spotlight's games source: Steam, Heroic,
// Lutris) and per profile of a game that is gone. A row names what differs from the defaults above;
// its chevron opens Upscaling, Frame limit, Latency, Replay length, Refresh rate, the voice chat and
// music levels, Screen and Full screen for that game, each starting at "Default". Most of the rest the
// shell applies itself while the game is open (services/GameHub.qml).
// Choices are stored in interface.gameProfiles through the settings controller, so they are validated
// and can be undone. The list of games is read when the panel is shown (services/GameLaunch.qml).
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var settings: Graphics.graphicsSettings(documents.interface || ({}))
    readonly property var profiles: settings.profiles
    readonly property var launch: services.gameLaunch || null
    readonly property bool loading: !!launch && launch.loadingGames
    property string expanded: ""
    readonly property var rows: Graphics.profileRows(launch ? launch.games : [], profiles)
    readonly property var fields: [
        {
            field: "upscale",
            label: t("Upscaling"),
            choices: upscaleChoices
        },
        {
            field: "fpsLimit",
            label: t("Frame limit"),
            choices: fpsChoices
        },
        {
            field: "lowLatency",
            label: t("Latency"),
            choices: latencyChoices
        },
        {
            field: "replayLength",
            label: t("Replay length"),
            choices: replayChoices
        },
        {
            field: "replayQuality",
            label: t("Replay quality"),
            choices: replayQualityChoices
        },
        {
            field: "refresh",
            label: t("Refresh rate"),
            choices: refreshChoices
        },
        {
            field: "voiceLevel",
            label: t("Voice chat"),
            choices: levelChoices
        },
        {
            field: "musicLevel",
            label: t("Music"),
            choices: levelChoices
        },
        {
            field: "screen",
            label: t("Screen"),
            choices: screenChoices
        },
        {
            field: "fullscreen",
            label: t("Full screen"),
            choices: fullscreenChoices
        }
    ]
    readonly property var entries: rows.reduce((list, game) => list.concat([
            {
                game: game,
                field: "",
                label: game.title,
                choices: []
            }
        ], expanded === game.key ? fields.map(field => Object.assign({
                game: game
            }, field)) : []), [])
    readonly property var item: ({
            key: "gameProfiles",
            kind: "select",
            document: "interface",
            path: "gameProfiles"
        })
    readonly property var qualityChoices: [
        {
            value: "off",
            label: t("Off")
        },
        {
            value: "ultra",
            label: t("Ultra quality")
        },
        {
            value: "quality",
            label: t("Quality")
        },
        {
            value: "balanced",
            label: t("Balanced")
        },
        {
            value: "performance",
            label: t("Performance")
        }
    ]
    readonly property var upscaleChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: settings.upscale ? qualityLabel(settings.quality) : t("Off")
            })
        }
    ].concat(qualityChoices)
    readonly property var fpsChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: fpsLabel(settings.fpsLimit)
            })
        }
    ].concat(Graphics.fpsLimits.map(limit => ({
                value: limit,
                label: fpsLabel(limit)
            })))
    readonly property var latencyChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: settings.lowLatency ? t("Low") : t("Normal")
            })
        },
        {
            value: true,
            label: t("Low")
        },
        {
            value: false,
            label: t("Normal")
        }
    ]
    readonly property int replayDefault: (documents.interface && documents.interface.replayLength) || 30
    readonly property var replayChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: Graphics.lengthText(replayDefault)
            })
        },
        {
            value: "off",
            label: t("Don't record")
        }
    ].concat(Graphics.replayLengths.map(length => ({
                value: length,
                label: Graphics.lengthText(length)
            })))
    readonly property string replayQualityDefault: (documents.interface && documents.interface.replayQuality) || "high"
    readonly property var replayQualityChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: t(Graphics.replayQualityLabels[replayQualityDefault] || "High")
            })
        }
    ].concat(Graphics.replayQualities.map(quality => ({
                value: quality,
                label: t(Graphics.replayQualityLabels[quality])
            })))
    readonly property var refreshChoices: [
        {
            value: "default",
            label: t("Default (unchanged)")
        },
        {
            value: "max",
            label: t("Fastest")
        }
    ].concat(Graphics.refreshChoices.filter(rate => rate !== "max").map(rate => ({
                value: rate,
                label: t("{hz} Hz", {
                    hz: rate
                })
            })))
    readonly property var levelChoices: [
        {
            value: "default",
            label: t("Default (unchanged)")
        }
    ].concat(Graphics.mixLevels.map(level => ({
                value: level,
                label: level === 0 ? t("Muted") : t("{percent}%", {
                    percent: level
                })
            })))
    // Every connected screen, and screens a profile names that are not connected now.
    readonly property var screenChoices: {
        const list = [
            {
                value: "default",
                label: t("Default ({value})", {
                    value: settings.screen || t("where the game opens")
                })
            },
            {
                value: "auto",
                label: t("Where the game opens")
            }
        ];
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            if (screens[i] && screens[i].name)
                list.push({
                    value: screens[i].name,
                    label: screens[i].name
                });
        }
        for (const key of Object.keys(profiles)) {
            const own = profiles[key].screen;
            if (Graphics.validOutput(own) && !list.some(choice => choice.value === own))
                list.push({
                    value: own,
                    label: t("{name} (not connected)", {
                        name: own
                    })
                });
        }
        return list;
    }
    readonly property var fullscreenChoices: [
        {
            value: "default",
            label: t("Default ({value})", {
                value: settings.fullscreen ? t("Always") : t("As the game opens")
            })
        },
        {
            value: true,
            label: t("Always")
        },
        {
            value: false,
            label: t("As the game opens")
        }
    ]
    objectName: "settings-panel-game-profiles"
    implicitHeight: column.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function qualityLabel(value) {
        const choice = qualityChoices.find(entry => entry.value === value);
        return choice ? choice.label : value;
    }
    function fpsLabel(limit) {
        return limit > 0 ? t("{fps} FPS", {
            fps: limit
        }) : t("Off");
    }
    function summary(key) {
        return Graphics.profileSummary(profiles[key]).map(part => t(part.text, part.args)).join(" · ");
    }
    function choiceIndex(choices, key, field) {
        const own = profiles[key] && profiles[key][field] !== undefined ? profiles[key][field] : "default";
        return Math.max(0, choices.findIndex(choice => choice.value === own));
    }
    function choose(key, field, value) {
        if (services.settings)
            services.settings.commit(root.item, Graphics.withGameProfile(root.profiles, key, field, value));
    }
    Component.onCompleted: if (launch)
        launch.loadGames()

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            visible: root.rows.length === 0
            width: column.width
            label: root.loading ? root.t("Looking for games") : root.t("No games found")
            helpText: root.loading ? "" : root.t("Games installed through Steam, Heroic or Lutris appear here.")
            PentadProgressRing {
                accessibleName: root.t("Looking for games")
                visible: root.loading
                running: visible
            }
        }
        // One flat list, so every row sits on the section card with its separator: each game, and
        // under the open one its three fields.
        Repeater {
            model: root.entries
            delegate: SettingsRow {
                id: entry
                required property var modelData
                readonly property var game: modelData.game
                readonly property bool isGame: modelData.field === ""
                readonly property bool open: root.expanded === game.key
                objectName: isGame ? "settings-game-profile-" + game.key : "settings-game-profile-" + modelData.field + "-" + game.key
                width: column.width
                label: isGame ? game.title : modelData.label
                helpText: isGame && !game.installed ? root.t("Not installed any more. Reset removes its profile.") : ""
                modified: isGame ? !!root.profiles[game.key] : !!root.profiles[game.key] && root.profiles[game.key][modelData.field] !== undefined
                onResetRequested: {
                    if (!entry.isGame) {
                        root.choose(entry.game.key, entry.modelData.field, "default");
                    } else if (root.services.settings) {
                        const next = Object.assign({}, root.profiles);
                        delete next[entry.game.key];
                        root.services.settings.commit(root.item, next);
                    }
                }
                Row {
                    visible: entry.isGame
                    spacing: Metrics.space2
                    layoutDirection: Qt.RightToLeft
                    width: parent ? parent.width : implicitWidth
                    PentadButton {
                        objectName: "settings-game-profile-open-" + entry.game.key
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        chevron: entry.open ? "up" : "down"
                        accessibleName: root.t("Settings for {game}", {
                            game: entry.game.title
                        })
                        onClicked: root.expanded = entry.open ? "" : entry.game.key
                    }
                    // What differs from the defaults; nothing for a game that follows them.
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: entry.isGame && root.profiles[entry.game.key] ? root.summary(entry.game.key) : ""
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                    }
                }
                PentadComboBox {
                    id: box
                    visible: !entry.isGame
                    width: box.parent ? box.parent.width : 160
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: entry.isGame ? [] : entry.modelData.choices
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: entry.isGame ? -1 : root.choiceIndex(entry.modelData.choices, entry.game.key, entry.modelData.field)
                    accessibleName: root.t("{setting} for {game}", {
                        setting: entry.modelData.label,
                        game: entry.game.title
                    })
                    enabled: !!root.services.settings && !root.services.safeMode
                    onActivated: function (index) {
                        root.choose(entry.game.key, entry.modelData.field, entry.modelData.choices[index].value);
                        box.currentIndex = Qt.binding(() => root.choiceIndex(entry.modelData.choices, entry.game.key, entry.modelData.field));
                    }
                }
            }
        }
    }
}
