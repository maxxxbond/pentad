pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/modes.mjs" as Model

Item {
    id: root
    required property var services
    readonly property var modes: services.modes
    readonly property bool locked: !modes.writable || modes.busy || modes.recovering
    property var edited: null
    objectName: "settings-panel-modes"
    implicitHeight: rows.implicitHeight
    function t(source, args) { return services.text(source, args); }
    function edit(mode) {
        edited = null;
        Qt.callLater(() => root.edited = mode);
    }
    onVisibleChanged: modes.editing = visible
    Component.onCompleted: modes.editing = visible
    Component.onDestruction: modes.editing = false
    Keys.onEscapePressed: event => {
        if (edited) { edited = null; event.accepted = true; }
        else event.accepted = false;
    }
    Column {
        id: rows
        width: parent.width
        spacing: Metrics.space2
        SettingsRow {
            width: rows.width
            label: root.modes.activeId ? root.modes.activeName : root.t("Off")
            helpText: root.t("Turning a mode off restores your desktop. Apps stay open. Changes you make by hand stay.")
            PentadButton {
                text: root.t("Turn off mode")
                controlHeight: Metrics.controlSmall
                requestedEnabled: !root.locked && !!root.modes.activeId
                onClicked: root.modes.turnOff()
            }
        }
        SettingsRow {
            width: rows.width
            visible: root.modes.lastError !== "" || root.modes.recovering || !root.modes.ready
            label: root.modes.lastError || (root.modes.recovering ? root.t("Mode change unfinished") : root.t("Modes unavailable"))
            error: root.modes.lastError !== ""
            PentadButton {
                text: root.t("Try again")
                controlHeight: Metrics.controlSmall
                requestedEnabled: root.modes.writable && !root.modes.busy
                onClicked: root.modes.retry()
            }
        }
        PentadText {
            width: rows.width
            visible: root.modes.skipped.length > 0
            text: root.modes.skippedText()
            role: "caption"
            color: Theme.tokens.textMuted
        }
        SettingsRow {
            width: rows.width
            visible: !root.modes.items.length
            label: root.t("No modes yet")
        }
        Repeater {
            model: root.modes.items
            delegate: SettingsRow {
                id: card
                required property var modelData
                required property int index
                objectName: "settings-mode-" + modelData.id
                width: rows.width
                label: root.modes.nameOf(modelData)
                iconSource: Qt.resolvedUrl("../../assets/icons/" + modelData.icon)
                wideControl: true
                Column {
                    width: parent ? parent.width : 0
                    spacing: Metrics.space2
                    PentadText {
                        width: parent.width
                        text: Model.summary(card.modelData, source => root.t(source))
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    Flow {
                        width: parent.width
                        spacing: Metrics.space2
                        PentadButton {
                            text: root.modes.activeId === card.modelData.id ? root.t("On") : root.t("Turn on")
                            checked: root.modes.activeId === card.modelData.id
                            controlHeight: Metrics.controlSmall
                            requestedEnabled: !root.locked && root.modes.activeId !== card.modelData.id
                            onClicked: root.modes.turnOn(card.modelData.id)
                        }
                        PentadButton {
                            text: root.t("Edit")
                            variant: "quiet"
                            controlHeight: Metrics.controlSmall
                            requestedEnabled: !root.locked
                            onClicked: root.edit(Object.assign({}, card.modelData))
                        }
                        PentadButton {
                            text: root.t("Duplicate")
                            variant: "quiet"
                            controlHeight: Metrics.controlSmall
                            requestedEnabled: !root.locked && root.modes.items.length < Model.MAX_MODES
                            onClicked: {
                                let number = 2;
                                let name = root.t("{name} copy", { name: card.modelData.name.slice(0, 32) });
                                while (root.modes.items.some(mode => mode.name.toLowerCase() === name.toLowerCase()))
                                    name = root.t("{name} copy {number}", { name: card.modelData.name.slice(0, 32), number: number++ });
                                root.modes.put(Object.assign({}, card.modelData, { name }), true);
                            }
                        }
                        PentadButton {
                            text: root.t("Remove")
                            variant: "quiet"
                            controlHeight: Metrics.controlSmall
                            requestedEnabled: !root.locked && root.modes.activeId !== card.modelData.id
                            onClicked: root.modes.remove(card.modelData.id)
                        }
                    }
                }
            }
        }
        SettingsRow {
            width: rows.width
            visible: !root.edited
            PentadButton {
                objectName: "settings-mode-add"
                text: root.t("Add a mode")
                controlHeight: Metrics.controlSmall
                variant: "quiet"
                requestedEnabled: !root.locked && root.modes.items.length < Model.MAX_MODES
                onClicked: root.edit({ id: '', name: '', icon: Model.icons[0], wallpaper: '', layout: '', dnd: 'leave', apps: [] })
            }
        }
        Loader {
            width: rows.width
            active: root.edited !== null
            visible: active
            sourceComponent: Component {
                SettingsModeEditor {
                    services: root.services
                    initial: root.edited
                    enabled: !root.locked
                    onCanceled: root.edited = null
                    onSubmitted: mode => {
                        if (root.modes.put(mode, false)) root.edited = null;
                    }
                }
            }
        }
    }
}
