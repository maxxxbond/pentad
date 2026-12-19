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
    PentadButton {
        id: model
        objectName: root.modelObjectName
        visible: root.showModel
        Layout.maximumWidth: Math.max(Metrics.controlSmall, root.width - (threads.visible ? threads.implicitWidth : 0)
            - (settings.visible ? settings.width + root.spacing : 0)
            - (accessory.visible ? accessory.width + root.spacing : 0) - 2 * root.spacing)
        Layout.preferredWidth: Metrics.controlMedium * 5
        Layout.fillWidth: false
        controlHeight: Metrics.controlSmall
        restFill: Theme.tokens.surfaceOverlay
        text: root.modelName || root.t("Choose a model")
        contentItem: Item {
            PentadText {
                anchors { left: parent.left; right: indicator.left; rightMargin: Metrics.space1; verticalCenter: parent.verticalCenter }
                text: model.text
                textFormat: Text.PlainText
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
            PentadChevron {
                id: indicator
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                direction: root.modelMenuOpen ? "up" : "down"
                pixelSize: Metrics.statusIcon
                color: Theme.tokens.textMuted
                Accessible.ignored: true
            }
        }
        Accessible.expandable: true
        Accessible.expanded: root.modelMenuOpen
        accessibleName: root.modelName ? root.t("Model: {model}. Choose another", { model: root.modelName }) : root.t("Choose a model")
        onClicked: root.pickModel()
        Keys.onDownPressed: event => { if (!event.isAutoRepeat && !root.modelMenuOpen) root.pickModel(); }
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.pickModel(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.pickModel(); }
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
                PentadText {
                    text: root.t("Threads")
                    role: "caption"
                    color: Theme.tokens.text
                    Accessible.ignored: true
                }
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
        onClicked: root.browseThreads()
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.browseThreads(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.browseThreads(); }
    }
}
