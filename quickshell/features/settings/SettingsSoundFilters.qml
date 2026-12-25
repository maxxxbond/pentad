pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Rules

// Settings → Sound → Microphone and Output: the filters sound passes on its way from the microphone
// to apps, or from apps to an output device (services/SoundFilters.qml). Each output device keeps
// its own. The service looks for packages and reads levels only while the panel exists.
Item {
    id: root
    required property var services
    // "mic" or "output".
    required property string side
    // The heading slot of the section around this panel (SettingsSection.accessorySlot).
    property Item headerSlot: null
    readonly property bool mic: side === "mic"
    readonly property var filters: services.soundFilters || null
    readonly property var audioState: services.audio ? services.audio.state : ({
            kind: "unavailable"
        })
    readonly property var outputs: audioState.kind === "ready" ? audioState.value.outputs : []
    // The output being edited, by id: the one playing now until another is chosen.
    property string chosenOutput: ""
    readonly property string outputId: outputs.some(function (device) {
        return device.id === root.chosenOutput;
    }) ? chosenOutput : audioState.kind === "ready" && audioState.value.output ? audioState.value.output.id : ""
    readonly property var output: outputs.find(function (device) {
        return device.id === root.outputId;
    }) || null
    readonly property string target: mic ? Rules.MIC_CHAIN : outputId !== "" ? services.audio.outputName(outputId) : ""
    readonly property var chain: filters && target !== "" ? filters.chain(target) : ({
            on: false,
            modules: []
        })
    readonly property bool editable: !!filters && filters.writable && target !== ""
    readonly property bool empty: chain.modules.length === 0
    readonly property string failure: filters && chain.on ? filters.failureOf(target) : ""
    readonly property var capabilities: filters ? filters.capabilities : null
    // The packages that filters of this side need and this computer lacks.
    readonly property var lacking: Rules.missingPackages(side, capabilities)
    // The filter added last opens by itself.
    property string opened: ""
    property bool choosingEffect: false
    property string effectQuery: ""
    objectName: "settings-panel-sound-filters-" + side
    implicitHeight: cards.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function apply(next) {
        filters.setChain(target, next, output ? output.shortLabel || output.label : "");
    }
    function add(type, extra) {
        const next = Rules.addModule(chain, type, extra);
        const fresh = next.modules.find(function (module) {
            return !root.chain.modules.some(function (before) {
                return before.id === module.id;
            });
        });
        if (!fresh)
            return;
        opened = fresh.id;
        apply(next);
    }
    onTargetChanged: {
        opened = "";
        choosingEffect = false;
    }

    property var held: null
    Component.onCompleted: {
        held = filters;
        if (held)
            held.acquire("settings-" + side);
    }
    Component.onDestruction: if (held)
        held.release("settings-" + side)

    Column {
        id: cards
        width: root.width

        Column {
            id: head
            objectName: "settings-section-fields"
            width: cards.width
            SettingsRow {
                visible: !root.mic
                width: head.width
                label: root.t("Output device")
                helpText: root.t("Each device keeps its own filters and they switch with it.")
                infoAccessibleName: root.t("About this setting")
                PentadComboBox {
                    objectName: "settings-filters-device"
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: root.outputs.map(function (device) {
                        return {
                            value: device.id,
                            label: device.shortLabel || device.label
                        };
                    })
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: root.outputs.findIndex(function (device) {
                        return device.id === root.outputId;
                    })
                    accessibleName: root.t("Output device")
                    enabled: root.outputs.length > 0
                    onActivated: function (index) {
                        root.chosenOutput = root.outputs[index].id;
                    }
                }
            }
            PentadToggle {
                objectName: "settings-filters-switch"
                parent: root.headerSlot ? root.headerSlot : switchFallback
                implicitHeight: Metrics.controlSmall
                accessibleName: root.mic ? root.t("Microphone filters") : root.t("Output filters")
                checked: root.chain.on
                requestedEnabled: root.editable && !root.empty
                onToggled: {
                    root.apply(Object.assign({}, root.chain, {
                        on: checked
                    }));
                    checked = Qt.binding(function () {
                        return root.chain.on;
                    });
                }
            }
            // Outside a section (no heading to hold it) the switch keeps a row of its own.
            SettingsRow {
                visible: !root.headerSlot
                width: head.width
                label: root.t("Filters")
                Row {
                    id: switchFallback
                }
            }
            SettingsRow {
                visible: root.failure !== ""
                width: head.width
                label: root.t(Rules.errorText(root.failure))
                PentadButton {
                    objectName: "settings-filters-again"
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    text: root.t("Try again")
                    onClicked: root.filters.tryAgain(root.target)
                }
            }
            SettingsRow {
                visible: !root.mic && !!root.filters && !!root.filters.overlay && root.filters.overlay.output === root.target
                width: head.width
                label: root.t("A sound profile plays its own equalizer here now. Yours returns when it ends.")
            }
            SettingsRow {
                visible: !!root.filters && root.filters.saveError !== ""
                width: head.width
                label: root.t("Could not save the filters.")
            }
            SettingsRow {
                visible: root.mic && !!root.filters && !root.filters.preview && root.filters.statusOf(Rules.MIC_CHAIN) === "on"
                width: head.width
                label: root.t("What apps hear")
                controlWidth: Metrics.settingsFieldWidth
                SoundLevel {
                    objectName: "settings-filters-level"
                    width: parent ? parent.width : implicitWidth
                    nodeName: Rules.nodeName(Rules.MIC_CHAIN)
                }
            }
            SettingsRow {
                visible: root.mic && !!root.filters && root.filters.canListen
                width: head.width
                label: root.t("Hear yourself")
                helpText: root.t("Plays your microphone on the current output while this page is open. Put headphones on first, or it will squeal.")
                infoAccessibleName: root.t("About this setting")
                PentadToggle {
                    objectName: "settings-filters-listen"
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t("Hear yourself")
                    checked: !!root.filters && root.filters.listening
                    onToggled: {
                        root.filters.setListening(checked);
                        checked = Qt.binding(function () {
                            return !!root.filters && root.filters.listening;
                        });
                    }
                }
            }
            SettingsRow {
                visible: root.mic && root.empty
                width: head.width
                label: root.t("Clean up my voice")
                helpText: root.t("Removes noise, evens out loud and quiet words and makes speech clearer. You can change every step afterwards.")
                infoAccessibleName: root.t("About this setting")
                PentadButton {
                    objectName: "settings-filters-voice"
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    text: root.t("Set up")
                    accessibleName: root.t("Clean up my voice")
                    requestedEnabled: root.editable && !!root.capabilities && root.capabilities.known
                    onClicked: root.apply(Rules.voiceChain(root.capabilities))
                }
            }
        }

        // Kept by filter: moving a slider does not rebuild the cards (components/KeyedRows.qml).
        KeyedRows {
            id: moduleRows
            items: root.chain.modules
        }
        Repeater {
            model: moduleRows.model
            delegate: SettingsFilterCard {
                required property string key
                required property int index
                width: cards.width
                services: root.services
                chain: root.chain
                module: moduleRows.item(key) || ({
                        id: key,
                        type: "gain",
                        on: false,
                        values: ({})
                    })
                position: index
                editable: root.editable
                needs: Rules.missing(module.type, root.capabilities)
                expanded: key === root.opened
                onEdited: function (next) {
                    root.apply(next);
                }
            }
        }

        Item {
            width: cards.width
            implicitHeight: Metrics.space4
        }
        SettingsSection {
            id: adding
            width: cards.width
            title: root.t("Add a filter")
            prominent: true
            framed: false
            SettingsRow {
                width: adding.width
                wideControl: true
                Flow {
                    width: parent ? parent.width : 0
                    spacing: Metrics.space2
                    Repeater {
                        model: Rules.modulesFor(root.side)
                        delegate: PentadButton {
                            id: addButton
                            required property string modelData
                            readonly property var kind: Rules.moduleTypes[modelData]
                            objectName: "settings-filters-add-" + modelData
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            leadingIcon: Qt.resolvedUrl("../../assets/icons/material/" + kind.icon + "-symbolic.svg")
                            text: root.t(kind.label)
                            requestedEnabled: root.editable && Rules.canAdd(root.chain, modelData) && Rules.missing(modelData, root.capabilities) === ""
                            onClicked: {
                                if (modelData !== "plugin") {
                                    root.add(modelData);
                                    return;
                                }
                                root.choosingEffect = !root.choosingEffect;
                                root.filters.loadEffects();
                            }
                            PentadHint {
                                shown: addButton.hovered || addButton.visualFocus
                                text: root.t(addButton.kind.help)
                            }
                        }
                    }
                }
            }
            SettingsRow {
                visible: root.choosingEffect
                width: adding.width
                label: root.t("LADSPA effect")
                helpText: root.t("Effects from packages such as swh-plugins or lsp-plugins-ladspa.")
                infoAccessibleName: root.t("About this setting")
                controlWidth: Metrics.settingsFieldWidth
                PentadTextField {
                    objectName: "settings-filters-effect-search"
                    width: parent ? parent.width : implicitWidth
                    implicitHeight: Metrics.controlSmall
                    capsule: Metrics.settingsFieldCapsule
                    fill: Theme.tokens.surfaceOverlay
                    placeholderText: root.t("Search by name")
                    accessibleName: root.t("LADSPA effect")
                    maximumLength: 80
                    onTextChanged: root.effectQuery = text
                }
            }
            Repeater {
                model: root.choosingEffect && root.filters && root.filters.effects ? Rules.matchEffects(root.filters.effects, root.effectQuery, root.side) : []
                delegate: SettingsChoiceLine {
                    required property var modelData
                    required property int index
                    objectName: "settings-filters-effect-" + index
                    width: adding.width
                    title: modelData.name
                    subtitle: Rules.makerName(modelData.maker)
                    onActivated: {
                        root.choosingEffect = false;
                        root.add("plugin", {
                            effect: modelData
                        });
                    }
                }
            }
            SettingsRow {
                visible: root.choosingEffect && !!root.filters && (root.filters.effects === null || root.filters.effects.length === 0)
                width: adding.width
                label: root.filters && root.filters.effects === null ? root.t("Looking for effects…") : root.t("No LADSPA effects installed")
            }
            Repeater {
                model: root.lacking
                delegate: SettingsRow {
                    id: missing
                    required property var modelData
                    readonly property bool busy: root.filters.installing === modelData.name
                    width: adding.width
                    label: root.t("{filters}: needs {package}", {
                        filters: modelData.types.map(function (type) {
                            return root.t(Rules.moduleTypes[type].label);
                        }).join(", "),
                        package: modelData.name
                    })
                    pending: busy
                    error: root.filters.installError !== ""
                    errorText: error ? root.t("Could not install the package.") : ""
                    PentadButton {
                        objectName: "settings-filters-install-" + missing.modelData.name
                        visible: root.capabilities.pacman
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        text: root.t("Install")
                        requestedEnabled: root.editable && root.filters.installing === ""
                        onClicked: root.filters.install(missing.modelData.name)
                    }
                }
            }
        }
    }
}
