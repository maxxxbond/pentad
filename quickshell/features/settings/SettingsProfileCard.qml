pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Filters
import "../../logic/sound-profiles.mjs" as Rules

// One sound profile, flat on the section card: what it changes in the heading, a button to use it now
// and, unfolded, its output, equalizer preset and volume (SettingsSoundProfiles.qml).
Column {
    id: root
    required property var services
    required property string kind
    required property var profile
    property bool editable: true
    property bool divided: false
    property bool active: false
    property bool chosen: false
    property bool expanded: false
    signal folded
    signal edited(var change)
    signal used(bool on)
    readonly property var info: Rules.profileInfo[kind]
    readonly property string title: t(info.label)
    readonly property var audioState: services.audio ? services.audio.state : ({
            kind: "unavailable"
        })
    // A saved device that is away stays in the list under its name.
    readonly property var outputs: {
        const found = (audioState.kind === "ready" ? audioState.value.outputs : []).map(function (device) {
            return {
                value: root.services.audio.outputName(device.id),
                label: device.shortLabel || device.label
            };
        });
        const known = found.some(function (item) {
            return item.value === root.profile.output;
        });
        return [
            {
                value: "",
                label: t("Do not change")
            }
        ].concat(found, profile.output === "" || known ? [] : [
            {
                value: profile.output,
                label: profile.outputLabel || profile.output
            }
        ]);
    }
    readonly property var presets: [
        {
            value: "",
            label: t("Do not change")
        }
    ].concat(Filters.eqPresets.map(function (preset) {
        return {
            value: preset.id,
            label: root.t(preset.label)
        };
    }))
    objectName: "settings-profile-" + kind

    function t(source, args) {
        return services.text(source, args);
    }
    function place(list, value) {
        return Math.max(0, list.findIndex(function (item) {
            return item.value === value;
        }));
    }

    Item {
        width: root.width
        implicitHeight: Metrics.settingsRowMinHeight + Metrics.space2
        Rectangle {
            visible: root.divided
            x: Metrics.settingsRowInset
            width: parent.width - 2 * Metrics.settingsRowInset
            height: 1
            color: Theme.tokens.outline
        }
        PentadListRow {
            id: heading
            objectName: "settings-profile-heading-" + root.kind
            anchors.fill: parent
            anchors.margins: Metrics.space1
            leftPadding: Metrics.settingsRowInset - Metrics.space1
            rightPadding: Metrics.settingsRowInset - Metrics.space1
            iconSource: Qt.resolvedUrl("../../assets/icons/material/" + root.info.icon + "-symbolic.svg")
            iconColor: root.active ? Theme.tokens.accent : Theme.tokens.textMuted
            title: root.title
            subtitle: Rules.profileSummary(root.profile, Filters.eqPresets, root.t)
            Accessible.description: root.expanded ? root.t("Expanded") : root.t("Collapsed")
            onActivated: root.folded()
            PentadButton {
                objectName: "settings-profile-use-" + root.kind
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.chosen ? root.t("Stop") : root.active ? root.t("In use") : root.t("Use now")
                accessibleName: root.chosen ? root.t("Stop using {name}", {
                    name: root.title
                }) : root.t("Use {name} now", {
                    name: root.title
                })
                requestedEnabled: root.editable && (root.chosen || !root.active && Rules.changesSomething(root.profile))
                onClicked: root.used(!root.chosen)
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
        sourceComponent: Column {
            objectName: "settings-section-fields"
            width: root.width
            SettingsRow {
                width: root.width
                label: root.t("Output device")
                PentadComboBox {
                    objectName: "settings-profile-output-" + root.kind
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: root.outputs
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: root.place(root.outputs, root.profile.output)
                    accessibleName: root.t("Output device")
                    enabled: root.editable
                    onActivated: function (index) {
                        root.edited({
                            output: root.outputs[index].value,
                            outputLabel: index > 0 ? root.outputs[index].label : ""
                        });
                    }
                }
            }
            SettingsRow {
                width: root.width
                label: root.t("Equalizer")
                helpText: root.t("Plays instead of the equalizer of the output while the profile is in use. Yours stays saved.")
                infoAccessibleName: root.t("About this setting")
                PentadComboBox {
                    objectName: "settings-profile-preset-" + root.kind
                    implicitHeight: Metrics.controlSmall
                    fitContent: true
                    fill: Theme.tokens.surfaceOverlay
                    model: root.presets
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: root.place(root.presets, root.profile.preset)
                    accessibleName: root.t("Equalizer")
                    enabled: root.editable
                    onActivated: function (index) {
                        root.edited({
                            preset: root.presets[index].value
                        });
                    }
                }
            }
            SettingsRow {
                width: root.width
                label: root.t("Set the volume")
                PentadToggle {
                    objectName: "settings-profile-volume-switch-" + root.kind
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t("Set the volume")
                    checked: root.profile.volume >= 0
                    requestedEnabled: root.editable
                    onToggled: {
                        const now = root.audioState.kind === "ready" && root.audioState.value.output ? root.audioState.value.output.volume : 0.5;
                        root.edited({
                            volume: checked ? now : -1
                        });
                        checked = Qt.binding(function () {
                            return root.profile.volume >= 0;
                        });
                    }
                }
            }
            SettingsFilterValue {
                objectName: "settings-profile-volume-" + root.kind
                visible: root.profile.volume >= 0
                width: root.width
                label: root.t("Volume")
                from: 0
                to: 1
                step: 0.01
                value: Math.max(0, root.profile.volume)
                valueText: Math.round(value * 100) + "%"
                requestedEnabled: root.editable
                onMoved: function (value) {
                    root.edited({
                        volume: value
                    });
                }
            }
        }
    }
}
