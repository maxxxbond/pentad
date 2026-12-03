pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings → Date & time → Calendars: the subscribed calendars, each with its state, a switch and
// Remove, and a form that adds an ICS link or a CalDAV account. A password goes to the desktop
// keyring through the calendar service and never into calendars.json.
Item {
    id: root
    required property var services
    readonly property var calendars: services.calendars || null
    readonly property var list: calendars && calendars.document ? calendars.document.sources || [] : []
    readonly property bool locked: !calendars || !calendars.ready
    property bool adding: false
    property bool busy: false
    property string problem: ""
    objectName: "settings-panel-calendars"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    // A short state shown beside the controls, and a longer explanation behind "?" for a problem.
    function statusText(source) {
        if (!source.enabled)
            return root.t("Hidden");
        const status = root.calendars ? root.calendars.status(source.id) : "never";
        const count = root.calendars ? root.calendars.eventCount(source.id) : 0;
        switch (status) {
        case "ok":
            return count === 0 ? root.t("No events") : services.plural(count, "{count} event", "{count} events");
        case "fetching":
        case "never":
            return root.t("Reading…");
        case "unauthorized":
        case "no-password":
            return root.t("Sign-in failed");
        case "offline":
            return root.t("Offline");
        case "not-found":
        case "not-calendar":
            return root.t("Not a calendar");
        case "keyring":
            return root.t("Keyring locked");
        default:
            return root.t("Not read");
        }
    }
    function problemHelp(source) {
        if (!source.enabled || !root.calendars)
            return "";
        switch (root.calendars.status(source.id)) {
        case "ok":
        case "fetching":
        case "never":
            return "";
        case "unauthorized":
        case "no-password":
            return root.t("Remove the calendar and add it again with the right password. Many services want an app password.");
        case "offline":
            return root.t("The server could not be reached. Pentad tries again every 15 minutes.");
        case "not-found":
        case "not-calendar":
            return root.t("This link does not lead to a calendar.");
        case "keyring":
            return root.t("The password could not be read from the keyring. Unlock the keyring and Pentad tries again.");
        default:
            return root.t("The calendar could not be read. Pentad tries again every 15 minutes.");
        }
    }
    function problemText(reason) {
        switch (reason) {
        case "invalid-url":
            return root.t("Enter a link that starts with https:// or webcal://.");
        case "duplicate":
            return root.t("This calendar is already in the list.");
        case "full":
            return root.t("Remove a calendar before adding another.");
        case "keyring":
            return root.t("The password could not be saved in the keyring.");
        default:
            return reason ? root.t("The calendar could not be saved.") : "";
        }
    }
    function resetForm() {
        urlField.text = "";
        nameField.text = "";
        userField.text = "";
        passwordField.text = "";
        root.problem = "";
    }
    function submit() {
        if (root.busy || root.locked)
            return;
        root.busy = true;
        root.problem = "";
        root.calendars.addSource({
            url: urlField.text,
            label: nameField.text,
            user: userField.text,
            password: passwordField.text
        }, function (reason) {
            root.busy = false;
            if (reason) {
                root.problem = reason;
                return;
            }
            root.resetForm();
            root.adding = false;
        });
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

        SettingsRow {
            visible: root.list.length === 0 && !root.adding
            width: rows.width
            label: root.t("No calendars yet")
            helpText: root.t("Add a calendar link (ICS) or a CalDAV account, such as Nextcloud, Fastmail or iCloud.")
        }

        Repeater {
            model: root.list
            delegate: SettingsRow {
                id: sourceRow
                required property var modelData
                width: rows.width
                label: modelData.label
                helpText: root.problemHelp(modelData)
                iconSource: Qt.resolvedUrl("../../assets/icons/tabler/calendar-event-symbolic.svg")
                iconColor: modelData.enabled ? modelData.color : Theme.tokens.textMuted
                error: helpText !== ""
                Row {
                    spacing: Metrics.space2
                    PentadText {
                        objectName: "settings-calendar-status-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.NoWrap
                        color: sourceRow.error ? Theme.tokens.error : Theme.tokens.textMuted
                        text: root.statusText(sourceRow.modelData)
                    }
                    PentadButton {
                        objectName: "settings-calendar-remove-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        restFill: "transparent"
                        ink: Theme.tokens.textMuted
                        text: root.t("Remove")
                        requestedEnabled: !root.locked
                        onClicked: root.calendars.removeSource(sourceRow.modelData.id)
                    }
                    PentadToggle {
                        objectName: "settings-calendar-enabled-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: Metrics.controlSmall
                        accessibleName: root.t("Show {calendar}", {
                            calendar: sourceRow.modelData.label
                        })
                        checked: sourceRow.modelData.enabled
                        requestedEnabled: !root.locked
                        onToggled: {
                            root.calendars.setEnabled(sourceRow.modelData.id, checked);
                            checked = Qt.binding(() => sourceRow.modelData.enabled);
                        }
                    }
                }
            }
        }

        // ---- adding ----
        SettingsRow {
            visible: !root.adding
            width: rows.width
            label: root.list.length > 0 ? root.t("Another calendar") : ""
            PentadButton {
                objectName: "settings-calendar-add"
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.t("Add a calendar")
                requestedEnabled: !root.locked && root.list.length < 16
                onClicked: {
                    root.resetForm();
                    root.adding = true;
                    urlField.forceActiveFocus();
                }
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.t("Link")
            helpText: root.t("The calendar's ICS or CalDAV address.")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: urlField
                objectName: "settings-calendar-url"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: "https://… / webcal://…"
                accessibleName: root.t("Link")
                error: root.problem === "invalid-url" || root.problem === "duplicate"
                enabled: !root.busy
                onAccepted: root.submit()
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.t("Name")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: nameField
                objectName: "settings-calendar-name"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: root.t("Optional")
                accessibleName: root.t("Name")
                maximumLength: 64
                enabled: !root.busy
                onAccepted: root.submit()
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.t("User name")
            helpText: root.t("Only for CalDAV accounts. Many services want an app password here.")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: userField
                objectName: "settings-calendar-user"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: root.t("Optional")
                accessibleName: root.t("User name")
                enabled: !root.busy
                onAccepted: root.submit()
            }
        }
        SettingsRow {
            visible: root.adding && userField.text.trim() !== ""
            width: rows.width
            label: root.t("Password")
            helpText: root.t("Kept in the keyring, not in a file.")
            PentadTextField {
                capsule: Metrics.settingsFieldCapsule
                id: passwordField
                objectName: "settings-calendar-password"
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                echoMode: TextInput.Password
                accessibleName: root.t("Password")
                error: root.problem === "keyring"
                enabled: !root.busy
                onAccepted: root.submit()
            }
        }
        SettingsRow {
            visible: root.adding
            width: rows.width
            label: root.problem !== "" ? root.problemText(root.problem) : ""
            error: root.problem !== ""
            Row {
                spacing: Metrics.space2
                PentadButton {
                    objectName: "settings-calendar-cancel"
                    controlHeight: Metrics.controlSmall
                    restFill: "transparent"
                    ink: Theme.tokens.textMuted
                    text: root.t("Cancel")
                    onClicked: {
                        root.resetForm();
                        root.adding = false;
                    }
                }
                PentadButton {
                    objectName: "settings-calendar-save"
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    pending: root.busy
                    text: root.t("Add")
                    requestedEnabled: !root.locked && urlField.text.trim() !== ""
                    onClicked: root.submit()
                }
            }
        }
    }
}
