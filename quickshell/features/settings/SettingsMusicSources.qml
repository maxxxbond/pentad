pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/music-sources.mjs" as Sources

// Settings → Sound → Player → Music sources: what the idle player offers (logic/music-sources.mjs).
// Every preset with its mark and a switch, the user's own sources with Remove, and a form that adds
// one by name and an app or a link. Every change commits interface.musicSources as one object
// through the settings controller, so it is validated and can be undone.
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var interfaceDocument: documents.interface || ({})
    readonly property var settings: Sources.sourceSettings(interfaceDocument)
    readonly property var list: Sources.allSources(interfaceDocument)
    readonly property bool editable: !!services.settings && !services.safeMode
    property bool adding: false
    property bool invalid: false
    readonly property var item: ({
            key: "musicSources",
            kind: "select",
            document: "interface",
            path: "musicSources"
        })
    objectName: "settings-panel-music-sources"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function commit(next) {
        if (editable && next && Sources.validMusicSources(next))
            services.settings.commit(root.item, next);
    }
    function markOf(source) {
        return Qt.resolvedUrl("../../assets/icons/" + source.mark + "-symbolic.svg");
    }
    function resetForm() {
        nameField.text = "";
        targetField.text = "";
        root.invalid = false;
    }
    function submit() {
        const next = Sources.withCustom(root.settings, nameField.text, targetField.text);
        if (!next) {
            root.invalid = true;
            return;
        }
        root.commit(next);
        root.resetForm();
        root.adding = false;
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

        Repeater {
            model: root.list
            delegate: SettingsRow {
                id: sourceRow
                required property var modelData
                width: rows.width
                label: sourceRow.modelData.id === "local" ? root.t("Music app") : sourceRow.modelData.name
                // Only the local player needs a word; a service opens its app, else its web player.
                helpText: sourceRow.modelData.id === "local" ? root.t("The app set to open music files, or the Music folder when there is none.") : ""
                iconSource: root.markOf(sourceRow.modelData)
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        objectName: "settings-music-source-remove-" + sourceRow.modelData.id
                        visible: !!sourceRow.modelData.custom
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.t("Remove")
                        requestedEnabled: root.editable
                        onClicked: root.commit(Sources.withoutCustom(root.settings, sourceRow.modelData.id))
                    }
                    PentadToggle {
                        objectName: "settings-music-source-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: Metrics.controlSmall
                        accessibleName: root.t("Show {name}", {
                            name: sourceRow.label
                        })
                        checked: sourceRow.modelData.shown
                        enabled: root.editable
                        onToggled: {
                            root.commit(Sources.withShown(root.settings, sourceRow.modelData.id, checked));
                            checked = Qt.binding(() => sourceRow.modelData.shown);
                        }
                    }
                }
            }
        }

        // ---- adding ----
        SettingsRow {
            visible: !root.adding
            width: rows.width
            label: root.t("Another source")
            helpText: root.t("Any service or player: Jellyfin, Plex, Navidrome, a radio station.")
            // A text button's ink ends Metrics.space2 inside its own edge; it hangs past the trailing
            // line by that much, so the words end where the switches above end.
            Item {
                implicitWidth: addButton.implicitWidth - Metrics.space2
                implicitHeight: addButton.implicitHeight
                PentadButton {
                    id: addButton
                    objectName: "settings-music-source-add"
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    leadingIcon: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                    text: root.t("Add a source")
                    requestedEnabled: root.editable && root.settings.custom.length < Sources.CUSTOM_MAX
                    onClicked: {
                        root.resetForm();
                        root.adding = true;
                        nameField.forceActiveFocus();
                    }
                }
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.t("Name")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: nameField
                objectName: "settings-music-source-name"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: "Jellyfin"
                accessibleName: root.t("Name")
                maximumLength: 40
                onAccepted: targetField.forceActiveFocus()
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.t("App or link")
            helpText: root.t("A web address that starts with https://, or the app's desktop file name, such as org.gnome.Rhythmbox3.")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: targetField
                objectName: "settings-music-source-target"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: "https://…"
                accessibleName: root.t("App or link")
                error: root.invalid
                onAccepted: root.submit()
                onTextChanged: root.invalid = false
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.invalid ? root.t("Enter a name and a link that starts with https://, or an app's desktop file name.") : ""
            error: root.invalid
            Row {
                spacing: Metrics.space2
                PentadButton {
                    objectName: "settings-music-source-cancel"
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    text: root.t("Cancel")
                    onClicked: {
                        root.resetForm();
                        root.adding = false;
                    }
                }
                PentadButton {
                    objectName: "settings-music-source-save"
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    text: root.t("Add")
                    requestedEnabled: root.editable && nameField.text.trim() !== "" && targetField.text.trim() !== ""
                    onClicked: root.submit()
                }
            }
        }
    }
}
