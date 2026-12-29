pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

SettingsSection {
    id: root
    required property var services
    readonly property var cloud: services.cloudSync
    // `tiled`: the tiles above the card (SettingsDesktopActions.qml) start the sync, so the card only
    // shows what follows: the pairing's tools and what happened.
    property bool tiled: false
    title: tiled ? "" : services.text("Private desktop sync")
    objectName: "settings-cloud-sync"
    prominent: true
    property string confirmAction: ""
    property bool managementOpen: false
    Component.onCompleted: if (cloud && !cloud.loaded && !cloud.locked)
        cloud.refresh()
    function t(source, args) {
        return services.text(source, args);
    }
    function reason(code) {
        return t(({
                "crypto-unavailable": "Encryption support is missing. Install python-cryptography with your package manager.",
                "unavailable": "Sync server is unavailable. Nothing was silently applied.",
                "unavailable-slot": "No cloud copy is available for this pairing.",
                "unsafe-storage": "Recovery or local storage must be a private regular file (0600).",
                conflict: "Cloud copy changed. Download the latest before replacing it.",
                expired: "The cloud copy expired. Keep your local setup.",
                "authentication-failed": "Could not authenticate the encrypted copy. Check your recovery file.",
                "rollback-detected": "Cloud revision is older than the last verified copy.",
                "pull-required": "Download and review the current cloud copy first.",
                unauthorized: "This recovery pairing was not accepted.",
                "invalid-recovery": "Invalid recovery file.",
                "rate-limited": "Too many requests. Try again later."
            })[code] || "Sync could not complete. Local settings are unchanged.");
    }
    Item {
        width: parent.width
        visible: !root.tiled
        implicitHeight: copy.implicitHeight + 2 * Metrics.space2
        height: implicitHeight
        PentadText {
            id: copy
            x: Metrics.settingsRowInset
            y: Metrics.space2
            width: Math.max(0, parent.width - 2 * x)
            role: "caption"
            color: Theme.tokens.textMuted
            text: root.t("Manually upload only your colors and built-in layout, encrypted on this computer. No accounts, widget settings, history or background sync.")
        }
    }
    PentadText {
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * x)
        visible: root.cloud?.loaded === true && (!root.tiled || root.cloud.paired)
        role: "caption"
        color: Theme.tokens.textMuted
        text: !root.cloud.paired ? root.t("Not paired") : root.cloud.requiresPull ? root.t("Paired locally · Download required") : root.cloud.revision === 0 ? root.t("Paired locally · Not uploaded") : root.t("Last verified cloud revision: {name}", {
            name: root.cloud.revision
        })
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled && !root.cloud?.paired
        label: root.t("Create a private sync")
        helpText: root.t("Creates local recovery credentials. Uploading is a separate step.")
        PentadButton {
            objectName: "cloud-init"
            text: root.t("Create")
            controlHeight: Metrics.controlSmall
            requestedEnabled: root.cloud?.cryptoAvailable === true && !root.cloud.busy && !root.cloud.locked
            onClicked: root.cloud.init(true)
        }
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled && !root.cloud?.paired
        label: root.t("Use a recovery file")
        PentadButton {
            objectName: "cloud-pair"
            text: root.t("Choose file")
            controlHeight: Metrics.controlSmall
            requestedEnabled: root.cloud?.cryptoAvailable === true && !root.cloud.busy && !root.cloud.locked
            onClicked: root.cloud.chooseRecovery()
        }
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled && root.cloud?.paired === true
        label: root.t("Encrypted cloud copy")
        helpText: root.cloud?.revision === 0 ? root.t("No copy uploaded yet") : root.cloud?.requiresPull ? root.t("Download before replacing the cloud copy") : root.t("Last verified revision: {name}", {
            name: root.cloud?.revision
        })
        PentadButton {
            objectName: "cloud-upload"
            text: root.cloud?.revision === 0 ? root.t("Upload") : root.t("Replace copy")
            controlHeight: Metrics.controlSmall
            requestedEnabled: root.cloud?.cryptoAvailable === true && !root.cloud.busy && !root.cloud.requiresPull && !root.cloud.locked && root.services.desktopSetup?.ready && !root.services.desktopSetup.busy
            onClicked: root.cloud.push(true)
        }
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled && root.cloud?.paired === true
        label: root.t("Download and review")
        helpText: root.t("Never applies changes until you confirm the desktop review.")
        PentadButton {
            objectName: "cloud-pull"
            text: root.t("Download")
            controlHeight: Metrics.controlSmall
            requestedEnabled: root.cloud?.cryptoAvailable === true && !root.cloud.busy && !root.cloud.locked && root.services.desktopSetup?.ready && !root.services.desktopSetup.busy
            onClicked: root.cloud.pull()
        }
    }
    SettingsRow {
        width: parent.width
        visible: root.cloud?.paired === true
        label: root.t("Recovery file")
        helpText: root.t("Contains both the private access token and encryption key. Keep it somewhere safe; never share it publicly.")
        PentadButton {
            objectName: "cloud-recovery"
            text: root.t("Save file")
            controlHeight: Metrics.controlSmall
            requestedEnabled: !root.cloud.busy && !root.cloud.locked
            onClicked: root.cloud.saveRecovery(true)
        }
    }
    PentadText {
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * x)
        visible: root.cloud?.paired === true
        role: "caption"
        color: Theme.tokens.textMuted
        text: root.t("Keep the recovery file private. It contains the access token and encryption key.")
    }
    SettingsRow {
        width: parent.width
        visible: root.cloud?.paired === true
        label: root.t("Manage sync")
        PentadButton {
            objectName: "cloud-manage"
            text: root.managementOpen ? root.t("Hide") : root.t("Manage")
            controlHeight: Metrics.controlSmall
            onClicked: root.managementOpen = !root.managementOpen
        }
    }
    SettingsRow {
        width: parent.width
        visible: root.cloud?.paired === true && root.managementOpen
        label: root.t("Delete cloud copy")
        PentadButton {
            objectName: "cloud-delete"
            text: root.t("Delete")
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            requestedEnabled: root.cloud?.revision > 0 && !root.cloud.busy && !root.cloud.locked
            onClicked: root.confirmAction = "delete"
        }
    }
    SettingsRow {
        width: parent.width
        visible: root.cloud?.paired === true && root.managementOpen
        label: root.t("Forget this device")
        PentadButton {
            objectName: "cloud-forget"
            text: root.t("Forget")
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            requestedEnabled: !root.cloud.busy && !root.cloud.locked
            onClicked: root.confirmAction = "forget"
        }
    }
    SettingsRow {
        width: parent.width
        visible: !!root.cloud && !root.cloud.cryptoAvailable && !root.cloud.locked
        label: root.t("Encryption support")
        PentadButton {
            objectName: "cloud-refresh"
            text: root.t("Check again")
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            requestedEnabled: !root.cloud.busy
            onClicked: root.cloud.refresh()
        }
    }
    Column {
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * x)
        spacing: Metrics.space2
        visible: root.confirmAction !== ""
        PentadText {
            width: parent.width
            text: root.confirmAction === "delete" ? root.t("Permanently delete the encrypted cloud copy and this device's pairing? Your desktop stays unchanged.") : root.t("Remove the local pairing only? You will need the recovery file to access the cloud copy again.")
            role: "caption"
            color: Theme.tokens.textMuted
        }
        Flow {
            width: parent.width
            spacing: Metrics.space2
            PentadButton {
                objectName: "cloud-confirm"
                variant: "danger"
                text: root.confirmAction === "delete" ? root.t("Delete copy") : root.t("Forget device")
                requestedEnabled: !root.cloud.busy && !root.cloud.locked
                onClicked: {
                    if (root.confirmAction === "delete")
                        root.cloud.clearCloud(true);
                    else
                        root.cloud.forget(true);
                    root.confirmAction = "";
                }
            }
            PentadButton {
                text: root.t("Cancel")
                variant: "quiet"
                onClicked: root.confirmAction = ""
            }
        }
    }
    PentadText {
        width: Math.max(0, parent.width - 2 * x)
        x: Metrics.settingsRowInset
        role: "caption"
        wrapMode: root.cloud?.notice === "recovery" ? Text.WrapAnywhere : Text.Wrap
        visible: !root.cloud?.cryptoAvailable || root.cloud?.busy || !!root.cloud?.error || !!root.cloud?.notice
        color: root.cloud?.error ? Theme.tokens.error : Theme.tokens.textMuted
        text: root.cloud?.locked ? root.t("Unavailable in safe mode") : root.cloud?.busy ? root.t("Working…") : root.cloud?.error ? root.reason(root.cloud.error) : !root.cloud?.loaded ? root.t("Checking local encryption support…") : !root.cloud.cryptoAvailable ? root.reason("crypto-unavailable") : root.cloud.notice === "recovery" ? root.t("Saved private recovery file: {path}", {
            path: root.cloud.recoveryPath
        }) : root.t(({
                created: "Local pairing created. Upload when ready.",
                uploaded: "Encrypted copy uploaded.",
                review: "Downloaded. Review the Share desktop card below before applying.",
                paired: "Paired locally. Download the cloud copy before replacing it.",
                deleted: "Encrypted cloud copy deleted.",
                forgotten: "Local pairing forgotten. The cloud copy was not deleted."
            })[root.cloud.notice] || "")
    }
}
