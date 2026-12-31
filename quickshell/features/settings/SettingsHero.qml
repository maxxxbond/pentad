pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings
import "../../logic/game-library.mjs" as Library

// The accent card at the top of a Settings page (`hero` in the catalog): the page's main thing,
// large. Sound shows the active output or microphone, Power the battery, Bar a live preview of the bar
// Spotlight what a search looks like, and Wallpaper & appearance the screens with their wallpapers. Ink on the card is onAccent; secondary text and the
// translucent wells are shares of it, so the card follows any accent.
ContinuousSurface {
    id: root
    required property var services
    required property string kind
    property string tabId: ""
    property var documents: ({})
    readonly property real pad: Metrics.space5
    readonly property color ink: Theme.tokens.onAccent
    readonly property color inkMuted: Qt.alpha(Theme.tokens.onAccent, 0.72)
    readonly property color well: Qt.alpha(Theme.tokens.onAccent, Metrics.stateSelected + Metrics.stateHover)
    objectName: "settings-hero-" + kind
    fill: Theme.tokens.accent
    extent: Metrics.radiusPopover
    implicitHeight: loader.item ? loader.item.implicitHeight + 2 * pad : 0
    visible: loader.item !== null

    function t(source, args) { return services.text(source, args); }
    function layoutValue(path, fallback) {
        const value = Bindings.readValue(root.documents, { document: "layout", path: path, default: fallback });
        return value === undefined ? fallback : value;
    }

    Loader {
        id: loader
        x: root.pad
        y: root.pad
        width: root.width - 2 * root.pad
        sourceComponent: root.kind === "sound" ? soundHero
            : root.kind === "power" ? powerHero
            : root.kind === "bar" ? barHero
            : root.kind === "spotlight" ? spotlightHero
            : root.kind === "game-hub" ? gameHubHero
            : root.kind === "desktop" ? desktopHero : null
    }

    // Wallpaper & appearance: the screens with their wallpapers and the interface colours.
    Component {
        id: desktopHero
        SettingsDesktopHero {
            services: root.services
            ink: root.ink
            inkMuted: root.inkMuted
            well: root.well
        }
    }

    // A round translucent well with a glyph: the device on the left of a hero.
    component Disc: Rectangle {
        property string glyph: ""
        width: Metrics.space6 + Metrics.space4
        height: width
        radius: width / 2
        color: root.well
        PentadIcon {
            anchors.centerIn: parent
            source: parent.glyph !== "" ? Qt.resolvedUrl("../../assets/icons/" + parent.glyph) : ""
            pixelSize: Metrics.exposedIcon
            color: root.ink
        }
    }

    // Disc, a small caption and a title on the left; a large number with its unit on the right.
    component Headline: Item {
        id: headline
        property string glyph: ""
        property string caption: ""
        property string title: ""
        property string number: ""
        property string unit: ""
        width: parent ? parent.width : 0
        implicitHeight: disc.height
        Disc {
            id: disc
            glyph: headline.glyph
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: disc.width + Metrics.space4
            width: Math.max(0, headline.width - x - numberRow.width - Metrics.space4)
            PentadText {
                width: parent.width
                text: headline.caption
                textFormat: Text.PlainText
                role: "caption"
                color: root.inkMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadText {
                objectName: "settings-hero-title"
                width: parent.width
                text: headline.title
                textFormat: Text.PlainText
                role: "title"
                font.weight: Font.DemiBold
                color: root.ink
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
        Row {
            id: numberRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: headline.number !== ""
            spacing: Metrics.space1
            PentadText {
                id: bigNumber
                objectName: "settings-hero-number"
                text: headline.number
                textFormat: Text.PlainText
                font.pixelSize: Metrics.textHero
                font.weight: Font.Normal
                font.features: { "tnum": 1 }
                color: root.ink
            }
            PentadText {
                anchors.baseline: bigNumber.baseline
                text: headline.unit
                textFormat: Text.PlainText
                role: "title"
                color: root.inkMuted
            }
        }
    }

    Component {
        id: soundHero
        Column {
            id: sound
            readonly property var audio: root.services.audio || null
            readonly property var audioState: audio ? audio.state : ({ kind: "unavailable" })
            readonly property bool microphone: root.tabId === "microphone"
            readonly property string side: microphone ? "input" : "output"
            readonly property var device: audioState.kind === "ready" ? audioState.value[side] : null
            readonly property bool muted: !!device && device.muted
            readonly property string microphoneIcon: muted ? "material/media/mic-off-symbolic.svg"
                : "material/media/mic-symbolic.svg"
            readonly property real level: device ? (device.requestedVolume !== undefined ? device.requestedVolume : device.volume) : 0
            spacing: Metrics.space4
            Headline {
                glyph: sound.microphone ? sound.microphoneIcon
                    : sound.device ? sound.device.icon : "material/volume-up-symbolic.svg"
                caption: root.t(sound.microphone ? "Microphone" : "Output")
                title: sound.device ? sound.device.shortLabel
                    : root.t(sound.microphone ? "No input devices" : "No output devices")
                number: sound.device ? String(Math.round(sound.level * 100)) : ""
                unit: "%"
            }
            Item {
                width: parent.width
                height: Metrics.controlLarge
                PentadButton {
                    id: muteButton
                    objectName: "settings-hero-mute"
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: Metrics.controlLarge
                    controlHeight: Metrics.controlLarge
                    restFill: root.well
                    ink: root.ink
                    iconSource: Qt.resolvedUrl("../../assets/icons/" + (sound.microphone ? sound.microphoneIcon
                        : sound.muted ? "material/volume-off-symbolic.svg" : "material/volume-up-symbolic.svg"))
                    accessibleName: sound.microphone ? root.t(sound.muted ? "Unmute microphone" : "Mute microphone")
                        : root.t(sound.muted ? "Unmute" : "Mute")
                    requestedEnabled: !!sound.device
                    onClicked: sound.audio.setMuted(sound.side, !sound.muted)
                }
                PentadSlider {
                    objectName: "settings-hero-volume"
                    x: muteButton.width + Metrics.space4
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: Metrics.controlSmall
                    onAccent: true
                    from: 0
                    to: 1
                    value: sound.level
                    valueKnown: !!sound.device
                    unknownDescription: root.t("Unknown")
                    muted: sound.muted
                    enabled: !!sound.device
                    accessibleName: root.t(sound.microphone ? "Microphone volume" : "Volume")
                    onMoved: sound.audio.setVolume(sound.side, value)
                }
            }
        }
    }

    Component {
        id: powerHero
        Column {
            id: power
            readonly property var batteryState: root.services.power ? root.services.power.batteryState : ({ kind: "unavailable" })
            readonly property var battery: batteryState.kind === "ready" ? batteryState.value.battery : null
            readonly property bool known: !!battery && Number.isFinite(battery.percent)
            spacing: Metrics.space4
            Headline {
                glyph: power.battery && power.battery.state === "charging" ? "tabler/battery-charging-symbolic.svg"
                    : power.battery ? "tabler/battery-symbolic.svg" : "tabler/plug-connected-symbolic.svg"
                caption: root.t("Battery")
                title: !power.battery ? root.t("No battery")
                    : power.battery.state === "charging" ? root.t("Charging")
                    : power.battery.state === "full" ? root.t("Fully charged")
                    : power.battery.state === "discharging" ? root.t("On battery") : root.t("Unknown")
                number: power.known ? String(Math.round(power.battery.percent)) : ""
                unit: "%"
            }
            Rectangle {
                visible: power.known
                width: parent.width
                height: Metrics.space2
                radius: height / 2
                color: root.well
                Rectangle {
                    width: power.known ? parent.width * power.battery.percent / 100 : 0
                    height: parent.height
                    radius: height / 2
                    color: root.ink
                }
            }
        }
    }

    // The Games settings live in the game hub, beside what they change. This hero opens the hub
    // or the settings sheet of one of its tabs.
    Component {
        id: gameHubHero
        Column {
            id: hub
            readonly property var replayService: root.services.instantReplay || null
            readonly property var tabLabels: ({ now: "Now", games: "Games", replays: "Replays", stats: "Stats" })
            readonly property var hubWeek: Library.weekStats(root.services.gameHub ? root.services.gameHub.playTime : ({ games: {} }),
                Library.dayOf(new Date()))
            readonly property bool gameMode: Bindings.readValue(root.documents, { document: "interface", path: "gameMode", default: true }) === true
            readonly property bool replay: Bindings.readValue(root.documents, { document: "interface", path: "replayBuffer", default: false }) === true
            spacing: Metrics.space4
            Headline {
                glyph: "material/activity/sports-esports-symbolic.svg"
                caption: root.t("Game hub")
                title: (hub.gameMode ? root.t("Game mode on") : root.t("Game mode off")) + " · "
                    + (hub.replay ? root.t("Instant replay on") : root.t("Instant replay off"))
                number: String(Math.round(hub.hubWeek.total / 360) / 10)
                unit: root.t("h this week")
            }
            PentadButton {
                objectName: "settings-hero-open-hub"
                controlHeight: Metrics.controlLarge
                restFill: root.well
                ink: root.ink
                text: root.t("Open game hub")
                requestedEnabled: !!hub.replayService
                onClicked: root.services.settings.runAction("gamehub.open")
            }
            Flow {
                width: hub.width
                visible: !!hub.replayService
                spacing: Metrics.space2
                Repeater {
                    model: hub.replayService ? Library.HUB_TABS : []
                    delegate: PentadButton {
                        id: shortcut
                        required property string modelData
                        objectName: "settings-hero-hub-" + modelData
                        controlHeight: Metrics.controlSmall
                        restFill: root.well
                        ink: root.ink
                        text: root.t(hub.tabLabels[modelData])
                        accessibleName: root.t("Open {name} settings", { name: shortcut.text })
                        onClicked: hub.replayService.openHubSettings(modelData)
                    }
                }
            }
        }
    }

    // The bar itself in miniature, drawn from the layout settings: it changes as they change.
    Component {
        id: barHero
        Column {
            id: bar
            readonly property bool workspaces: root.layoutValue("showWorkspaces", true) === true
            readonly property int workspaceCount: Number(root.layoutValue("workspaceCount", 5))
            readonly property bool title: root.layoutValue("showActiveTitle", true) === true
            readonly property bool batteryPercent: root.layoutValue("showBatteryPercent", false) === true
            readonly property bool twelveHour: root.layoutValue("clockFormat", "24h") === "12h"
            readonly property bool seconds: root.layoutValue("showSeconds", false) === true
            readonly property string date: String(root.layoutValue("clockDate", "day-month"))
            readonly property bool stacked: root.layoutValue("clockLayout", "stacked") === "stacked"
            readonly property int barHeight: Number(root.layoutValue("barHeight", 40))
            readonly property int clockSize: Number(root.layoutValue("clockSize", 18))
            spacing: Metrics.space3
            PentadText {
                text: root.t("Live preview")
                textFormat: Text.PlainText
                role: "caption"
                color: root.inkMuted
            }
            ContinuousSurface {
                id: strip
                objectName: "settings-hero-bar"
                width: parent.width
                height: bar.barHeight
                fill: Theme.tokens.surface
                extent: Metrics.radiusCard
                Row {
                    x: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space3
                    Row {
                        visible: bar.workspaces
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space1
                        Repeater {
                            model: bar.workspaces ? bar.workspaceCount : 0
                            delegate: Rectangle {
                                required property int index
                                width: index === 1 ? Metrics.space6 : Metrics.space5
                                height: Metrics.space5
                                radius: height / 2
                                color: index === 1 ? Theme.tokens.accent : Theme.tokens.surfaceRaised
                                PentadText {
                                    anchors.centerIn: parent
                                    text: String(parent.index + 1)
                                    role: "caption"
                                    color: parent.index === 1 ? Theme.tokens.onAccent : Theme.tokens.textMuted
                                }
                            }
                        }
                    }
                    PentadText {
                        visible: bar.title
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.t("Files — Pictures")
                        textFormat: Text.PlainText
                        color: Theme.tokens.text
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space3
                    Repeater {
                        model: ["tabler/wifi-symbolic.svg", "tabler/volume-symbolic.svg", "tabler/battery-2-symbolic.svg"]
                        delegate: PentadIcon {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            source: Qt.resolvedUrl("../../assets/icons/" + modelData)
                            pixelSize: Metrics.panelIcon
                            color: Theme.tokens.text
                        }
                    }
                    PentadText {
                        visible: bar.batteryPercent
                        anchors.verticalCenter: parent.verticalCenter
                        text: "82%"
                        color: Theme.tokens.text
                        font.features: { "tnum": 1 }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        PentadText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: (bar.twelveHour ? "1:18" : "13:18") + (bar.seconds ? ":42" : "") + (bar.twelveHour ? " PM" : "")
                                + (!bar.stacked && bar.date !== "none" ? "  " + (bar.date === "day-month" ? "03.12" : "12/03") : "")
                            font.pixelSize: bar.stacked ? Metrics.textBody : bar.clockSize
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                            color: Theme.tokens.text
                        }
                        PentadText {
                            visible: bar.stacked && bar.date !== "none"
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: bar.date === "day-month" ? "03.12" : "12/03"
                            role: "caption"
                            font.features: { "tnum": 1 }
                            color: Theme.tokens.textMuted
                        }
                    }
                }
            }
        }
    }

    // A search as Spotlight shows it, so the switches below have something to point at.
    Component {
        id: spotlightHero
        ContinuousSurface {
            id: demo
            readonly property var rows: [
                { glyph: "tabler/gauge-symbolic.svg", title: "84", detail: root.t("Calculator · Enter copies"), selected: true },
                { glyph: "spotlight/apps.svg", title: root.t("Files"), detail: root.t("App"), selected: false },
                { glyph: "spotlight/folder.svg", title: "pentad", detail: root.t("Recent project") + " · ~/Projects", selected: false },
            ]
            width: parent ? parent.width : 0
            implicitHeight: query.height + list.implicitHeight + Metrics.space2
            fill: Theme.tokens.surface
            extent: Metrics.radiusCard
            Item {
                id: query
                width: parent.width
                height: Metrics.settingsRowMinHeight + Metrics.space1
                PentadIcon {
                    x: Metrics.space4
                    anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl("../../assets/icons/material/media/search-symbolic.svg")
                    pixelSize: Metrics.exposedIcon
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    x: Metrics.space4 + Metrics.exposedIcon + Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    text: "12*7"
                    role: "section"
                    color: Theme.tokens.text
                }
            }
            Column {
                id: list
                x: Metrics.space2
                y: query.height
                width: parent.width - 2 * Metrics.space2
                Repeater {
                    model: demo.rows
                    delegate: ContinuousSurface {
                        id: result
                        required property var modelData
                        width: list.width
                        height: Metrics.settingsRowMinHeight
                        fill: modelData.selected ? Qt.alpha(Theme.tokens.accent, Metrics.stateSelected) : "transparent"
                        extent: Metrics.radiusTag
                        clipContent: false
                        Rectangle {
                            id: glyphWell
                            x: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            width: Metrics.controlSmall
                            height: width
                            radius: Metrics.radiusTag
                            color: result.modelData.selected ? Theme.tokens.accent : Theme.tokens.surfaceRaised
                            PentadIcon {
                                anchors.centerIn: parent
                                source: Qt.resolvedUrl("../../assets/icons/" + result.modelData.glyph)
                                pixelSize: Metrics.panelIcon
                                color: result.modelData.selected ? Theme.tokens.onAccent : Theme.tokens.textMuted
                            }
                        }
                        Row {
                            x: glyphWell.x + glyphWell.width + Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Metrics.space3
                            PentadText {
                                id: resultTitle
                                text: result.modelData.title
                                textFormat: Text.PlainText
                                font.weight: Font.Medium
                                color: Theme.tokens.text
                            }
                            PentadText {
                                text: result.modelData.detail
                                textFormat: Text.PlainText
                                role: "caption"
                                color: Theme.tokens.textMuted
                                anchors.baseline: resultTitle.baseline
                            }
                        }
                    }
                }
            }
        }
    }
}
