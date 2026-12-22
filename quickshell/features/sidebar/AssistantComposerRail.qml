pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/assistant-threads.mjs" as Threads

// The same compact toolbar above the first-message field and the reply field.
RowLayout {
    id: root
    required property var services
    property string modelName: ""
    property bool modelMenuOpen: false
    property string modelObjectName: ""
    property string threadsObjectName: ""
    property bool showModel: true
    property bool showResponseSettings: false
    property bool showThreads: true
    property Component trailingControl: null
    readonly property var groups: Threads.groupThreadRows(services.assistant ? services.assistant.threads : [])
    readonly property real sideWidth: (showResponseSettings ? Metrics.controlSmall + spacing : 0)
        + (accessory.visible ? accessory.width + spacing : 0) + 2 * spacing
    signal pickModel
    signal showSettings
    signal browseThreads
    spacing: Metrics.space1
    height: visible ? Metrics.controlSmall : 0

    function t(source, args) {
        return services.text(source, args);
    }
    function icon(name) {
        return Qt.resolvedUrl("../../assets/icons/material/" + name + "-symbolic.svg");
    }
    Item {
        id: modelSlot
        visible: root.showModel
        // Reserve a stable rail slot, not a long field. Changing the selection, hovering, or
        // opening the chooser must not move Settings or the attachment/thread controls.
        readonly property real budget: Math.max(Metrics.controlSmall,
            root.width - (threads.visible ? threads.implicitWidth : 0) - root.sideWidth)
        Layout.preferredWidth: budget < 2 * Metrics.controlLarge ? Math.min(budget, Metrics.controlLarge)
            : Math.min(budget, 6 * Metrics.controlMedium)
        Layout.minimumWidth: Math.min(Metrics.controlSmall, budget)
        Layout.preferredHeight: Metrics.controlSmall

        PentadButton {
            id: model
            objectName: root.modelObjectName
            readonly property real cueGap: Metrics.space1
            readonly property real compactWidth: Metrics.controlLarge
            readonly property bool compact: !root.modelName || modelSlot.width < 2 * Metrics.controlLarge
                || modelSlot.width < Math.ceil(modelTitle.implicitWidth) + compactWidth + cueGap
            width: Math.min(modelSlot.width, compact ? compactWidth : Math.ceil(modelTitle.implicitWidth) + compactWidth + cueGap)
            height: Metrics.controlSmall
            padding: 0
            variant: "quiet"
            text: root.modelName || root.t("Choose a model")
            background: Rectangle {
                radius: Metrics.radiusSmall
                color: model.down ? Theme.tokens.layerPressed : (root.modelMenuOpen || model.visualFocus)
                    ? Theme.tokens.surfaceOverlay : model.hovered ? Theme.tokens.layerHover : "transparent"
            }
            contentItem: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: model.width < Metrics.panelIcon + Metrics.space3 + model.cueGap ? 0 : model.cueGap
                    PentadIcon {
                        objectName: "assistant-model-compact-glyph"
                        anchors.verticalCenter: parent.verticalCenter
                        source: root.icon("memory")
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.accent
                        Accessible.ignored: true
                    }
                    PentadText {
                        id: modelTitle
                        objectName: "assistant-model-label"
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !model.compact
                        text: root.modelName
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                        Accessible.ignored: true
                    }
                    PentadChevron {
                        objectName: "assistant-model-chevron"
                        anchors.verticalCenter: parent.verticalCenter
                        direction: root.modelMenuOpen ? "down" : "up"
                        engaged: model.hovered || model.activeFocus || root.modelMenuOpen
                        pixelSize: Metrics.space3
                    }
                }
            }
            Accessible.expandable: true
            Accessible.expanded: root.modelMenuOpen
            accessibleName: root.modelName ? root.t("Model: {model}. Choose another", { model: root.modelName }) : root.t("Choose a model")
            onClicked: root.pickModel()
            Keys.onDownPressed: event => { if (!event.isAutoRepeat && !root.modelMenuOpen) root.pickModel(); }
            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.pickModel(); }
            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.pickModel(); }
            PentadToolTip {
                visible: (model.hovered || model.visualFocus) && model.compact && !root.modelMenuOpen
                text: model.text
                above: true
            }
        }
    }
    PentadButton {
        id: settings
        objectName: "thread-response-settings"
        visible: root.showResponseSettings
        Layout.preferredWidth: Metrics.controlSmall
        controlHeight: Metrics.controlSmall
        variant: "quiet"
        iconSource: root.icon("tools/tune")
        accessibleName: root.t("Response settings")
        onClicked: root.showSettings()
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.showSettings(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.showSettings(); }
    }
    Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
    Loader {
        id: accessory
        visible: active
        active: root.trailingControl !== null
        sourceComponent: root.trailingControl
    }
    PentadButton {
        id: threads
        visible: root.showThreads
        objectName: root.threadsObjectName
        // Measure the full label independently of visibility, so switching to the glyph cannot
        // oscillate as the narrower button gives room back to the model.
        readonly property real labeledWidth: threadLabel.implicitWidth + (counts.implicitWidth > 0
            ? root.spacing + counts.implicitWidth : 0) + 2 * Metrics.space2
        readonly property bool compact: root.showModel
            && root.width - root.sideWidth - labeledWidth < Metrics.controlLarge * 2
        controlHeight: Metrics.controlSmall
        implicitWidth: badges.implicitWidth + 2 * Metrics.space2
        restFill: Theme.tokens.surfaceOverlay
        accessibleName: root.t("Threads. Needs you: {needs}. Working: {working}.",
            { needs: root.groups.needs.length, working: root.groups.working.length })
        contentItem: Item {
            Row {
                id: badges
                anchors.centerIn: parent
                spacing: Metrics.space1
                PentadIcon {
                    objectName: "assistant-threads-compact-glyph"
                    visible: threads.compact
                    anchors.verticalCenter: parent.verticalCenter
                    source: root.icon("tools/chat-bubble")
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.text
                    Accessible.ignored: true
                }
                PentadText {
                    id: threadLabel
                    visible: !threads.compact
                    text: root.t("Threads")
                    role: "caption"
                    color: Theme.tokens.text
                    Accessible.ignored: true
                }
                Row {
                    id: counts
                    visible: root.groups.needs.length > 0 || root.groups.working.length > 0
                    spacing: Metrics.space1
                    Repeater {
                        model: [{ count: root.groups.needs.length, symbol: "activity/error", attention: true },
                            { count: root.groups.working.length, symbol: "activity/sync", attention: false }]
                        delegate: Row {
                            id: badge
                            required property var modelData
                            visible: modelData.count > 0
                            spacing: Metrics.space1
                            readonly property color ink: modelData.attention ? Theme.tokens.warning : Theme.tokens.textMuted
                            PentadIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                source: root.icon(badge.modelData.symbol)
                                color: badge.ink
                                pixelSize: Metrics.space3
                                Accessible.ignored: true
                            }
                            PentadText {
                                text: String(badge.modelData.count)
                                color: badge.ink
                                role: "caption"
                                Accessible.ignored: true
                            }
                        }
                    }
                }
            }
        }
        onClicked: root.browseThreads()
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.browseThreads(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.browseThreads(); }
        PentadToolTip {
            visible: threads.compact && (threads.hovered || threads.visualFocus)
            text: threads.accessibleName
        }
    }
}
