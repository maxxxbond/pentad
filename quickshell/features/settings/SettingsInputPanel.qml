pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/input-settings.mjs" as Rules

// Settings → Input: keyboard layouts, repeat, mouse and touchpad. Every row shows the value in effect
// (an override from input.json, else what Hyprland reports) and is marked when Pentad overrides it;
// resetting a row hands the option back to the Hyprland configuration.
Item {
    id: root
    required property var services
    // "input-keyboard", "input-mouse" or "input-touchpad"
    required property string panel
    readonly property var input: services.inputSettings || null
    readonly property string section: panel.replace("input-", "")
    readonly property bool locked: !input || services.safeMode
    readonly property var names: services.desktop && services.desktop.keyboardLayoutNames ? services.desktop.keyboardLayoutNames : ({})
    readonly property var layouts: input ? Rules.layoutsFrom(input.value("kb_layout"), input.value("kb_variant")) : []
    readonly property var catalog: Rules.layoutCatalog(names)
    readonly property var addable: catalog.filter(item => !layouts.some(layout => layout.code === item.code))
    readonly property var specs: Rules.options.filter(item => item.section === section && item.label)
    readonly property bool absent: section === "touchpad" && !!input && !input.devices.touchpad
    objectName: "settings-panel-" + panel
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function layoutName(layout) {
        return (layout.variant && names[layout.code + "(" + layout.variant + ")"]) || names[layout.code] || layout.code;
    }
    function setLayouts(list) {
        input.set(Rules.layoutValues(list));
    }

    onVisibleChanged: if (visible && input)
        input.refresh()
    Component.onCompleted: if (visible && input)
        input.refresh()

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
            visible: root.absent
            width: rows.width
            label: root.t("No touchpad found")
            helpText: root.t("These options appear when a touchpad is connected.")
        }

        // ---- layouts (keyboard only) ----
        Repeater {
            model: root.section === "keyboard" ? root.layouts : []
            delegate: SettingsRow {
                id: layoutRow
                required property var modelData
                required property int index
                readonly property var variants: Rules.variantsOf(modelData.code, root.names)
                readonly property var choices: [
                    {
                        value: "",
                        label: root.t("Standard")
                    }
                ].concat(variants.map(item => ({
                            value: item.variant,
                            label: item.name
                        })))
                width: rows.width
                label: root.names[modelData.code] || modelData.code
                helpText: index === 0 ? root.t("Used when a session starts.") : ""
                modified: root.input.overridden("kb_layout")
                onResetRequested: root.input.reset(["kb_layout", "kb_variant"])
                Row {
                    spacing: Metrics.space2
                    PentadComboBox {
                        id: variantBox
                        objectName: "settings-input-variant-" + layoutRow.modelData.code
                        // One width for every layout row, so the variant fields and the buttons line up.
                        width: Metrics.settingsFieldWidth
                        implicitHeight: Metrics.controlSmall
                        // Alone, a layout without variants shows no field; among several it keeps its
                        // place so the columns stay aligned.
                        visible: layoutRow.variants.length > 0 || root.layouts.length > 1
                        opacity: layoutRow.variants.length > 0 ? 1 : 0
                        fill: Theme.tokens.surfaceOverlay
                        model: layoutRow.choices
                        textRole: "label"
                        valueRole: "value"
                        currentIndex: Math.max(0, layoutRow.choices.findIndex(item => item.value === layoutRow.modelData.variant))
                        accessibleName: root.t("Variant of {layout}", {
                            layout: layoutRow.label
                        })
                        enabled: !root.locked && layoutRow.variants.length > 0
                        onActivated: function (choice) {
                            const list = root.layouts.slice();
                            list[layoutRow.index] = {
                                code: layoutRow.modelData.code,
                                variant: layoutRow.choices[choice].value
                            };
                            root.setLayouts(list);
                            variantBox.currentIndex = Qt.binding(() => Math.max(0, layoutRow.choices.findIndex(item => item.value === layoutRow.modelData.variant)));
                        }
                    }
                    PentadButton {
                        objectName: "settings-input-up-" + layoutRow.modelData.code
                        // Kept in place on the first row so the columns stay aligned; with a single
                        // layout there is nothing to reorder, and the variant field ends the row.
                        visible: root.layouts.length > 1
                        opacity: layoutRow.index > 0 ? 1 : 0
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.t("Make default")
                        requestedEnabled: !root.locked && layoutRow.index > 0
                        onClicked: {
                            const list = root.layouts.slice();
                            const moved = list.splice(layoutRow.index, 1)[0];
                            root.setLayouts([moved].concat(list));
                        }
                    }
                    PentadButton {
                        objectName: "settings-input-remove-" + layoutRow.modelData.code
                        visible: root.layouts.length > 1
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        text: root.t("Remove")
                        requestedEnabled: !root.locked
                        onClicked: root.setLayouts(root.layouts.filter((item, position) => position !== layoutRow.index))
                    }
                }
            }
        }
        SettingsRow {
            visible: root.section === "keyboard" && root.layouts.length < Rules.maxLayouts && root.addable.length > 0
            width: rows.width
            label: root.t("Add a layout")
            PentadComboBox {
                id: addBox
                objectName: "settings-input-add-layout"
                // One field wide, like the variant fields above it.
                implicitWidth: Metrics.settingsFieldWidth
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                model: root.addable.map(item => item.name)
                currentIndex: -1
                displayText: root.t("Choose…")
                accessibleName: root.t("Add a layout")
                enabled: !root.locked
                onActivated: function (choice) {
                    root.setLayouts(root.layouts.concat([
                        {
                            code: root.addable[choice].code,
                            variant: ""
                        }
                    ]));
                    addBox.currentIndex = -1;
                }
            }
        }
        SettingsRow {
            id: switchRow
            readonly property string current: root.input ? Rules.switchOf(root.input.value("kb_options")) : ""
            readonly property var choices: Rules.switchChoices.map(item => ({
                        value: item[0],
                        label: root.t(item[1])
                    })).concat(Rules.switchChoices.some(item => item[0] === current) ? [] : [
                {
                    value: current,
                    label: current
                }
            ])
            visible: root.section === "keyboard" && root.layouts.length > 1
            width: rows.width
            label: root.t("Switch layouts with")
            modified: !!root.input && root.input.overridden("kb_options")
            onResetRequested: root.input.reset(["kb_options"])
            PentadComboBox {
                id: switchBox
                objectName: "settings-input-switch"
                implicitWidth: Metrics.settingsFieldWidth
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                model: switchRow.choices
                textRole: "label"
                valueRole: "value"
                currentIndex: Math.max(0, switchRow.choices.findIndex(item => item.value === switchRow.current))
                accessibleName: switchRow.label
                enabled: !root.locked
                onActivated: function (choice) {
                    root.input.set({
                        kb_options: Rules.withSwitch(root.input.value("kb_options"), switchRow.choices[choice].value)
                    });
                    switchBox.currentIndex = Qt.binding(() => Math.max(0, switchRow.choices.findIndex(item => item.value === switchRow.current)));
                }
            }
        }

        // ---- plain options ----
        Repeater {
            model: root.absent ? [] : root.specs
            delegate: SettingsRow {
                id: optionRow
                required property var modelData
                readonly property var current: root.input ? root.input.value(modelData.key) : modelData.fallback
                width: rows.width
                label: root.t(modelData.label)
                helpText: modelData.help ? root.t(modelData.help) : ""
                modified: !!root.input && root.input.overridden(modelData.key)
                onResetRequested: root.input.reset([modelData.key])
                Loader {
                    width: parent ? parent.width : implicitWidth
                    sourceComponent: optionRow.modelData.kind === "boolean" ? toggleComponent : optionRow.modelData.kind === "select" ? selectComponent : sliderComponent
                    Component {
                        id: toggleComponent
                        PentadToggle {
                            objectName: "settings-input-" + optionRow.modelData.key
                            implicitHeight: Metrics.controlSmall
                            accessibleName: optionRow.label
                            checked: optionRow.current === true
                            requestedEnabled: !root.locked
                            onToggled: {
                                root.input.set({
                                    [optionRow.modelData.key]: checked
                                });
                                checked = Qt.binding(() => optionRow.current === true);
                            }
                        }
                    }
                    Component {
                        id: selectComponent
                        PentadSegmented {
                            objectName: "settings-input-" + optionRow.modelData.key
                            accessibleName: optionRow.label
                            implicitHeight: Metrics.controlSmall
                            segmentMinimumWidth: Metrics.space6 * 2
                            options: optionRow.modelData.choices.map(item => ({
                                        value: item[0],
                                        label: root.t(item[1])
                                    }))
                            value: optionRow.current
                            enabled: !root.locked
                            onActivated: choice => root.input.set({
                                    [optionRow.modelData.key]: choice
                                })
                        }
                    }
                    Component {
                        id: sliderComponent
                        SettingsSliderEditor {
                            objectName: "settings-input-slider-" + optionRow.modelData.key
                            // Every slider on the panel gets the same number box, so the tracks line up.
                            minimumNumberWidth: 2 * Metrics.space6 + Metrics.space5
                            owner: QtObject {
                                readonly property var item: ({
                                        min: optionRow.modelData.min,
                                        max: optionRow.modelData.max,
                                        step: optionRow.modelData.step,
                                        kind: optionRow.modelData.kind,
                                        unit: optionRow.modelData.unit ? root.t(optionRow.modelData.unit) : undefined
                                    })
                                readonly property string labelText: optionRow.label
                                readonly property var displayed: optionRow.current
                                readonly property var confirmed: optionRow.current
                                readonly property bool blocked: root.locked
                                function clampNumber(value) {
                                    const clamped = Math.min(item.max, Math.max(item.min, value));
                                    return item.kind === "integer" ? Math.round(clamped) : Math.round(clamped * 1000) / 1000;
                                }
                                function change(value) {
                                    root.input.set({
                                        [optionRow.modelData.key]: clampNumber(value)
                                    });
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- gestures (touchpad only) ----
        // Each gesture Pentad adds to Hyprland, with its own switch; hidden with no touchpad.
        Repeater {
            model: root.section === "touchpad" && !root.absent ? Rules.gestures : []
            delegate: SettingsRow {
                id: gestureRow
                required property var modelData
                readonly property bool current: root.input ? root.input.gestures[modelData.id] === true : modelData.fallback
                width: rows.width
                label: root.t(modelData.label)
                helpText: root.t(modelData.help)
                PentadToggle {
                    objectName: "settings-input-gesture-" + gestureRow.modelData.id
                    implicitHeight: Metrics.controlSmall
                    accessibleName: gestureRow.label
                    checked: gestureRow.current
                    requestedEnabled: !root.locked
                    onToggled: {
                        root.input.setGesture(gestureRow.modelData.id, checked);
                        checked = Qt.binding(() => gestureRow.current);
                    }
                }
            }
        }
    }
}
