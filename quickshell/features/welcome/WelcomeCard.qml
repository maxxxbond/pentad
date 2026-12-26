pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import qs.components
import qs.theme
import qs.features.settings
import "../../logic/welcome.mjs" as Welcome
import "../../logic/settings-catalog.mjs" as Catalog
import "../../logic/settings-bindings.mjs" as Bindings
import "../../logic/keybinds.mjs" as KeybindsLogic
import "../../logic/telemetry.mjs" as Telemetry
import "../../logic/settings-system.mjs" as SystemText
import "../../logic/menu-prebuild.mjs" as MenuPrebuild

// The welcome tour's card: a step indicator, one step at a time and Back / Next below. The settings
// on each step are the Settings window's own fields, saved through the settings controller as soon
// as they change, so leaving the tour early keeps what was already chosen.
ContinuousSurface {
    id: card
    required property var services
    readonly property var settings: services.settings
    readonly property int stepIndex: Welcome.clampStep(settings ? settings.welcomeStep : 0)
    readonly property var step: Welcome.steps[stepIndex]
    readonly property bool last: stepIndex === Welcome.steps.length - 1
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property real padding: width < 480 ? Metrics.space4 : Metrics.space6
    readonly property string superIcon: {
        const cheatsheet = card.services.cheatsheet;
        const file = KeybindsLogic.superLogoFile(cheatsheet && cheatsheet.superKeyLogo ? cheatsheet.superKeyLogo : "pentad");
        return file !== "" ? Qt.resolvedUrl("../../assets/icons/keys/" + file) : "";
    }

    // The speed-or-memory step: the memory this computer has decides the recommended bar menu mode,
    // and the step starts on it once. A later pick, here or in Settings, is the user's.
    property real installedMemory: 0
    readonly property string recommendedMenus: MenuPrebuild.recommendedMode(installedMemory)
    property bool menusRecommended: false
    readonly property bool memoryKnown: installedMemory > 0
    FileView {
        id: meminfo
        path: card.step.id === "performance" && !card.memoryKnown ? "/proc/meminfo" : ""
        watchChanges: false
        printErrors: false
        onLoaded: {
            const usage = Telemetry.memoryUsage(meminfo.text());
            card.installedMemory = usage ? SystemText.installedMemory(usage.total) : 0;
            card.recommendMenus();
        }
    }
    function recommendMenus() {
        if (menusRecommended || !memoryKnown || !settings)
            return;
        menusRecommended = true;
        const item = Welcome.stepItems({
            items: ["barMenus"]
        }, Catalog.pages)[0];
        if (item && Bindings.readValue(card.documents, item) !== recommendedMenus)
            card.settings.commit(item, recommendedMenus);
    }

    signal finished(bool openSettings)
    signal appsRequested

    function t(source, args) {
        return card.services.text(source, args);
    }
    function go(index) {
        card.settings.welcomeStep = Welcome.clampStep(index);
    }
    // A field shows when it has no condition or its condition holds, as on a settings page.
    function shown(item) {
        const rule = item.visibleWhen;
        if (!rule)
            return true;
        const other = Welcome.stepItems({
            items: [rule.key]
        }, Catalog.pages)[0];
        return !!other && Bindings.readValue(card.documents, other) === rule.equals;
    }

    objectName: "welcome-card"
    implicitWidth: Metrics.welcomeCardWidth
    implicitHeight: Metrics.welcomeCardHeight
    fill: Theme.tokens.surface
    extent: Metrics.radiusPopover
    castsShadow: true
    Accessible.role: Accessible.Dialog
    Accessible.name: card.t(card.step.title)

    // A readable position and a single title stay with the step when its contents scroll.
    Item {
        id: progress
        x: card.padding; y: card.padding
        width: Math.max(0, card.width - 2 * card.padding)
        height: Metrics.controlSmall
        PentadText {
            id: countLabel
            objectName: "welcome-step-count"
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, progress.width - (skip.visible ? skip.width + Metrics.space2 : 0)))
            text: card.t("Step {current} of {total}", { current: card.stepIndex + 1, total: Welcome.steps.length })
            role: "caption"; font.weight: Font.Medium
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap; elide: Text.ElideRight
        }
        Row {
            objectName: "welcome-steps"
            x: countLabel.width + Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            visible: x + implicitWidth <= progress.width - (skip.visible ? skip.width + Metrics.space2 : 0)
            Accessible.ignored: true
            Repeater {
                model: Welcome.steps.length
                delegate: Rectangle {
                    required property int index
                    width: Metrics.space2; height: Metrics.space1; radius: height / 2
                    color: index <= card.stepIndex ? Theme.tokens.accent : Theme.tokens.layerTrack
                    Behavior on color { ColorAnimation { duration: Motion.state } }
                }
            }
        }
        PentadButton {
            id: skip
            objectName: "welcome-skip"
            visible: !card.last
            anchors.right: parent.right
            controlHeight: Metrics.controlSmall
            restFill: "transparent"; ink: Theme.tokens.textMuted
            text: card.t("Skip")
            onClicked: card.finished(false)
        }
    }
    Item {
        id: stepHeading
        x: progress.x; y: progress.y + progress.height + Metrics.space2
        width: progress.width
        height: Math.max(mark.visible ? mark.height : 0, heading.implicitHeight)
        PentadLogo {
            id: mark
            visible: card.step.id === "welcome" || card.step.id === "done"
            anchors.verticalCenter: parent.verticalCenter
            pixelSize: Metrics.controlMedium
            color: Theme.tokens.accent
            Accessible.ignored: true
        }
        PentadText {
            id: heading
            objectName: "welcome-title"
            x: mark.visible ? mark.width + Metrics.space3 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, stepHeading.width - x)
            role: "title"; font.weight: Font.DemiBold
            text: card.t(card.step.title)
            Accessible.role: Accessible.Heading
        }
    }

    // ---- the step ----
    PentadScrollView {
        id: scroll
        x: 0
        y: stepHeading.y + stepHeading.height + Metrics.space3
        width: parent.width
        height: Math.max(0, footer.y - y - Metrics.space4)
        contentWidth: availableWidth
        clip: true
        Column {
            id: body
            x: card.padding
            width: Math.max(0, scroll.availableWidth - 2 * card.padding)
            spacing: Metrics.space5

            PentadText {
                // The four key rows already explain themselves, including how to see every shortcut.
                visible: card.step.id !== "keys"
                objectName: "welcome-lead"
                width: parent.width
                color: Theme.tokens.textMuted
                lineHeight: 1.3
                text: card.step.id === "welcome" ? card.t("Choose your language, look and widgets. You can change them later in Settings.") : card.step.id === "look" ? card.t("Dark, light, or switching with the time of day. Apps that follow the system theme switch along.") : card.step.id === "widgets" ? card.t("Pick what each of the five parts shows. Change it, or add widgets from others, in Settings → Widgets.") : card.step.id === "keyboard" ? card.t("Add the layouts you type in and choose how to switch between them.") : card.step.id === "performance" ? card.t("Speed builds every bar menu ahead of time, so even the first open is instant. Save memory builds a menu as the pointer reaches the bar.") : card.step.id === "apps" ? card.t("Pick the apps you want to use. Pentad installs what is missing and makes them your defaults. Rows left as they are change nothing.") : card.step.id === "features" ? card.t("Everything here is part of Pentad. What still needs setup on this computer comes first.") : card.t("Tap Super to start. Settings are in the control center, behind the right side of the bar, and you can see this tour again from Settings → About.")
            }

            // The keyboard step's layouts come first: that is what the step is about.
            Loader {
                width: body.width
                active: card.step.panel !== undefined
                visible: active
                sourceComponent: SettingsInputPanel {
                    services: card.services
                    panel: card.step.panel
                }
            }

            // The widgets of the five sections.
            Loader {
                width: body.width
                active: card.step.id === "widgets"
                visible: active
                sourceComponent: WelcomeWidgets {
                    services: card.services
                }
            }

            // A shell, terminal, browser, file manager and media player to install or make the default.
            Loader {
                width: body.width
                active: card.step.id === "apps"
                visible: active
                sourceComponent: SettingsRecommendedApps {
                    services: card.services
                }
            }

            // Every feature, and what this computer still lacks for it.
            Loader {
                width: body.width
                active: card.step.id === "features"
                visible: active
                sourceComponent: SettingsSetupCheck {
                    services: card.services
                }
            }

            // Games come last: their install opens a terminal, which the tour would cover.
            SettingsRowCard {
                id: gamesCard
                visible: card.last
                width: body.width
                SettingsRow {
                    objectName: "welcome-games"
                    width: gamesCard.width
                    label: card.t("Do you play games?")
                    PentadButton {
                        objectName: "welcome-games-open"
                        anchors.right: parent ? parent.right : undefined
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        text: card.t("Set up games")
                        onClicked: card.appsRequested()
                    }
                }
            }

            // Settings fields of this step, in one card.
            SettingsSection {
                id: fields
                readonly property var items: Welcome.stepItems(card.step, Catalog.pages).filter(item => card.shown(item))
                visible: items.length > 0
                width: body.width
                Repeater {
                    model: fields.items
                    delegate: SettingsField {
                        required property var modelData
                        width: fields.width
                        item: modelData
                        controller: card.settings
                        documents: card.documents
                        services: card.services
                    }
                }
            }
            PentadText {
                objectName: "welcome-menus-recommendation"
                visible: card.step.id === "performance" && card.memoryKnown
                width: body.width
                color: Theme.tokens.textMuted
                text: card.t(card.recommendedMenus === "memory" ? "Save memory is recommended for this computer: it has {memory} of memory." : "Speed is recommended for this computer: it has {memory} of memory.", {
                    memory: SystemText.formatBytes(card.installedMemory, card.t)
                })
            }
            // The same four keys stay discoverable in narrow windows and longer translations.
            Column {
                id: shortcuts
                visible: card.step.id === "keys"
                width: body.width
                spacing: Metrics.space3
                Repeater {
                    model: Welcome.shortcuts
                    delegate: Item {
                        id: shortcutRow
                        required property var modelData
                        width: body.width
                        readonly property bool stacked: Welcome.stackShortcutRow(width, caps.implicitWidth, Metrics.space4)
                        height: stacked ? caps.implicitHeight + Metrics.space1 + actionLabel.implicitHeight
                            : Math.max(Metrics.controlMedium, actionLabel.implicitHeight)
                        objectName: "welcome-shortcut-" + modelData.keys.join("-")
                        Row {
                            id: caps
                            y: shortcutRow.stacked ? 0 : (shortcutRow.height - height) / 2
                            spacing: Metrics.space1
                            Repeater {
                                model: shortcutRow.modelData.keys
                                delegate: PentadKeycap {
                                    required property string modelData
                                    readonly property bool logo: modelData === "Super" && card.superIcon !== ""
                                    size: Metrics.controlSmall
                                    width: logo ? size + Metrics.space2 : Math.max(size, Math.ceil(legend.implicitWidth) + 2 * Metrics.space2)
                                    text: modelData
                                    icon: logo ? card.superIcon : ""
                                }
                            }
                        }
                        PentadText {
                            id: actionLabel
                            x: shortcutRow.stacked ? 0 : Math.max(Metrics.space6 * 4, caps.implicitWidth + Metrics.space4)
                            y: shortcutRow.stacked ? caps.height + Metrics.space1 : (shortcutRow.height - height) / 2
                            width: Math.max(0, parent.width - x)
                            wrapMode: Text.Wrap
                            text: card.t(shortcutRow.modelData.label)
                        }
                    }
                }
            }
        }
    }

    // ---- back and next ----
    Item {
        id: footer
        x: card.padding
        y: card.height - card.padding - height
        width: card.width - 2 * card.padding
        readonly property bool stacked: card.last && backButton.implicitWidth + settingsButton.implicitWidth
            + nextButton.implicitWidth + 2 * Metrics.space2 > width
        height: stacked ? 2 * Metrics.controlMedium + Metrics.space2 : Metrics.controlMedium
        PentadButton {
            id: backButton
            objectName: "welcome-back"
            visible: card.stepIndex > 0
            controlHeight: Metrics.controlMedium
            restFill: "transparent"; ink: Theme.tokens.textMuted
            text: card.t("Back")
            onClicked: card.go(card.stepIndex - 1)
        }
        PentadButton {
            id: settingsButton
            objectName: "welcome-open-settings"
            visible: card.last
            x: footer.stacked ? footer.width - width : nextButton.x - Metrics.space2 - width
            width: footer.stacked ? Math.min(implicitWidth, Math.max(0, footer.width - backButton.width - Metrics.space2)) : implicitWidth
            controlHeight: Metrics.controlMedium
            restFill: "transparent"; ink: Theme.tokens.textMuted
            text: card.t("Open Settings")
            onClicked: card.finished(true)
        }
        PentadButton {
            id: nextButton
            objectName: "welcome-next"
            x: footer.width - width
            y: footer.stacked ? Metrics.controlMedium + Metrics.space2 : 0
            width: footer.stacked ? footer.width : implicitWidth
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceOverlay
            text: card.last ? card.t("Start using Pentad") : card.stepIndex === 0 ? card.t("Get started") : card.t("Next")
            onClicked: card.last ? card.finished(false) : card.go(card.stepIndex + 1)
        }

    }

    Keys.onEscapePressed: card.finished(false)
    Keys.onReturnPressed: nextButton.clicked()
}
