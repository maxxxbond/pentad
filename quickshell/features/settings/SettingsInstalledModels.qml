pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/models-settings.mjs" as Rules

// "Installed models": one card per model a local Ollama lists, with its size in large tabular
// figures, its capability chips and, while it is in memory, a pulsing dot and a local tint. A model
// larger than the graphics memory is marked; a relayed cloud model shows "cloud" instead of a size.
Item {
    id: root
    required property var services
    readonly property var ms: services ? services.modelSettings : null
    readonly property var document: ms ? ms.document : null
    readonly property var tr: services.i18n
    readonly property var cards: ms ? Rules.installedModels(document, ms.lists, ms.loaded, ms.vram) : []
    readonly property var locals: Rules.localOllamaProviders(document)
    readonly property string view: {
        if (!locals.length) return "none";
        if (cards.length) return "ready";
        const entries = locals.map(function(provider) { return root.ms ? root.ms.lists[provider.id] : null; });
        if (entries.some(function(entry) { return !entry || entry.state === "loading"; })) return "loading";
        if (entries.every(function(entry) { return entry && (entry.reason === "safe-mode" || entry.reason === "preview"); })) return "off";
        if (entries.every(function(entry) { return entry && entry.state === "error"; })) return "error";
        return "empty";
    }
    readonly property int columns: width >= 600 ? 3 : width >= 380 ? 2 : 1
    readonly property real gap: Metrics.settingsCardGap
    readonly property real cardWidth: Math.floor((width - gap * (columns - 1)) / columns)
    readonly property real pad: Metrics.space4
    readonly property real minimumCardHeight: 116
    readonly property color localInk: Rules.hue(Theme.config.appearance, "local")
    property Item hintedTitle: null
    property string hintedName: ""
    property bool hoveringTitle: false
    objectName: "settings-installed-models"
    implicitHeight: root.view === "ready" ? grid.height : note.implicitHeight + 2 * Metrics.space3

    function t(source, args) { return services.text(source, args); }
    function chipLabel(chip) { return chip === "vision" ? t("vision") : chip; }
    function chipInk(chip) {
        if (chip === "vision") return Rules.hue(Theme.config.appearance, "vision");
        if (chip === "embedding") return Rules.hue(Theme.config.appearance, "embed");
        return Theme.tokens.textMuted;
    }

    property var held: null
    function hold() {
        if (visible && ms && !held) {
            held = ms;
            held.acquire();
        } else if ((!visible || !ms) && held) {
            held.release();
            held = null;
        }
    }
    onVisibleChanged: hold()
    Component.onCompleted: hold()
    Component.onDestruction: if (held) held.release()

    ContinuousSurface {
        visible: root.view !== "ready"
        width: root.width
        height: root.implicitHeight
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
        PentadText {
            id: note
            objectName: "settings-installed-models-note"
            x: Metrics.settingsRowInset
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 2 * Metrics.settingsRowInset
            text: root.view === "none" ? root.t("No local Ollama is connected.")
                : root.view === "loading" ? root.t("Loading the list…")
                : root.view === "error" ? root.t("Ollama does not answer.")
                : root.view === "off" ? root.t("Safe mode does not read the models.")
                : root.t("Ollama has no models yet.")
            textFormat: Text.PlainText
            color: Theme.tokens.textMuted
        }
    }

    GridLayout {
        id: grid
        visible: root.view === "ready"
        width: root.width
        columns: root.columns
        columnSpacing: root.gap
        rowSpacing: root.gap
        uniformCellHeights: true
        Repeater {
            model: root.cards
            delegate: SettingsTintCard {
                id: card
                required property var modelData
                objectName: "settings-installed-model-" + modelData.name
                Layout.minimumWidth: root.cardWidth
                Layout.maximumWidth: root.cardWidth
                Layout.preferredHeight: Math.max(root.minimumCardHeight, modelContent.implicitHeight + 2 * root.pad)
                Layout.fillHeight: true
                readonly property var sizeText: Rules.formatBytes(modelData.sizeBytes, root.tr)
                hue: modelData.loaded ? root.localInk : "transparent"
                tint: 0.12
                raised: modelData.loaded

                Column {
                    id: modelContent
                    x: root.pad
                    y: root.pad
                    width: Math.max(0, card.width - 2 * root.pad)
                    spacing: Metrics.space2

                    PentadText {
                        id: title
                        objectName: "settings-installed-model-title"
                        width: parent.width
                        text: card.modelData.title
                        textFormat: Text.PlainText
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        Accessible.name: card.modelData.name

                        HoverHandler {
                            enabled: title.truncated || title.text !== card.modelData.name
                            onHoveredChanged: {
                                if (hovered) {
                                    root.hintedTitle = title;
                                    root.hintedName = card.modelData.name;
                                    root.hoveringTitle = true;
                                } else if (root.hintedTitle === title) {
                                    root.hoveringTitle = false;
                                }
                            }
                        }
                    }

                    Flow {
                        id: facts
                        width: parent.width
                        spacing: Metrics.space2
                        Row {
                            spacing: Metrics.space1
                            PentadText {
                                id: sizeValue
                                objectName: "settings-installed-size-" + card.modelData.name
                                text: card.modelData.cloud ? root.t("cloud") : card.sizeText.value
                                textFormat: Text.PlainText
                                role: "title"
                                font.weight: Font.Bold
                                font.features: ({ tnum: 1 })
                                color: card.modelData.cloud ? Rules.hue(Theme.config.appearance, "cloud") : Theme.tokens.text
                                wrapMode: Text.NoWrap
                            }
                            PentadText {
                                visible: !card.modelData.cloud
                                anchors.baseline: sizeValue.baseline
                                text: card.sizeText.unit
                                textFormat: Text.PlainText
                                color: Theme.tokens.textMuted
                                font.weight: Font.Medium
                                wrapMode: Text.NoWrap
                            }
                        }

                        Item {
                            id: stateTag
                            visible: card.modelData.loaded || card.modelData.tooBig
                            readonly property bool warning: !card.modelData.loaded && card.modelData.tooBig
                            readonly property color ink: warning ? Rules.hue(Theme.config.appearance, "cloud") : Theme.tokens.textMuted
                            readonly property int inset: warning ? Metrics.space2 : 0
                            readonly property int leading: pulse.visible ? pulse.width + Metrics.space2 : 0
                            width: Math.min(facts.width, statusText.implicitWidth + 2 * inset + leading)
                            implicitHeight: Math.max(Metrics.space5, statusText.implicitHeight + (warning ? Metrics.space1 : 0))

                            Rectangle {
                                visible: stateTag.warning
                                anchors.fill: parent
                                radius: Metrics.radiusPill
                                color: Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(stateTag.ink, 0.12))
                            }
                            Item {
                                id: pulse
                                visible: card.modelData.loaded
                                width: visible ? Metrics.space2 : 0
                                height: Metrics.space2
                                anchors.verticalCenter: parent.verticalCenter
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Metrics.space4
                                    height: width
                                    radius: width / 2
                                    color: Qt.alpha(Theme.tokens.success, 0.18)
                                    SequentialAnimation on scale {
                                        running: card.modelData.loaded && !Theme.tokens.reducedMotion && root.visible
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 0.6; to: 1.15; duration: Motion.long * 3; easing.type: Easing.InOutQuad }
                                        NumberAnimation { from: 1.15; to: 0.6; duration: Motion.long * 3; easing.type: Easing.InOutQuad }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: Theme.tokens.success
                                }
                            }
                            PentadText {
                                id: statusText
                                objectName: "settings-installed-model-status"
                                x: stateTag.inset + stateTag.leading
                                width: Math.max(0, stateTag.width - x - stateTag.inset)
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.modelData.loaded ? root.t("in memory")
                                    : stateTag.warning ? root.t("larger than VRAM") : ""
                                textFormat: Text.PlainText
                                color: stateTag.ink
                                role: "caption"
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: Metrics.space1
                        Repeater {
                            id: chips
                            model: card.modelData.chips
                            delegate: SettingsModelTag {
                                required property string modelData
                                text: root.chipLabel(modelData)
                                ink: root.chipInk(modelData)
                            }
                        }
                        SettingsModelTag {
                            visible: card.modelData.parameterSize !== ""
                            text: card.modelData.parameterSize
                        }
                    }
                }
            }
        }
    }

    // One passive name hint for the whole grid, not a popup in every model delegate.
    PentadHint {
        objectName: "settings-installed-full-model-name"
        parent: root.hintedTitle || root
        text: root.hintedTitle ? root.hintedName : ""
        shown: root.hintedTitle !== null && root.hoveringTitle
    }
}
