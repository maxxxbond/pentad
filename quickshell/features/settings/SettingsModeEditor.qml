pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/modes.mjs" as Model
import "../../logic/wallpaper.mjs" as Pictures

Column {
    id: root
    required property var services
    required property var initial
    property string picture: initial.wallpaper
    property string layoutId: initial.layout
    property string modeIcon: initial.icon
    property string dnd: initial.dnd
    property var appIds: initial.apps.slice()
    property string pickerError: ""
    property bool alive: true
    signal submitted(var mode)
    signal canceled()
    readonly property var layoutOptions: [{ id: '', label: t("Leave unchanged") }].concat(services.modes.layouts)
        .concat(layoutId && !services.modes.layouts.some(item => item.id === layoutId) ? [{ id: layoutId, label: layoutId }] : [])
    readonly property var appOptions: [{ id: '', name: t("Choose an app") }].concat(services.modes.applications.filter(app => appIds.indexOf(app.id) < 0))
    spacing: Metrics.space2
    function t(source, args) { return services.text(source, args); }
    function choosePicture() {
        pickerError = '';
        services.filePicker.pick({ owner: root, title: t("Choose wallpaper"), multiple: false,
            filters: [t('Pictures ({types})', { types: Pictures.imageExtensions.map(ext => '*.' + ext + ' *.' + ext.toUpperCase()).join(' ') })],
            done: reply => {
                if (!root.alive) return;
                if (reply.ok && reply.uris?.length) root.picture = Pictures.collapseHome(Pictures.fileUrlToPath(reply.uris[0]), root.services.wallpaper.home);
                else if (!reply.ok && !reply.cancelled) root.pickerError = root.t("Could not choose a picture. Try again.");
            } });
    }
    Component.onDestruction: {
        alive = false;
        if (services.filePicker.request?.owner === root) services.filePicker.cancel();
    }
    onVisibleChanged: if (!visible && services.filePicker.request?.owner === root) services.filePicker.cancel()
    SettingsRow {
        width: root.width
        label: root.t("Name")
        PentadTextField {
            id: nameField
            objectName: "settings-mode-name"
            text: root.initial.name
            accessibleName: root.t("Name")
            maximumLength: 48
            implicitHeight: Metrics.controlSmall
            capsule: Metrics.settingsFieldCapsule
            onAccepted: saveButton.clicked()
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Icon")
        PentadSegmented {
            accessibleName: root.t("Icon")
            implicitHeight: Metrics.controlSmall
            segmentMinimumWidth: Metrics.controlSmall
            value: root.modeIcon
            options: Model.icons.map((icon, index) => ({ value: icon, label: root.t("Mode icon {number}", { number: index + 1 }),
                icon: Qt.resolvedUrl("../../assets/icons/" + icon), iconOnly: true }))
            onActivated: value => root.modeIcon = value
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Wallpaper")
        wideControl: true
        Column {
            width: parent ? parent.width : 0
            spacing: Metrics.space2
            PentadText {
                width: parent.width
                text: root.picture || root.t("Leave unchanged")
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
                color: Theme.tokens.textMuted
                role: "caption"
            }
            Row {
                spacing: Metrics.space2
                PentadButton {
                    text: root.t("Choose picture…")
                    controlHeight: Metrics.controlSmall
                    requestedEnabled: !root.services.filePicker.busy
                    onClicked: root.choosePicture()
                }
                PentadButton {
                    text: root.t("Clear")
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    requestedEnabled: root.picture !== ''
                    onClicked: root.picture = ''
                }
            }
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Layout")
        PentadComboBox {
            objectName: "settings-mode-layout"
            accessibleName: root.t("Layout")
            implicitHeight: Metrics.controlSmall
            model: root.layoutOptions.map(item => root.t(item.label))
            currentIndex: root.layoutOptions.findIndex(item => item.id === root.layoutId)
            onActivated: index => root.layoutId = root.layoutOptions[index].id
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Do not disturb")
        wideControl: true
        PentadSegmented {
            objectName: "settings-mode-dnd"
            accessibleName: root.t("Do not disturb")
            width: parent ? parent.width : implicitWidth
            implicitHeight: Metrics.controlSmall
            value: root.dnd
            options: [{ value: 'leave', label: root.t("Leave unchanged") }, { value: 'on', label: root.t("On") }, { value: 'off', label: root.t("Off") }]
            onActivated: value => root.dnd = value
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Apps")
        helpText: root.t("Only apps that are not open will start. Turning a mode off leaves them open.")
        wideControl: true
        Column {
            width: parent ? parent.width : 0
            spacing: Metrics.space2
            Flow {
                id: appChips
                width: parent.width
                spacing: Metrics.space1
                Repeater {
                    model: root.appIds
                    delegate: PentadButton {
                        required property string modelData
                        readonly property string appName: root.services.modes.applications.find(app => app.id === modelData)?.name || modelData
                        text: appName
                        width: Math.min(implicitWidth, appChips.width)
                        accessibleName: root.t("Remove {name}", { name: appName })
                        controlHeight: Metrics.controlSmall
                        onClicked: root.appIds = root.appIds.filter(id => id !== modelData)
                    }
                }
            }
            PentadComboBox {
                objectName: "settings-mode-apps"
                accessibleName: root.t("Choose an app")
                width: parent.width
                implicitHeight: Metrics.controlSmall
                enabled: root.appIds.length < Model.MAX_APPS
                model: root.appOptions
                textRole: 'name'
                currentIndex: 0
                onActivated: index => {
                    if (index > 0) root.appIds = root.appIds.concat([root.appOptions[index].id]);
                    currentIndex = 0;
                }
            }
        }
    }
    SettingsRow {
        width: root.width
        label: root.pickerError
        error: root.pickerError !== ''
        Row {
            spacing: Metrics.space2
            PentadButton {
                text: root.t("Cancel")
                variant: "quiet"
                controlHeight: Metrics.controlSmall
                onClicked: root.canceled()
            }
            PentadButton {
                id: saveButton
                objectName: "settings-mode-save"
                text: root.t("Save")
                variant: "primary"
                controlHeight: Metrics.controlSmall
                requestedEnabled: nameField.text.trim() !== ''
                onClicked: if (nameField.text.trim()) root.submitted({ id: root.initial.id, name: nameField.text.trim(),
                    icon: root.modeIcon, wallpaper: root.picture, layout: root.layoutId, dnd: root.dnd, apps: root.appIds })
            }
        }
    }
}
