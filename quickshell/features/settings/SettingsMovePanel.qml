pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import "../../logic/backup.mjs" as Rules

// Settings → System → Move to a new computer. Save writes one file with the settings, the wallpapers
// and the list of apps into the home folder. Restore asks for such a file, says what it holds and
// what restoring replaces, and only then restores; a copy of the settings it replaces is kept first.
// The apps from the list install in a terminal, where pacman asks before it changes anything.
Item {
    id: root
    required property var services
    readonly property var backup: services.backup || null
    readonly property bool locked: !backup || services.safeMode || services.preview
    readonly property string busy: backup ? backup.busy : ""
    readonly property var chosen: backup ? Rules.summary(backup.chosen) : null
    readonly property var restored: backup ? backup.restored : null
    objectName: "settings-panel-move"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function plural(count, one, other) {
        return typeof services.plural === "function" ? services.plural(count, one, other)
            : (count === 1 ? one : other).replace("{count}", count);
    }
    function folderOf(path) {
        return String(path).replace(/\/[^\/]*$/, "");
    }
    function shown(path) {
        const home = Quickshell.env("HOME") || "";
        return home !== "" && String(path).indexOf(home + "/") === 0 ? "~" + String(path).slice(home.length) : String(path);
    }
    function heldText() {
        if (!root.chosen) return "";
        const parts = [root.plural(root.chosen.documents, "{count} kind of settings", "{count} kinds of settings")];
        if (root.chosen.wallpapers > 0) parts.push(root.plural(root.chosen.wallpapers, "{count} wallpaper", "{count} wallpapers"));
        if (root.chosen.apps > 0) parts.push(root.plural(root.chosen.apps, "{count} app", "{count} apps"));
        const date = root.chosen.created > 0 ? new Date(root.chosen.created).toLocaleDateString(Qt.locale(), "d MMMM yyyy") : "";
        return date !== "" ? root.t("From {date}: {contents}.", { date: date, contents: parts.join(", ") })
            : root.t("{contents}.", { contents: parts.join(", ") });
    }
    function restoredText() {
        const done = root.restored;
        if (!done) return "";
        if (root.busy === "restore") return root.t("Restoring…");
        let line = done.failed.length > 0 || done.skipped.length > 0
            ? root.t("Restored, except {names}.", { names: done.failed.concat(done.skipped).join(", ") })
            : root.t("Restored. Pentad now looks and works as it did on the other computer.");
        if (done.wallpapersFailed > 0)
            line += " " + root.plural(done.wallpapersFailed, "{count} wallpaper could not be copied.", "{count} wallpapers could not be copied.");
        return line + " " + root.t("Your previous settings are kept in {path}.", { path: root.shown(done.safety) });
    }

    // A sentence that has to be read in full (what restoring replaces, what happened), wrapped
    // between the rows instead of elided in a row label.
    component Note: Item {
        id: note
        property alias text: noteText.text
        property bool error: false
        width: rows.width
        implicitHeight: noteText.implicitHeight + 2 * Metrics.space2
        PentadText {
            id: noteText
            x: Metrics.settingsRowInset
            y: Metrics.space2
            width: Math.max(0, note.width - 2 * Metrics.settingsRowInset)
            wrapMode: Text.Wrap
            lineHeight: 1.3
            color: note.error ? Theme.tokens.error : Theme.tokens.textMuted
        }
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
            width: rows.width
            label: root.t("Save to a file")
            helpText: root.t("Settings, wallpapers and the list of your apps, in your home folder.")
            pending: root.busy === "export"
            PentadButton {
                objectName: "settings-move-export"
                controlHeight: Metrics.controlSmall
                pending: root.busy === "export"
                keepPendingLabel: true
                text: root.busy === "export" ? root.t("Saving…") : root.t("Save")
                requestedEnabled: !root.locked && root.busy === ""
                onClicked: root.backup.exportAll()
            }
        }
        Note {
            visible: !!root.backup && !!root.backup.exported
            text: root.backup && root.backup.exported ? root.t("Saved as {path}", { path: root.shown(root.backup.exported.path) })
                + " " + root.t("Copy it to the new computer, then restore it there.") : ""
        }
        SettingsRow {
            visible: !!root.backup && !!root.backup.exported
            width: rows.width
            label: ""
            PentadButton {
                objectName: "settings-move-show"
                controlHeight: Metrics.controlSmall
                text: root.t("Show in files")
                onClicked: Qt.openUrlExternally("file://" + root.folderOf(root.backup.exported.path))
            }
        }
        SettingsRow {
            width: rows.width
            label: root.t("Restore from a file")
            helpText: root.t("Replaces the settings here with the ones in the file.")
            pending: root.busy === "choose" || root.busy === "inspect"
            PentadButton {
                objectName: "settings-move-choose"
                controlHeight: Metrics.controlSmall
                text: root.chosen ? root.t("Choose another") : root.t("Choose file")
                requestedEnabled: !root.locked && root.busy === ""
                onClicked: root.backup.choose()
            }
        }
        // The confirmation: what the file holds and what restoring replaces, then the one button.
        Note {
            visible: !!root.chosen && !root.restored
            text: root.heldText() + " " + root.t("Restoring replaces your theme, layout, widgets, keys and other settings here. A copy of them is kept first.")
        }
        SettingsRow {
            visible: !!root.chosen && !root.restored
            width: rows.width
            label: ""
            PentadButton {
                objectName: "settings-move-restore"
                controlHeight: Metrics.controlSmall
                variant: "primary"
                pending: root.busy === "restore"
                text: root.t("Restore")
                requestedEnabled: !root.locked && root.busy === ""
                onClicked: root.backup.restore()
            }
        }
        Note {
            visible: !!root.restored
            text: root.restoredText()
            error: !!root.restored && (root.restored.failed.length > 0 || root.restored.skipped.length > 0)
        }
        SettingsRow {
            visible: !!root.restored && !!root.chosen && root.chosen.apps > 0 && root.busy === ""
            width: rows.width
            label: root.plural(root.chosen ? root.chosen.apps : 0, "Install the {count} app from the other computer",
                "Install the {count} apps from the other computer")
            helpText: root.t("Opens a terminal that lists them and asks before it installs. Apps this computer cannot get are left out.")
            PentadButton {
                objectName: "settings-move-apps"
                controlHeight: Metrics.controlSmall
                pending: root.busy === "apps"
                text: root.t("Install apps")
                requestedEnabled: !root.locked && root.busy === ""
                onClicked: root.backup.installApps()
            }
        }
        Note {
            visible: !!root.backup && !!root.backup.appsReply
            text: root.backup && root.backup.appsReply ? (root.backup.appsReply.opened
                ? root.t("A terminal is open. It asks before it installs anything.") : root.t("They are all installed already.")) : ""
        }
        Note {
            visible: !!root.backup && root.backup.error !== ""
            error: true
            text: root.backup ? (root.backup.error === "chooser" ? root.t("The file chooser failed.") : Rules.failure(root.backup.error, root.t)) : ""
        }
    }
}
