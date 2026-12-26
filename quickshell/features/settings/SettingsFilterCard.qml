pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Rules

// One filter of a chain, flat on the section card under a hairline: its switch on the heading's line
// and its numbers below. The heading folds them away. Every change goes to the page as the whole new chain (SettingsSoundFilters.qml).
Column {
    id: root
    required property var services
    required property var chain
    property var module: ({
            id: "",
            type: "gain",
            on: false,
            values: ({})
        })
    property int position: 0
    property bool editable: true
    property bool expanded: false
    // A package this filter still needs, or "".
    property string needs: ""
    signal edited(var chain)
    readonly property var kind: Rules.moduleTypes[module.type]
    readonly property string title: module.type === "plugin" && module.effect ? module.effect.name : t(kind.label)
    readonly property bool works: needs === ""
    objectName: "settings-filter-" + module.id

    function t(source, args) {
        return services.text(source, args);
    }
    function icon(name) {
        return Qt.resolvedUrl("../../assets/icons/material/" + name + "-symbolic.svg");
    }

    Item {
        width: root.width
        implicitHeight: Metrics.settingsRowMinHeight + Metrics.space2
        Rectangle {
            x: Metrics.settingsRowInset
            width: parent.width - 2 * Metrics.settingsRowInset
            height: 1
            color: Theme.tokens.outline
        }
        PentadListRow {
            id: heading
            objectName: "settings-filter-heading-" + root.module.id
            anchors.fill: parent
            anchors.margins: Metrics.space1
            leftPadding: Metrics.settingsRowInset - Metrics.space1
            rightPadding: Metrics.settingsRowInset - Metrics.space1
            iconSource: root.icon(root.kind.icon)
            iconColor: root.module.on && root.works ? Theme.tokens.accent : Theme.tokens.textMuted
            title: root.title
            subtitle: root.works ? Rules.moduleSummary(root.module, root.t) : root.t("Needs {package}", {
                package: root.needs
            })
            Accessible.description: root.expanded ? root.t("Expanded") : root.t("Collapsed")
            onActivated: root.expanded = !root.expanded
            PentadToggle {
                objectName: "settings-filter-switch-" + root.module.id
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                implicitHeight: Metrics.controlSmall
                accessibleName: root.title
                checked: root.module.on
                requestedEnabled: root.editable && root.works
                onToggled: {
                    root.edited(Rules.changeModule(root.chain, root.module.id, {
                        on: checked
                    }));
                    checked = Qt.binding(function () {
                        return root.module.on;
                    });
                }
            }
            PentadChevron {
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                direction: root.expanded ? "up" : "down"
                engaged: heading.hovered || heading.visualFocus
            }
        }
    }

    Loader {
        width: root.width
        active: root.expanded
        visible: active
        sourceComponent: body
    }

    Component {
        id: body
        Column {
            objectName: "settings-section-fields"
            width: root.width

            // ---- equalizer ----
            SettingsRow {
                visible: root.module.type === "eq"
                width: root.width
                label: root.t("Preset")
                PentadComboBox {
                    objectName: "settings-filter-preset-" + root.module.id
                    readonly property string current: root.module.type === "eq" ? Rules.eqPresetOf(root.module.gains) : ""
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: Rules.eqPresets.map(function (preset) {
                        return {
                            value: preset.id,
                            label: root.t(preset.label)
                        };
                    }).concat(current === "" ? [
                        {
                            value: "",
                            label: root.t("Your own")
                        }
                    ] : [])
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: current === "" ? Rules.eqPresets.length : Rules.eqPresets.findIndex(function (preset) {
                        return preset.id === current;
                    })
                    accessibleName: root.t("Preset")
                    enabled: root.editable
                    onActivated: function (index) {
                        if (index < Rules.eqPresets.length)
                            root.edited(Rules.changeModule(root.chain, root.module.id, {
                                gains: Rules.eqPresets[index].gains.slice()
                            }));
                    }
                }
            }
            SettingsRow {
                visible: root.module.type === "eq"
                width: root.width
                wideControl: true
                SoundEqualizer {
                    objectName: "settings-filter-equalizer-" + root.module.id
                    width: parent ? parent.width : implicitWidth
                    services: root.services
                    requestedEnabled: root.editable
                    gains: root.module.gains || []
                    bands: root.module.type === "eq" ? Rules.bandsOf(root.module) : []
                    onMoved: function (index, gain) {
                        const gains = root.module.gains.slice();
                        gains[index] = gain;
                        root.edited(Rules.changeModule(root.chain, root.module.id, {
                            gains: gains
                        }));
                    }
                }
            }

            // ---- headphone correction ----
            Loader {
                width: root.width
                active: root.module.type === "headphones"
                visible: active
                sourceComponent: SettingsHeadphones {
                    services: root.services
                    preset: root.module.preset || null
                    bands: Rules.bandsOf(root.module) || []
                    editable: root.editable
                    onChosen: function (preset) {
                        root.edited(Rules.changeModule(root.chain, root.module.id, {
                            preset: preset
                        }));
                    }
                }
            }

            // ---- numbers ----
            Repeater {
                model: root.kind.params
                delegate: SettingsFilterValue {
                    required property var modelData
                    objectName: "settings-filter-" + root.module.id + "-" + modelData.key
                    visible: root.module.type !== "headphones" || !!root.module.preset
                    width: root.width
                    label: root.t(modelData.label)
                    from: modelData.min
                    to: modelData.max
                    step: modelData.step
                    value: Number(root.module.values[modelData.key])
                    valueText: Rules.valueText(modelData, value)
                    requestedEnabled: root.editable
                    onMoved: function (value) {
                        root.edited(Rules.setValue(root.chain, root.module.id, modelData.key, value));
                    }
                }
            }
            Repeater {
                model: root.module.type === "plugin" && root.module.effect ? root.module.effect.controls.length : 0
                delegate: SettingsRow {
                    id: control
                    required property int index
                    readonly property var item: root.module.effect.controls[index]
                    width: root.width
                    label: item.name
                    controlWidth: item.toggle ? -1 : Metrics.settingsFieldWidth
                    PentadToggle {
                        visible: control.item.toggle
                        anchors.right: parent ? parent.right : undefined
                        implicitHeight: Metrics.controlSmall
                        accessibleName: control.item.name
                        checked: control.item.value > 0
                        requestedEnabled: root.editable
                        onToggled: root.edited(Rules.setControl(root.chain, root.module.id, control.item.name, checked ? 1 : 0))
                    }
                    Row {
                        visible: !control.item.toggle
                        width: Metrics.settingsFieldWidth
                        spacing: Metrics.space3
                        PentadSlider {
                            width: parent.width - number.width - parent.spacing
                            implicitHeight: Metrics.controlSmall
                            from: control.item.min
                            to: control.item.max
                            stepSize: control.item.integer ? 1 : (control.item.max - control.item.min) / 100
                            value: control.item.value
                            accessibleName: control.item.name
                            valueText: number.text
                            enabled: root.editable
                            onMoved: root.edited(Rules.setControl(root.chain, root.module.id, control.item.name, value))
                        }
                        PentadText {
                            id: number
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2 * Metrics.space6
                            horizontalAlignment: Text.AlignRight
                            text: Rules.controlText(control.item)
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            font.features: ({
                                    "tnum": 1
                                })
                        }
                    }
                }
            }

            // ---- place in the chain ----
            SettingsRow {
                width: root.width
                label: root.t("Order")
                helpText: root.t("Sound passes the filters from top to bottom.")
                infoAccessibleName: root.t("About this setting")
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        objectName: "settings-filter-up-" + root.module.id
                        controlHeight: Metrics.controlSmall
                        chevron: "up"
                        accessibleName: root.t("Move {name} up", {
                            name: root.title
                        })
                        restFill: Theme.tokens.surfaceOverlay
                        requestedEnabled: root.editable && root.position > 0
                        onClicked: root.edited(Rules.moveModule(root.chain, root.module.id, root.position - 1))
                    }
                    PentadButton {
                        objectName: "settings-filter-down-" + root.module.id
                        controlHeight: Metrics.controlSmall
                        chevron: "down"
                        accessibleName: root.t("Move {name} down", {
                            name: root.title
                        })
                        restFill: Theme.tokens.surfaceOverlay
                        requestedEnabled: root.editable && root.position < root.chain.modules.length - 1
                        onClicked: root.edited(Rules.moveModule(root.chain, root.module.id, root.position + 1))
                    }
                    PentadButton {
                        objectName: "settings-filter-remove-" + root.module.id
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        text: root.t("Remove")
                        accessibleName: root.t("Remove {name}", {
                            name: root.title
                        })
                        requestedEnabled: root.editable
                        onClicked: root.edited(Rules.removeModule(root.chain, root.module.id))
                    }
                }
            }
        }
    }
}
