pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Rules
import "../../logic/voice.mjs" as Voice

// Settings → Sound → Microphone → Fine tuning: the microphone's filters as five plain sliders
// (logic/voice.mjs). They move the same filters the full list below shows.
Column {
    id: root
    required property var services
    readonly property var filters: services.soundFilters || null
    readonly property var chain: filters ? filters.chain(Rules.MIC_CHAIN) : ({
            on: false,
            modules: []
        })
    readonly property var capabilities: filters ? filters.capabilities : null
    readonly property bool editable: !!filters && filters.writable && capabilities.known && filters.phase === ""
    readonly property string deepPackage: Rules.missing("deep", capabilities)
    objectName: "settings-section-fields"

    function t(source, args) {
        return services.text(source, args);
    }
    function apply(next) {
        // The first slider a person moves is also the wish to hear it.
        filters.setChain(Rules.MIC_CHAIN, chain.modules.length ? next : Object.assign({}, next, {
            on: true
        }));
    }

    property var held: null
    Component.onCompleted: {
        held = filters;
        if (held)
            held.acquire("settings-voice-tuning");
    }
    Component.onDestruction: if (held)
        held.release("settings-voice-tuning")

    Repeater {
        model: Voice.parts.length
        delegate: SettingsRow {
            id: line
            required property int index
            readonly property var part: Voice.parts[index]
            readonly property var reading: Voice.readPart(root.chain, part.key)
            width: root.width
            label: reading.own ? root.t("{setting}: your own", {
                setting: root.t(part.label)
            }) : root.t(part.label)
            helpText: reading.own ? root.t("The equalizer holds a curve of your own. Moving this slider replaces it.") : part.help === "" ? "" : root.t(part.help)
            infoAccessibleName: root.t("About this setting")
            controlWidth: 2 * Metrics.settingsFieldWidth
            Row {
                width: parent ? parent.width : 2 * Metrics.settingsFieldWidth
                spacing: Metrics.space3
                PentadText {
                    id: low
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2 * Metrics.space6
                    horizontalAlignment: Text.AlignRight
                    role: "caption"
                    color: Theme.tokens.textMuted
                    text: root.t(line.part.low)
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadSlider {
                    objectName: "settings-voice-" + line.part.key
                    width: parent.width - low.width - high.width - 2 * parent.spacing
                    implicitHeight: Metrics.controlSmall
                    from: line.part.min
                    to: Voice.PART_MAX
                    stepSize: Voice.PART_STEP
                    snapMode: Slider.SnapAlways
                    value: line.reading.value
                    accessibleName: root.t(line.part.label)
                    valueText: line.reading.own ? root.t("Your own") : Rules.gainText(value)
                    enabled: root.editable && Voice.partWorks(line.part.key, root.capabilities)
                    onMoved: root.apply(Voice.setPart(root.chain, line.part.key, value, root.capabilities))
                }
                PentadText {
                    id: high
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2 * Metrics.space6
                    horizontalAlignment: Text.AlignRight
                    role: "caption"
                    color: Theme.tokens.textMuted
                    text: root.t(line.part.high)
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
        }
    }
    SettingsRow {
        id: deep
        readonly property bool installing: root.deepPackage !== "" && root.filters.installing === root.deepPackage
        width: root.width
        label: root.deepPackage === "" || root.capabilities.pacman ? root.t("Remove noise with DeepFilterNet") : root.t("{filters}: needs {package}", {
            filters: "DeepFilterNet",
            package: root.deepPackage
        })
        helpText: root.t("A neural network that keeps the voice cleaner than the usual noise removal. It takes much more processor time, so it is off unless you want it.")
        infoAccessibleName: root.t("About this setting")
        pending: installing
        PentadToggle {
            objectName: "settings-voice-deep"
            visible: root.deepPackage === ""
            anchors.right: parent ? parent.right : undefined
            implicitHeight: Metrics.controlSmall
            accessibleName: root.t("Remove noise with DeepFilterNet")
            checked: Voice.usesDeep(root.chain)
            requestedEnabled: root.editable
            onToggled: {
                root.apply(Voice.setDeep(root.chain, checked, root.capabilities));
                checked = Qt.binding(function () {
                    return Voice.usesDeep(root.chain);
                });
            }
        }
        PentadButton {
            objectName: "settings-voice-deep-install"
            visible: root.deepPackage !== "" && root.capabilities.pacman
            anchors.right: parent ? parent.right : undefined
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
            text: root.t("Install")
            accessibleName: root.t("Install {package}", {
                package: root.deepPackage
            })
            requestedEnabled: root.editable && root.filters.installing === ""
            onClicked: root.filters.install(root.deepPackage)
        }
    }
    Repeater {
        model: Voice.missingForParts(root.capabilities)
        delegate: SettingsRow {
            id: missing
            required property var modelData
            width: root.width
            label: root.t("{filters}: needs {package}", {
                filters: modelData.labels.map(function (label) {
                    return root.t(label);
                }).join(", "),
                package: modelData.name
            })
            pending: root.filters.installing === modelData.name
            PentadButton {
                objectName: "settings-voice-install-" + missing.modelData.name
                visible: root.capabilities.pacman
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.t("Install")
                requestedEnabled: root.editable && root.filters.installing === ""
                onClicked: root.filters.install(missing.modelData.name)
            }
        }
    }
    SettingsRow {
        visible: !!root.filters && root.filters.installError !== ""
        width: root.width
        label: root.t("Could not install the package.")
    }
}
