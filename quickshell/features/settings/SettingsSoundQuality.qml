pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/signal-path.mjs" as Rules

// Settings → Sound → Devices → Music quality: following the track's sample rate and an output kept for
// music (services/SoundPath.qml).
Column {
    id: root
    required property var services
    readonly property var filters: services.soundFilters || null
    readonly property var path: services.soundPath || null
    readonly property var quality: filters && filters.document.quality ? filters.document.quality : Rules.qualityDefaults
    readonly property bool editable: !!filters && filters.writable && !!path
    readonly property var outputs: {
        const state = services.audio ? services.audio.state : null;
        const found = (state && state.kind === "ready" ? state.value.outputs : []).map(function (device) {
            return {
                value: root.services.audio.outputName(device.id),
                label: device.shortLabel || device.label
            };
        });
        const known = found.some(function (item) {
            return item.value === root.quality.output;
        });
        return [
            {
                value: "",
                label: t("None")
            }
        ].concat(found, quality.output === "" || known ? [] : [
            {
                value: quality.output,
                label: quality.outputLabel || quality.output
            }
        ]);
    }
    objectName: "settings-section-fields"
    function t(source, args) {
        return services.text(source, args);
    }

    SettingsRow {
        width: root.width
        label: root.t("Follow the sample rate of the track")
        helpText: root.t("The device switches to the rate the music was made at, so it is not converted on the way. The rate changes when a sound starts, not while it plays. The island's player then shows what reaches the device. Sound may pause for a moment between tracks.")
        infoAccessibleName: root.t("About this setting")
        PentadToggle {
            objectName: "settings-sound-follow"
            implicitHeight: Metrics.controlSmall
            accessibleName: root.t("Follow the sample rate of the track")
            checked: root.quality.follow
            requestedEnabled: root.editable
            onToggled: {
                root.filters.setQuality({
                    follow: checked
                });
                checked = Qt.binding(function () {
                    return root.quality.follow;
                });
            }
        }
    }
    SettingsRow {
        visible: !!root.path && root.path.followFailed
        width: root.width
        label: root.t("Could not change the sample rates of PipeWire.")
    }
    SettingsRow {
        width: root.width
        label: root.t("Keep a device for music")
        helpText: root.t("Music apps play there alone. Notifications, games and everything else go to another output. It needs a second output.")
        infoAccessibleName: root.t("About this setting")
        PentadComboBox {
            objectName: "settings-sound-music-output"
            implicitHeight: Metrics.controlSmall
            fitContent: true
            fill: Theme.tokens.surfaceOverlay
            model: root.outputs
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, root.outputs.findIndex(function (item) {
                return item.value === root.quality.output;
            }))
            accessibleName: root.t("Keep a device for music")
            enabled: root.editable && (root.outputs.length > 2 || root.quality.output !== "")
            onActivated: function (index) {
                const item = root.outputs[index];
                root.path.keepForMusic(item.value, index > 0 ? item.label : "");
            }
        }
    }
}
