import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings
import "../../logic/settings-schema.mjs" as Schema
import "../../logic/pentads.mjs" as Pentads
import "../../logic/wallpaper.mjs" as WallpaperRules
import "../../logic/settings-color.mjs" as ColorLogic
import "../../logic/language-picker.mjs" as LanguagePicker
import "../../logic/theme.mjs" as ThemeLogic

SettingsRow {
    id: field
    required property var item
    required property var controller
    property var documents: ({})
    property var services: null
    // The section heading's trailing slot (SettingsSection.accessorySlot), for a device panel's power switch.
    property Item headerSlot: null
    objectName: "settings-field-" + (item && item.key !== undefined ? String(item.key) : "")

    readonly property string control: item.control || "value"
    readonly property bool isAction: control === "button" || control === "link"
    // Editors that own the whole page width and bring their own chrome.
    readonly property bool fullBleed: Schema.fullBleedControls.indexOf(control) >= 0
    wideControl: isAction || control === "cards" || control === "palettes" || control === "pentads" || control === "framePreview"
        || control === "list" || control === "chips" || control === "toggleChips" || control === "steps" || control === "costCards" || control === "dayBand" || fullBleed
        || (control === "options" && Array.isArray(displayed))
    bare: fullBleed
    labelOnFirstLine: control === "color"
    readonly property var confirmed: item.document ? Bindings.readValue(documents, item) : item.default
    readonly property var displayed: hasDesired ? desired : confirmed
    property var desired: undefined
    property bool hasDesired: false
    property string requestId: ""
    property bool failed: false
    readonly property bool blocked: controller.pendingId !== ""
    readonly property string labelText: t(item.label, item.labelArgs)
    readonly property var appThemeReport: item.key === "appThemes" && services ? services.appThemeStatus || null : null
    readonly property string appThemeStatus: appThemeReport && appThemeReport.message ? t(appThemeReport.message) : ""
    // Languages are listed by their own names, so they are not translated.
    readonly property var languageOptions: item.optionsFrom === "interface-languages" && services && services.i18n
        ? services.i18n.languages.map(function(language) { return { value: language.code, label: language.name }; }) : []
    // Screens are listed by their output name and size (DP-1 · 2560×1440); a saved screen that is not
    // connected now stays in the list, so the choice still shows.
    readonly property var screenOptions: {
        if (item.optionsFrom !== "screens") return [];
        const list = [];
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            const screen = screens[i];
            if (!screen || !screen.name) continue;
            list.push({ value: screen.name, label: field.t("{name} · {width}×{height}", { name: screen.name, width: screen.width, height: screen.height }) });
        }
        if (typeof confirmed === "string" && confirmed !== "" && !list.some(function(option) { return option.value === confirmed; }))
            list.push({ value: confirmed, label: field.t("{name} (not connected)", { name: confirmed }) });
        return list;
    }
    // An option's `icon` is a path under assets/icons; `iconOnly` shows the icon alone (the label names
    // it on hover and for assistive tech).
    readonly property var optionList: (item.options || []).map(function(option) {
        const entry = { value: option.value, label: field.t(option.label, option.context ? { context: option.context } : undefined) };
        if (option.icon !== undefined) {
            entry.icon = Qt.resolvedUrl("../../assets/icons/" + option.icon);
            entry.iconOnly = option.iconOnly === true;
        }
        return entry;
    }).concat(languageOptions).concat(screenOptions)

    // Reset support. SettingsRow may not declare `modified`/`resetRequested` yet, so both are feature-checked.
    readonly property bool rowHasModified: typeof field.modified !== "undefined"
    readonly property bool canReset: !isAction && item.document !== undefined && item.default !== undefined
    readonly property bool differsFromDefault: canReset && JSON.stringify(displayed) !== JSON.stringify(item.default)
    Binding {
        target: field
        property: "modified"
        value: field.differsFromDefault
        when: field.rowHasModified
    }
    Connections {
        target: field
        ignoreUnknownSignals: true
        function onResetRequested() {
            if (field.canReset && field.differsFromDefault) field.change(field.item.default);
        }
    }

    function clampNumber(v) {
        const lo = item.min !== undefined ? item.min : -Infinity;
        const hi = item.max !== undefined ? item.max : Infinity;
        const step = item.step !== undefined && item.step > 0 ? item.step : 0;
        let n = Math.min(hi, Math.max(lo, v));
        if (step > 0 && Number.isFinite(lo)) n = lo + Math.round((n - lo) / step) * step;
        n = Math.min(hi, Math.max(lo, n));
        return item.kind === "integer" ? Math.round(n) : Math.round(n * 1000) / 1000;
    }
    function t(source, args) {
        return services && services.text ? services.text(source, args) : source;
    }
    function optionIndex(value) {
        for (let i = 0; i < optionList.length; i++) if (optionList[i].value === value) return i;
        return -1;
    }
    function change(value) {
        if (blocked) return false;
        failed = false;
        const id = controller.commit(item, value);
        if (id) {
            requestId = id;
            desired = value;
            hasDesired = true;
            return true;
        }
        failed = controller.error !== "";
        return false;
    }
    function ending() {
        if (!hasDesired && !failed) return;
        failed = controller.error !== "";
        hasDesired = false;
        desired = undefined;
        requestId = "";
    }
    function manifestOf(entry) {
        if (typeof entry !== "object" || entry === null || entry.moduleId === undefined) return null;
        const catalog = services && services.plugins ? services.plugins.catalog : null;
        const found = catalog ? catalog[entry.moduleId] : null;
        return found && found.manifest ? found.manifest : null;
    }
    function zonesOf(entry, manifest) {
        if (manifest) return Pentads.resolvePlacement(manifest, entry.settings, entry.slot).zones;
        return entry && entry.slot !== undefined
            ? Pentads.zonesForSlots([entry.slot]).filter(function(id) { return Pentads.openZoneIds.indexOf(id) >= 0; }) : [];
    }
    function zoneLabel(zones) {
        return zones.map(function(id) {
            const zone = Pentads.zoneOf(id);
            return zone ? field.t(zone.label) : id;
        }).join(" · ");
    }

    label: isAction || fullBleed ? "" : labelText
    infoAccessibleName: t("About this setting")
    reviewAccessibleName: t("Reset to default")
    // An action row says what it does under its title, so its help is not hidden behind a "?".
    helpText: !fullBleed && !isAction && (item.help !== undefined)
        ? t(item.help) + (appThemeStatus ? "\n\n" + appThemeStatus : "") : ""
    pending: hasDesired && requestId !== "" && controller.pendingId === requestId
    error: failed || errorText !== ""
    showErrorOutline: !appThemeReport || failed
    errorText: {
        if (failed) return controller.error;
        if (appThemeReport && appThemeReport.status === 'failed') return appThemeStatus;
        const wallpaper = item.key === "wallpaperTint" ? services?.wallpaper : null;
        if (!wallpaper || !wallpaper.tinting) return "";
        if (wallpaper.missingRasterPoster) return wallpaper.dotting ? t("Install FFmpeg to show a still of this video in Dot matrix mode.") : t("Install FFmpeg to show a still of this video in software mode.");
        if (wallpaper.tintError === "Dot matrix requires ImageMagick.") return t("Dot matrix needs ImageMagick. Install it, then switch from Original to Dot matrix.");
        if (wallpaper.tintError === "Software wallpaper tint requires ImageMagick or Python Pillow.")
            return t("Cannot tint this image in software mode. Install ImageMagick or Python Pillow, then switch from Original to Tinted.");
        return wallpaper.tintError ? t("Cannot tint this image. Try a different wallpaper or switch to Original.") : "";
    }
    Accessible.description: pending ? t("In progress") : error ? errorText || t("Error") : appThemeStatus

    Connections {
        target: field.controller
        function onPendingIdChanged() {
            if (field.requestId !== "" && field.controller.pendingId !== field.requestId) field.ending();
        }
    }

    // Beside the label the row gives the control exactly the width it asks for. Below the label it
    // offers the whole row: a wide editor takes it, any other control keeps its own width and starts
    // on the leading line.
    Loader {
        id: loader
        x: field.mirrored && parent ? parent.width - width : 0
        width: !parent ? implicitWidth : field.stacked && !field.wideControl ? Math.min(implicitWidth, parent.width) : parent.width
        sourceComponent: {
            switch (field.control) {
            case "toggle": return toggleControl;
            case "segmented": return segmentedControl;
            case "steps": return stepsControl;
            case "costCards": return costCardsControl;
            case "dropdown": return field.item.demo === "transition" ? transitionControl : dropdownControl;
            case "slider": return sliderControl;
            case "stepper": return stepperControl;
            case "text": return textControl;
            case "font": return fontControl;
            case "language": return languageControl;
            case "color": return colorControl;
            case "chips": return chipsControl;
            case "toggleChips": return toggleChipsControl;
            case "dayBand": return dayBandControl;
            case "catalog": return catalogControl;
            case "wallpapers": return wallpapersControl;
            case "lookDemo": return lookDemoControl;
            case "panel": return panelControl;
            case "swatches": return swatchesControl;
            case "palettes": return palettesControl;
            case "options":
            case "list": return optionsControl;
            case "cards": return cardsControl;
            case "shortcut": return shortcutControl;
            case "pentads": return pentadsControl;
            case "framePreview": return framePreviewControl;
            case "modelsHero": return modelsHeroControl;
            case "modelProviders": return modelProvidersControl;
            case "modelRoles": return modelRolesControl;
            case "installedModels": return installedModelsControl;
            case "modelGrants": return modelGrantsControl;
            case "modelWorker": return modelWorkerControl;
            case "button":
            case "link": return buttonControl;
            default: return valueControl;
            }
        }
    }
    readonly property alias controlItem: loader.item

    Component {
        id: toggleControl
        PentadToggle {
            implicitHeight: Metrics.controlSmall
            accessibleName: field.labelText
            pendingDescription: field.t("In progress")
            errorDescription: field.t("Error")
            checked: !!field.displayed
            pending: field.pending
            requestedEnabled: !field.blocked
            onToggled: {
                field.change(checked);
                checked = Qt.binding(function() { return !!field.displayed; });
            }
        }
    }

    Component {
        id: segmentedControl
        PentadSegmented {
            implicitHeight: Metrics.controlSmall
            segmentMinimumWidth: Metrics.space6 * 2
            options: field.optionList
            value: field.displayed
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }

    Component {
        id: stepsControl
        SettingsStepScale {
            options: field.optionList
            value: field.displayed
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }

    Component {
        id: costCardsControl
        SettingsCostCards {
            options: (field.item.options || []).map(function(option) {
                return { value: option.value, label: field.t(option.label), cost: option.cost !== undefined ? field.t(option.cost) : "" };
            })
            value: field.displayed
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }

    Component {
        id: dropdownControl
        PentadComboBox {
            implicitHeight: Metrics.controlSmall
            fitContent: true
            fill: Theme.tokens.surfaceOverlay
            model: field.optionList
            textRole: "label"
            valueRole: "value"
            currentIndex: field.optionIndex(field.displayed)
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(index) {
                field.change(field.optionList[index].value);
                currentIndex = Qt.binding(function() { return field.optionIndex(field.displayed); });
            }
        }
    }

    // The wallpaper change list with a small screen beside it that plays the chosen change.
    Component {
        id: transitionControl
        Row {
            readonly property var wallpaper: field.services ? field.services.wallpaper : null
            spacing: Metrics.space2
            readonly property string nextPath: wallpaper ? WallpaperRules.pickRandom(wallpaper.images, wallpaper.sharedPath) || wallpaper.sharedPath : ""
            function updatePreview() {
                if (wallpaper && typeof wallpaper.setStillPreviews === "function")
                    wallpaper.setStillPreviews("transition", visible && nextPath ? [nextPath] : []);
            }
            onNextPathChanged: updatePreview()
            onVisibleChanged: updatePreview()
            Component.onCompleted: updatePreview()
            Component.onDestruction: if (wallpaper && typeof wallpaper.setStillPreviews === "function") wallpaper.setStillPreviews("transition", [])
            function still(path) {
                if (!path || !wallpaper) return "";
                return WallpaperRules.isVideoPath(path) ? (wallpaper.stills[path] || "") : path;
            }
            SettingsTransitionDemo {
                anchors.verticalCenter: parent.verticalCenter
                transition: String(field.displayed || "fade")
                fromPath: parent.still(parent.wallpaper ? parent.wallpaper.sharedPath : "")
                toPath: parent.still(parent.nextPath)
                accessibleName: field.t("Play the wallpaper change")
            }
            PentadComboBox {
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: field.optionList
                textRole: "label"
                valueRole: "value"
                currentIndex: field.optionIndex(field.displayed)
                accessibleName: field.labelText
                enabled: !field.blocked
                onActivated: function(index) {
                    field.change(field.optionList[index].value);
                    currentIndex = Qt.binding(function() { return field.optionIndex(field.displayed); });
                }
            }
        }
    }

    Component {
        id: panelControl
        Loader {
            readonly property bool systemPanel: ["datetime", "default-apps", "about"].indexOf(field.item.panel) >= 0
            width: parent ? parent.width : implicitWidth
            sourceComponent: field.item.panel === "idle" ? idlePanelComponent
                : field.item.panel === "voice-typing" ? voicePanelComponent
                : field.item.panel === "notification-apps" ? notificationAppsComponent
                : field.item.panel === "important-notifications" ? importantComponent
                : field.item.panel === "music-sources" ? musicSourcesComponent
                : field.item.panel === "game-apps" ? gameAppsComponent
                : field.item.panel === "game-launch" ? gameLaunchComponent
                : field.item.panel === "game-stores" ? gameStoresComponent
                : field.item.panel === "recommended-apps" ? recommendedAppsComponent
                : field.item.panel === "setup-check" ? setupCheckComponent
                : field.item.panel === "game-art" ? gameArtComponent
                : field.item.panel === "game-profiles" ? gameProfilesComponent
                : field.item.panel === "game-adapters" ? gameAdaptersComponent
                : field.item.panel === "launch-profiles" ? launchProfilesComponent
                : field.item.panel === "drag-motion" ? dragMotionComponent
                : field.item.panel === "firewall" ? firewallComponent
                : field.item.panel === "zram" ? zramComponent
                : String(field.item.panel).indexOf("sound-filters-") === 0 ? soundFiltersComponent
                : field.item.panel === "sound-profiles" ? soundProfilesComponent
                : field.item.panel === "sound-quality" ? soundQualityComponent
                : field.item.panel === "sound-voice" ? soundVoiceComponent
                : field.item.panel === "sound-voice-tuning" ? voiceTuningComponent
                : field.item.panel === "gamepad" ? gamepadComponent
                : field.item.panel === "displays" ? displaysComponent
                : field.item.panel === "calendars" ? calendarsComponent
                : field.item.panel === "widget-sources" ? widgetSourcesComponent
                : field.item.panel === "extensions" ? extensionsComponent
                : field.item.panel === "catalog" ? catalogComponent
                : field.item.panel === "layout-studio" ? layoutStudioComponent
                : field.item.panel === "studio-cards" ? studioCardsComponent
                : field.item.panel === "move" ? movePanelComponent
                : field.item.panel === "modes" ? modesComponent
                : field.item.panel === "snippets" ? snippetsComponent
                : field.item.panel === "spotlight-aliases" ? spotlightAliasesComponent
                : field.item.panel === "spotlight-saved-actions" ? spotlightSavedActionsComponent
                : String(field.item.panel).indexOf("hotkeys-") === 0 ? hotkeysComponent
                : String(field.item.panel).indexOf("ring-") === 0 ? ringComponent
                : String(field.item.panel).indexOf("input-") === 0 ? inputPanelComponent
                : String(field.item.panel).indexOf("network-") === 0 ? networkPanelComponent
                : systemPanel ? systemPanelComponent : devicePanelComponent
        }
    }
    Component {
        id: networkPanelComponent
        SettingsNetworkPanel {
            services: field.services
            panel: field.item.panel
        }
    }
    Component {
        id: launchProfilesComponent
        SettingsLaunchProfiles { services: field.services }
    }
    Component {
        id: idlePanelComponent
        SettingsIdlePanel { services: field.services }
    }
    Component {
        id: voicePanelComponent
        SettingsVoiceTyping { services: field.services }
    }
    Component {
        id: inputPanelComponent
        SettingsInputPanel {
            services: field.services
            panel: field.item.panel
        }
    }
    Component {
        id: extensionsComponent
        SettingsExtensions { services: field.services }
    }
    Component {
        id: catalogComponent
        SettingsCatalog { services: field.services }
    }
    Component {
        id: widgetSourcesComponent
        SettingsWidgetSources { services: field.services }
    }
    Component {
        id: studioCardsComponent
        SettingsStudioCards { services: field.services }
    }
    Component {
        id: layoutStudioComponent
        SettingsLayoutStudio { services: field.services }
    }
    Component {
        id: movePanelComponent
        SettingsMovePanel { services: field.services }
    }
    Component {
        id: calendarsComponent
        SettingsCalendars { services: field.services }
    }
    Component {
        id: displaysComponent
        SettingsDisplays { services: field.services }
    }
    Component {
        id: notificationAppsComponent
        SettingsNotificationApps { services: field.services }
    }
    Component {
        id: importantComponent
        SettingsImportant { services: field.services }
    }
    Component {
        id: musicSourcesComponent
        SettingsMusicSources { services: field.services }
    }
    Component {
        id: spotlightSavedActionsComponent
        SettingsSpotlightSavedActions { services: field.services }
    }
    Component {
        id: spotlightAliasesComponent
        SettingsSpotlightAliases { services: field.services }
    }
    Component {
        id: gameAppsComponent
        SettingsGameApps { services: field.services }
    }
    Component {
        id: gameLaunchComponent
        SettingsGameLaunch { services: field.services }
    }
    Component {
        id: setupCheckComponent
        SettingsSetupCheck { services: field.services; inCard: true }
    }
    Component {
        id: gameStoresComponent
        SettingsGameStores { services: field.services }
    }
    Component {
        id: recommendedAppsComponent
        SettingsRecommendedApps {
            services: field.services
            picksOnly: true
        }
    }
    Component {
        id: gameArtComponent
        SettingsGameArt { services: field.services }
    }
    Component {
        id: gameProfilesComponent
        SettingsGameProfiles { services: field.services }
    }
    Component {
        id: gameAdaptersComponent
        SettingsGameAdapters { services: field.services }
    }
    Component {
        id: hotkeysComponent
        SettingsHotkeys {
            services: field.services
            group: String(field.item.panel).slice(8)
        }
    }
    Component {
        id: modesComponent
        SettingsModes { services: field.services }
    }
    Component {
        id: snippetsComponent
        SettingsSnippets { services: field.services }
    }
    Component {
        id: ringComponent
        SettingsRing {
            services: field.services
            panel: field.item.panel
        }
    }
    Component {
        id: firewallComponent
        SettingsFirewallPanel { services: field.services }
    }
    Component {
        id: soundFiltersComponent
        SettingsSoundFilters {
            services: field.services
            side: String(field.item.panel).slice("sound-filters-".length)
            headerSlot: field.headerSlot
        }
    }
    Component {
        id: soundVoiceComponent
        SettingsSoundVoice {
            services: field.services
            headerSlot: field.headerSlot
        }
    }
    Component {
        id: voiceTuningComponent
        SettingsVoiceTuning { services: field.services }
    }
    Component {
        id: soundQualityComponent
        SettingsSoundQuality { services: field.services }
    }
    Component {
        id: soundProfilesComponent
        SettingsSoundProfiles {
            services: field.services
            headerSlot: field.headerSlot
        }
    }
    Component {
        id: zramComponent
        SettingsZramPanel { services: field.services }
    }
    Component {
        id: dragMotionComponent
        SettingsDragMotion {
            services: field.services
            plugin: field.item.key === "dragRingStatus" ? field.services.ring?.dragPlugin ?? null : field.services.dragMotion || null
        }
    }
    Component {
        id: gamepadComponent
        SettingsGamepad { services: field.services }
    }
    Component {
        id: devicePanelComponent
        SettingsDevicePanel {
            services: field.services
            panel: field.item.panel
            headerSlot: field.headerSlot
        }
    }
    Component {
        id: systemPanelComponent
        SettingsSystemPanel {
            services: field.services
            panel: field.item.panel
        }
    }

    Component {
        id: sliderControl
        SettingsSliderEditor {
            id: sliderEditor
            owner: field
            // A drag previews each step without queuing a config write per frame.
            Binding {
                target: field.item.key === "windowTransparency" ? field.controller : null
                property: "transparencyPreview"
                when: field.item.key === "windowTransparency" && sliderEditor.visible && sliderEditor.slider.pressed
                value: sliderEditor.slider.value
            }
        }
    }

    Component {
        id: stepperControl
        PentadSpinBox {
            id: spin
            implicitHeight: Metrics.controlSmall
            capsule: Metrics.settingsFieldCapsule
            accessibleName: field.labelText
            // Number fields keep three decimals (see clampNumber); the SpinBox works in scaled integers.
            decimals: field.item.kind === "number" ? 3 : 0
            readonly property real lowest: Math.max(-2147483647, Math.round((field.item.min !== undefined ? field.item.min : 0) * factor))
            readonly property real highest: Math.min(2147483647, Math.round((field.item.max !== undefined ? field.item.max : 100) * factor))
            from: lowest
            to: highest
            stepSize: Math.max(1, Math.round((field.item.step !== undefined ? field.item.step : 1) * factor))
            value: Math.round(Number(field.displayed) * factor)
            enabled: !field.blocked
            onValueModified: {
                // Typed values are only clamped; the step applies to the arrow buttons.
                field.change(Math.min(highest / factor, Math.max(lowest / factor, Math.round(realValue * factor) / factor)));
                value = Qt.binding(function() { return Math.round(Number(field.displayed) * spin.factor); });
            }
        }
    }

    Component {
        id: textControl
        RowLayout {
            spacing: Metrics.space2
            property alias input: textInput
            PentadText {
                visible: field.item.prefix !== undefined
                text: field.item.prefix || ""
                textFormat: Text.PlainText
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
            }
            PentadTextField {
                id: textInput
                Layout.fillWidth: true
                implicitWidth: Metrics.settingsFieldWidth
                implicitHeight: Metrics.controlSmall
                capsule: Metrics.settingsFieldCapsule
                fill: Theme.tokens.surfaceOverlay
                accessibleName: field.labelText
                placeholderText: field.item.placeholder !== undefined
                    ? field.t(field.item.placeholder) : ""
                text: field.displayed === undefined ? "" : String(field.displayed)
                error: field.failed
                enabled: !field.blocked
                onEditingFinished: {
                    if (text !== String(field.displayed)) field.change(text);
                    text = Qt.binding(function() { return field.displayed === undefined ? "" : String(field.displayed); });
                }
                Keys.onEscapePressed: function(event) {
                    text = Qt.binding(function() { return field.displayed === undefined ? "" : String(field.displayed); });
                    event.accepted = true;
                }
            }
        }
    }

    Component {
        id: fontControl
        SettingsFontField {
            value: field.displayed === undefined ? "" : String(field.displayed)
            accessibleName: field.labelText
            searchPlaceholder: field.t("Filter fonts")
            emptyText: field.t("No font matches")
            enabled: !field.blocked
            onCommitted: function(family) { field.change(family); }
        }
    }

    Component {
        id: languageControl
        SettingsLanguageField {
            readonly property var i18n: field.services ? field.services.i18n : null
            choices: LanguagePicker.languageChoices({
                languages: i18n ? i18n.languages : [],
                shippedCodes: i18n ? i18n.shipped.map(function(entry) { return entry.code; }) : [],
                systemLocale: i18n ? i18n.systemLocale : "",
                systemName: i18n ? Qt.locale(i18n.systemLocale).nativeLanguageName : "",
                tr: i18n,
                // Read only so the hints follow a change of the interface language.
                catalog: i18n ? i18n.catalog : null
            })
            value: field.displayed === undefined ? "auto" : String(field.displayed)
            faceLabel: LanguagePicker.faceText(choices, value, i18n)
            accessibleName: field.labelText
            searchPlaceholder: field.t("Filter languages")
            emptyText: field.t("No language matches")
            ownText: field.t("Your file")
            enabled: !field.blocked
            onCommitted: function(language) { field.change(language); }
        }
    }

    Component {
        id: colorControl
        SettingsColorField {
            id: picker
            Binding {
                target: field.item.key === "accent" ? field.controller : null
                property: "accentPreview"
                when: field.item.key === "accent" && picker.visible && picker.dragging
                value: picker.draft
            }
            accessibleName: field.labelText
            value: field.displayed === undefined ? "" : String(field.displayed)
            invalidText: field.t("Use a 6-digit hex color, like #869677.")
            customLabel: field.t("Custom")
            pickerLabel: field.t("Pick any color")
            shadeLabel: field.t("Shade")
            hueLabel: field.t("Hue")
            presets: {
                if (field.item.presetsFrom !== "saved-accents")
                    return field.item.swatches === "vivid" ? ColorLogic.vividSwatches : ColorLogic.defaultSwatches;
                // The user's colours: the Pentad sage first, then the ones they picked before; with none
                // picked yet, a few suggestions.
                const theme = field.documents && field.documents.theme ? field.documents.theme : null;
                const saved = theme && Array.isArray(theme.savedAccents) ? theme.savedAccents : [];
                const rest = saved.length > 0 ? saved : ColorLogic.defaultSwatches.filter(function(swatch) {
                    return !ColorLogic.sameColor(swatch, ThemeLogic.pentadAccent);
                });
                return [ThemeLogic.pentadAccent].concat(rest);
            }
            enabled: !field.blocked
            onCommitted: function(color) { field.change(color); }
        }
    }

    Component {
        id: toggleChipsControl
        SettingsToggleChips {
            items: field.item.items || []
            controller: field.controller
            documents: field.documents
            services: field.services
        }
    }

    Component {
        id: dayBandControl
        SettingsDayBand {
            items: field.item.items || []
            controller: field.controller
            documents: field.documents
            services: field.services
        }
    }

    Component {
        id: chipsControl
        SettingsChipSet {
            choices: (field.item.choices || []).map(function(choice) {
                return { value: choice.value, label: field.t(choice.label) };
            })
            value: field.displayed
            sentinel: field.item.sentinel !== undefined ? String(field.item.sentinel) : "auto"
            sentinelLabel: field.t(field.item.sentinelLabel !== undefined ? field.item.sentinelLabel : "Auto")
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }

    Component {
        id: cardsControl
        SettingsOptionCards {
            options: (field.item.options || []).map(function(option) {
                return { value: option.value, label: field.t(option.label), art: option.art !== undefined ? option.art : field.item.art };
            })
            artDelegate: pictureArt
            value: field.displayed
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }
    Component {
        id: pictureArt
        SettingsPictureArt {
            art: parent && parent.option && parent.option.art !== undefined ? String(parent.option.art) : ""
            selected: !!(parent && parent.selected)
        }
    }

    Component {
        id: shortcutControl
        SettingsShortcutField {
            value: field.displayed === undefined ? "" : String(field.displayed)
            accessibleName: field.labelText
            recordLabel: field.t("Record")
            cancelLabel: field.t("Cancel")
            clearLabel: field.t("Clear")
            pressText: field.t("Press keys")
            disabledText: field.t("Off")
            modifierText: field.t("Add a modifier, like Super or Alt.")
            invalidText: field.t("That key cannot be bound.")
            requireModifier: field.item.requireModifier !== false
            clearable: field.item.clearable === true
            enabled: !field.blocked
            onCommitted: function(shortcut) { field.change(shortcut); }
        }
    }

    // A setting that is only an action is a whole row, not a lone button: a round badge with its
    // icon, the action's name over what it does, and a chevron when it opens another place ("link").
    // The row's hover layer reaches a little past the grid lines so its text stays on them.
    Component {
        id: buttonControl
        Item {
            readonly property bool danger: field.item.tone === "danger"
            implicitWidth: actionRow.implicitWidth - 2 * Metrics.space3
            implicitHeight: actionRow.implicitHeight
            PentadListRow {
                id: actionRow
                objectName: "settings-action-" + String(field.item.key)
                x: -Metrics.space3
                width: parent.width + 2 * Metrics.space3
                iconSource: field.item.icon ? Qt.resolvedUrl("../../assets/icons/" + field.item.icon) : ""
                iconColor: parent.danger ? Theme.tokens.error : Theme.tokens.accent
                iconWell: Qt.alpha(parent.danger ? Theme.tokens.error : Theme.tokens.accent, 0.16)
                title: field.labelText
                subtitle: field.item.help !== undefined ? field.t(field.item.help) : ""
                enabled: !field.blocked
                onActivated: field.controller.runAction(field.item.action)
                PentadChevron {
                    visible: field.control === "link"
                    direction: field.mirrored ? "left" : "right"
                    engaged: actionRow.hovered || actionRow.activeFocus
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                }
            }
        }
    }

    Component {
        id: valueControl
        PentadText {
            text: field.displayed === undefined ? "" : String(field.displayed)
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
    }

    Component {
        id: wallpapersControl
        SettingsWallpaperGallery {
            id: gallery
            readonly property var wallpaper: field.services ? field.services.wallpaper : null
            readonly property string home: wallpaper ? wallpaper.home : ""
            // Stays enabled while a save is pending (disabling would drop keyboard focus);
            // choices made meanwhile are ignored instead.
            enabled: wallpaper !== null
            images: wallpaper ? wallpaper.images : []
            stills: wallpaper ? wallpaper.stills : ({})
            // Every-screen choices go through the settings controller (pending, undo); a single
            // screen's choice edits the per-screen map directly.
            current: target === "" ? WallpaperRules.expandHome(String(field.displayed || ""), home)
                : wallpaper ? wallpaper.pathFor(target) : ""
            screens: wallpaper ? wallpaper.outputs : []
            folderLabel: wallpaper ? wallpaper.document.directory : ""
            allScreensLabel: field.t("All screens")
            screenLabel: field.t("Screen")
            unavailableScreenLabel: field.t("Screen unavailable")
            randomLabel: field.t("Random")
            chooseLabel: field.t("Choose file…")
            emptyTitle: field.t("No images in this folder")
            browseLabel: field.t("Browse wallpapers")
            hideLabel: field.t("Hide wallpapers")
            onPreviewPathsChanged: if (wallpaper && typeof wallpaper.setStillPreviews === "function")
                wallpaper.setStillPreviews("gallery", previewPaths)
            function apply(path) {
                if (field.blocked) return;
                if (target === "") field.change(WallpaperRules.collapseHome(path, home));
                else wallpaper.set(path, target);
            }
            // The screen picked here or on the hero's screens (services.settings.wallpaperTarget).
            readonly property bool sharedTarget: field.controller && typeof field.controller.wallpaperTarget === "string"
            target: sharedTarget ? field.controller.wallpaperTarget : ""
            onTargetSelected: function(output) {
                if (sharedTarget) field.controller.wallpaperTarget = output;
                else target = output;
            }
            onPointed: function(path) {
                if (field.controller && typeof field.controller.wallpaperHover === "string") field.controller.wallpaperHover = path;
            }
            Component.onDestruction: {
                if (wallpaper && typeof wallpaper.setStillPreviews === "function") wallpaper.setStillPreviews("gallery", []);
                if (field.controller && typeof field.controller.wallpaperHover === "string") field.controller.wallpaperHover = "";
            }
            onChosen: function(path) { apply(path); }
            onRandomRequested: {
                const next = WallpaperRules.pickRandom(images, current);
                if (next) apply(next);
            }
            onFileRequested: wallpaper.chooseFile(target)
        }
    }

    // Font & motion's screen: the chosen font and the panel motion, played.
    Component {
        id: lookDemoControl
        SettingsLookDemo { services: field.services }
    }

    Component {
        id: swatchesControl
        SettingsAccentSwatches {
            readonly property var wallpaper: field.services ? field.services.wallpaper : null
            candidates: wallpaper ? wallpaper.candidates : []
            value: field.displayed === undefined ? "" : String(field.displayed)
            ownAccent: {
                const theme = field.services && field.services.config ? field.services.config.documents.theme : null;
                return theme && typeof theme.ownAccent === "string" ? theme.ownAccent : "";
            }
            accessibleName: field.labelText
            ownAccessibleName: field.t("Your accent")
            emptyText: wallpaper && wallpaper.sharedPath === "" ? field.t("Choose a wallpaper first")
                : field.t("Neutral colors")
            enabled: !field.blocked
            onActivated: function(hex) { field.change(hex); }
        }
    }

    Component {
        id: palettesControl
        SettingsPaletteChoice {
            readonly property var wallpaperService: field.services ? field.services.wallpaper : null
            readonly property var documentsNow: field.services && field.services.config ? field.services.config.documents : ({})
            options: field.optionList.map(function(option, index) {
                const source = field.item.options[index];
                return { value: option.value, label: option.label, note: source && source.note ? field.t(source.note) : "" };
            })
            value: field.displayed === undefined ? "" : String(field.displayed)
            accessibleName: field.labelText
            wallpaper: wallpaperService && wallpaperService.sharedPath ? "file://" + wallpaperService.sharedPath : ""
            theme: documentsNow.theme || ({})
            wallpaperAccent: wallpaperService && wallpaperService.candidates && wallpaperService.candidates.length
                ? String(wallpaperService.candidates[0].hex) : ""
            accentFollowsWallpaper: !!(documentsNow.wallpaper && documentsNow.wallpaper.accentFromWallpaper === true)
            enabled: !field.blocked
            onActivated: function(value) { field.change(value); }
        }
    }

    Component {
        id: catalogControl
        SettingsWidgetCatalogEditor { owner: field }
    }

    Component {
        id: optionsControl
        SettingsListEditor { owner: field }
    }

    Component {
        id: pentadsControl
        SettingsPentadPicker {
            allowed: field.item.allowed
            value: field.displayed
            services: field.services
            accessibleName: field.labelText
            enabled: !field.blocked
            onActivated: function(zones) { field.change(zones); }
        }
    }

    // The Models page's editors: each reads and edits the models document through
    // services.modelSettings, and none commits through the controller.
    Component {
        id: modelsHeroControl
        SettingsModelsHero { services: field.services }
    }
    Component {
        id: modelProvidersControl
        SettingsModelProviders { services: field.services }
    }
    Component {
        id: modelRolesControl
        SettingsModelRoles { services: field.services }
    }
    Component {
        id: installedModelsControl
        SettingsInstalledModels { services: field.services }
    }
    Component {
        id: modelGrantsControl
        SettingsModelGrants { services: field.services }
    }
    Component {
        id: modelWorkerControl
        SettingsModelWorker { services: field.services }
    }

    Component {
        id: framePreviewControl
        SettingsFramePreview { item: field.item; documents: field.documents; services: field.services }
    }
}
