pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/input-settings.mjs" as Rules

// Settings → Input: keyboard layouts, typing, mouse and touchpad. Every row shows the value in effect
// (an override from input.json, else what Hyprland reports) and is marked when Pentad overrides it;
// resetting a row hands the option back to the Hyprland configuration.
Item {
    id: root
    required property var services
    // "input-keyboard", "input-typing", "input-mouse" or "input-touchpad"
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
    // The layout whose variants and actions are shown; the default one until another is picked.
    property string selectedCode: ""
    readonly property int selectedIndex: Math.max(0, layouts.findIndex(layout => layout.code === selectedCode))
    readonly property var selected: layouts.length > 0 ? layouts[selectedIndex] : null
    // The "Add a layout" search is open.
    property bool adding: false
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
    function addLayout(code) {
        if (layouts.length >= Rules.maxLayouts || layouts.some(layout => layout.code === code))
            return;
        setLayouts(layouts.concat([
            {
                code: code,
                variant: ""
            }
        ]));
        selectedCode = code;
        adding = false;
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
        // The layouts are chips: picking one opens its variants and actions below; the first one is
        // the one a session starts with. Adding is a button that opens a search with chips to pick.
        SettingsRow {
            id: layoutsRow
            visible: root.section === "keyboard"
            width: rows.width
            wideControl: true
            label: root.t("Layouts")
            helpText: root.t("The first layout is used when a session starts.")
            modified: !!root.input && root.input.overridden("kb_layout")
            onResetRequested: root.input.reset(["kb_layout", "kb_variant"])
            Flow {
                objectName: "settings-input-layouts"
                width: parent ? parent.width : implicitWidth
                spacing: Metrics.space1
                layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                Repeater {
                    model: root.layouts
                    delegate: PentadChip {
                        id: layoutChip
                        required property var modelData
                        required property int index
                        objectName: "settings-input-layout-" + modelData.code
                        text: root.layoutName(modelData)
                        checked: root.selectedIndex === index
                        enabled: !root.locked
                        Accessible.onPressAction: if (enabled)
                            toggled()
                        onToggled: {
                            root.selectedCode = layoutChip.modelData.code;
                            root.adding = false;
                        }
                    }
                }
                PentadButton {
                    objectName: "settings-input-add-layout"
                    visible: root.layouts.length < Rules.maxLayouts && root.addable.length > 0
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    leadingIcon: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                    text: root.t("Add a layout")
                    requestedEnabled: !root.locked
                    onClicked: {
                        root.adding = !root.adding;
                        layoutSearch.text = "";
                        if (root.adding)
                            Qt.callLater(() => layoutSearch.forceActiveFocus());
                    }
                }
            }
        }
        SettingsRow {
            id: addRow
            readonly property var matches: Rules.matchLayouts(root.addable, layoutSearch.text, 18)
            visible: root.section === "keyboard" && root.adding
            width: rows.width
            wideControl: true
            label: root.t("Add a layout")
            Column {
                width: parent ? parent.width : implicitWidth
                spacing: Metrics.space2
                PentadTextField {
                    id: layoutSearch
                    objectName: "settings-input-layout-search"
                    capsule: Metrics.settingsFieldCapsule
                    width: Math.min(parent.width, Metrics.settingsFieldWidth)
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    placeholderText: root.t("Search layouts")
                    enabled: !root.locked
                    Keys.onEscapePressed: root.adding = false
                    onAccepted: if (addRow.matches.length > 0)
                        root.addLayout(addRow.matches[0].code)
                }
                Flow {
                    objectName: "settings-input-layout-matches"
                    width: parent.width
                    spacing: Metrics.space1
                    layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                    Repeater {
                        model: addRow.matches
                        delegate: PentadChip {
                            required property var modelData
                            objectName: "settings-input-add-" + modelData.code
                            text: modelData.name
                            enabled: !root.locked
                            Accessible.onPressAction: if (enabled)
                                toggled()
                            onToggled: root.addLayout(modelData.code)
                        }
                    }
                }
                PentadText {
                    visible: addRow.matches.length === 0
                    text: root.t("No layouts match")
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
            }
        }
        SettingsRow {
            id: selectedRow
            visible: root.section === "keyboard" && root.layouts.length > 1 && !!root.selected
            width: rows.width
            label: root.selected ? root.names[root.selected.code] || root.selected.code : ""
            Row {
                spacing: Metrics.space2
                PentadButton {
                    objectName: "settings-input-up"
                    visible: root.selectedIndex > 0
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    text: root.t("Make default")
                    requestedEnabled: !root.locked
                    onClicked: {
                        const list = root.layouts.slice();
                        const moved = list.splice(root.selectedIndex, 1)[0];
                        root.setLayouts([moved].concat(list));
                    }
                }
                PentadButton {
                    objectName: "settings-input-remove"
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    text: root.t("Remove")
                    requestedEnabled: !root.locked
                    onClicked: {
                        const index = root.selectedIndex;
                        const list = root.layouts.filter((item, position) => position !== index);
                        root.selectedCode = list.length > 0 ? list[Math.max(0, index - 1)].code : "";
                        root.setLayouts(list);
                    }
                }
            }
        }
        // A layout can have dozens of variants (German has twenty), so they are a list in one row's
        // room, not a wall of chips that pushes the card down.
        SettingsRow {
            id: variantRow
            readonly property var variants: root.selected ? Rules.variantsOf(root.selected.code, root.names) : []
            readonly property var options: [{ value: "", label: root.t("Standard") }]
                .concat(variants.map(item => ({ value: item.variant, label: item.name })))
            visible: root.section === "keyboard" && variants.length > 0
            width: rows.width
            label: root.selected ? root.t("Variant of {layout}", {
                layout: root.names[root.selected.code] || root.selected.code
            }) : ""
            PentadComboBox {
                id: variantPicker
                objectName: "settings-input-variants"
                implicitHeight: Metrics.controlSmall
                width: Metrics.settingsFieldWidth
                fill: Theme.tokens.surfaceOverlay
                enabled: !root.locked
                model: variantRow.options
                textRole: "label"
                valueRole: "value"
                accessibleName: variantRow.label
                currentIndex: Math.max(0, variantRow.options.findIndex(item => !!root.selected && item.value === root.selected.variant))
                onActivated: function(index) {
                    const choice = variantRow.options[index];
                    if (!choice || !root.selected) return;
                    const list = root.layouts.slice();
                    list[root.selectedIndex] = { code: root.selected.code, variant: choice.value };
                    root.setLayouts(list);
                    currentIndex = Qt.binding(() => Math.max(0, variantRow.options.findIndex(item => !!root.selected && item.value === root.selected.variant)));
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
            wideControl: true
            label: root.t("Switch layouts with")
            modified: !!root.input && root.input.overridden("kb_options")
            onResetRequested: root.input.reset(["kb_options"])
            Flow {
                objectName: "settings-input-switch"
                width: parent ? parent.width : implicitWidth
                spacing: Metrics.space1
                layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                Accessible.name: switchRow.label
                Accessible.role: Accessible.List
                Repeater {
                    model: switchRow.choices
                    delegate: PentadChip {
                        required property var modelData
                        objectName: "settings-input-switch-" + (modelData.value || "bar")
                        text: modelData.label
                        checked: switchRow.current === modelData.value
                        enabled: !root.locked
                        Accessible.onPressAction: if (enabled)
                            toggled()
                        onToggled: if (!checked)
                            root.input.set({
                                kb_options: Rules.withSwitch(root.input.value("kb_options"), modelData.value)
                            })
                    }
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
