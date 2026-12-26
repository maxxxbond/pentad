pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Finding a headphone model among the bundled AutoEq presets, and the curve of the chosen one.
Column {
    id: root
    required property var services
    property var preset: null
    property var bands: []
    property bool editable: true
    property bool searching: preset === null
    property var found: []
    property bool answered: false
    signal chosen(var preset)
    objectName: "settings-section-fields"

    function t(source, args) {
        return services.text(source, args);
    }
    function detail(item) {
        return [item.kind, item.source].filter(function (part) {
            return !!part;
        }).join(" · ");
    }

    SettingsRow {
        visible: !!root.preset
        width: root.width
        label: root.preset ? root.preset.name : ""
        helpText: root.preset ? root.t("Measured by {source}. Presets come from AutoEq.", {
            source: root.preset.source
        }) : ""
        infoAccessibleName: root.t("About this setting")
        PentadButton {
            objectName: "settings-headphones-change"
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
            text: root.searching ? root.t("Cancel") : root.t("Change")
            requestedEnabled: root.editable
            onClicked: root.searching = !root.searching
        }
    }
    SettingsRow {
        visible: root.searching
        width: root.width
        label: root.t("Headphone model")
        controlWidth: Metrics.settingsFieldWidth
        PentadTextField {
            objectName: "settings-headphones-search"
            width: parent ? parent.width : implicitWidth
            implicitHeight: Metrics.controlSmall
            capsule: Metrics.settingsFieldCapsule
            fill: Theme.tokens.surfaceOverlay
            placeholderText: root.t("Search by name")
            accessibleName: root.t("Headphone model")
            maximumLength: 80
            enabled: root.editable
            onTextChanged: {
                root.answered = false;
                delay.restart();
            }
            Timer {
                id: delay
                interval: 150
                onTriggered: root.services.soundFilters.searchHeadphones(parent.text, function (presets) {
                    if (!root)
                        return;
                    root.found = presets;
                    root.answered = parent.text.trim() !== "";
                })
            }
        }
    }
    Repeater {
        model: root.searching ? root.found : []
        delegate: SettingsChoiceLine {
            required property var modelData
            required property int index
            objectName: "settings-headphones-result-" + index
            width: root.width
            title: modelData.name
            subtitle: root.detail(modelData)
            onActivated: {
                root.chosen(modelData);
                root.searching = false;
            }
        }
    }
    PentadText {
        visible: root.searching && root.answered && root.found.length === 0
        x: Metrics.settingsRowInset
        width: root.width - 2 * Metrics.settingsRowInset
        bottomPadding: Metrics.space3
        role: "caption"
        color: Theme.tokens.textMuted
        text: root.t("No headphones with this name. Try the model number alone.")
    }
    SettingsRow {
        visible: !!root.preset && !root.searching
        width: root.width
        wideControl: true
        SoundCurve {
            width: parent ? parent.width : implicitWidth
            implicitHeight: 3 * Metrics.space6
            height: implicitHeight
            bands: root.bands
        }
    }
}
