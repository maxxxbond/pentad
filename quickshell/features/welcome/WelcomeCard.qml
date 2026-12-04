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
    readonly property real padding: Metrics.space6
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

    // ---- steps indicator and skip ----
    Row {
        id: dots
        objectName: "welcome-steps"
        x: card.padding
        y: card.padding + Math.round((Metrics.controlSmall - Metrics.space2) / 2)
        spacing: Metrics.space2
        Repeater {
            model: Welcome.steps.length
            delegate: Rectangle {
                required property int index
                width: index === card.stepIndex ? Metrics.space5 : Metrics.space2
                height: Metrics.space2
                radius: height / 2
                color: index <= card.stepIndex ? Theme.tokens.accent : Theme.tokens.layerTrack
                Behavior on width {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                    }
                }
            }
        }
    }
    PentadButton {
        objectName: "welcome-skip"
        visible: !card.last
        anchors.right: parent.right
        anchors.rightMargin: card.padding
        y: card.padding
        controlHeight: Metrics.controlSmall
        restFill: "transparent"
        ink: Theme.tokens.textMuted
        text: card.t("Skip")
        onClicked: card.finished(false)
    }

    // ---- the step ----
    PentadScrollView {
        id: scroll
        x: 0
        y: card.padding + Metrics.controlSmall + Metrics.space4
        width: parent.width
        height: footer.y - y - Metrics.space4
        contentWidth: availableWidth
        clip: true
        Column {
            id: body
            x: card.padding
            width: scroll.availableWidth - 2 * card.padding
            spacing: Metrics.space5

            PentadLogo {
                visible: card.step.id === "welcome" || card.step.id === "done"
                pixelSize: Metrics.logo * 2
                color: Theme.tokens.accent
            }
            Column {
                width: body.width
                spacing: Metrics.space2
                PentadText {
                    objectName: "welcome-title"
                    width: parent.width
                    role: "title"
                    font.weight: Font.DemiBold
                    text: card.t(card.step.title)
                }
                PentadText {
                    objectName: "welcome-lead"
                    width: parent.width
                    color: Theme.tokens.textMuted
                    lineHeight: 1.3
                    text: card.step.id === "welcome" ? card.t("Pentad gathers your desktop into five parts: your tools on the left, what is going on in the middle, quick tools for what is on screen on the right, and the control center in the right menu. A few choices now, and everything else waits in Settings.") : card.step.id === "look" ? card.t("Dark, light, or switching with the time of day. Apps that follow the system theme switch along.") : card.step.id === "widgets" ? card.t("Pick what each of the five parts shows. Change it, or add widgets from others, in Settings → Widgets.") : card.step.id === "keyboard" ? card.t("Add the layouts you type in and choose how to switch between them.") : card.step.id === "performance" ? card.t("Speed builds every bar menu ahead of time, so even the first open is instant. Save memory builds a menu as the pointer reaches the bar.") : card.step.id === "keys" ? card.t("Pentad is quickest from the keyboard. These four are worth remembering; Super + / shows the rest at any time.") : card.t("Tap Super to start. Settings are in the control center, behind the right side of the bar, and you can see this tour again from Settings → About.")
                }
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
            // Keys to know.
            Column {
                visible: card.step.id === "keys"
                width: body.width
                spacing: Metrics.space3
                Repeater {
                    model: Welcome.shortcuts
                    delegate: Item {
                        id: shortcutRow
                        required property var modelData
                        width: body.width
                        height: Metrics.controlMedium
                        Row {
                            id: caps
                            anchors.verticalCenter: parent.verticalCenter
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
                            x: Metrics.space6 * 4
                            width: parent.width - x
                            anchors.verticalCenter: parent.verticalCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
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
        height: Metrics.controlMedium
        PentadButton {
            objectName: "welcome-back"
            visible: card.stepIndex > 0
            anchors.left: parent.left
            controlHeight: Metrics.controlMedium
            restFill: "transparent"
            ink: Theme.tokens.textMuted
            text: card.t("Back")
            onClicked: card.go(card.stepIndex - 1)
        }
        Row {
            anchors.right: parent.right
            spacing: Metrics.space2
            PentadButton {
                objectName: "welcome-open-settings"
                visible: card.last
                controlHeight: Metrics.controlMedium
                restFill: "transparent"
                ink: Theme.tokens.textMuted
                text: card.t("Open Settings")
                onClicked: card.finished(true)
            }
            PentadButton {
                id: nextButton
                objectName: "welcome-next"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                text: card.last ? card.t("Start using Pentad") : card.stepIndex === 0 ? card.t("Get started") : card.t("Next")
                onClicked: card.last ? card.finished(false) : card.go(card.stepIndex + 1)
            }
        }
    }

    Keys.onEscapePressed: card.finished(false)
    Keys.onReturnPressed: nextButton.clicked()
}
