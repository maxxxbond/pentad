pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme

SettingsSection {
    id: root
    required property var services
    readonly property var sync: services.greeterAppearance
    title: services.text("Login appearance")
    prominent: true
    // Keep SettingsSection's normal column measurement: let the wrapper own width.
    // The card exists only for a separately installed Greeter.
    visible: !!sync && sync.installed
    onVisibleChanged: if(!visible && sync) sync.cancel()
    Component.onCompleted: if(sync) sync.probe()
    Item {
        id: cardBody
        width: parent.width
        implicitHeight: contents.implicitHeight + 2 * Metrics.space3
        height: implicitHeight
        Column {
            id: contents
            x: Metrics.settingsRowInset
            y: Metrics.space3
            width: parent.width - 2*x
            spacing: Metrics.space2
            PentadText {
                width: parent.width
                color: Theme.tokens.textMuted
                role: "caption"
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: !root.sync ? "" : root.sync.confirming
                    ? root.sync.operation==="rollback"
                        ? root.services.text("Restore the previous login appearance for all local users?")
                        : root.services.text("Copy the current theme and wallpaper ({name}) to the login screen for all local users? Administrator authentication is required.", {name:root.sync.plan.label})
                    : root.sync.status==="success" ? root.services.text("Updated for the next login. Administrator settings still take precedence.")
                    : root.sync.status==="cancelled" ? root.services.text("Cancelled. No changes.")
                    : root.sync.status==="uncertain" ? root.services.text("The snapshot changed, but disk durability could not be confirmed. Check before retrying.")
                    : root.sync.status==="failed" ? root.services.text("Could not update the login screen. Check the Greeter installation and administrator authorization.")
                    : root.sync.status==="invalid" ? root.services.text("The current palette or static wallpaper is not ready to copy.")
                    : root.sync.status==="preview" ? root.services.text("Preview only. No changes.")
                    : root.services.text("Copy the current look to the login screen. Applies at the next login.")
            }
            RowLayout {
                width: parent.width
                spacing: Metrics.space2
                PentadButton {
                    objectName:"greeter-sync-cancel"
                    visible: !!root.sync && root.sync.confirming
                    variant:"quiet"
                    text:root.services.text("Cancel")
                    onClicked:root.sync.cancel()
                }
                PentadButton {
                    objectName:"greeter-sync-rollback"
                    visible: !!root.sync && !root.sync.confirming
                    requestedEnabled: !!root.sync && !root.sync.busy
                    text:root.services.text("Restore previous")
                    onClicked:root.sync.prepareRollback()
                }
                Item { Layout.fillWidth:true }
                PentadButton {
                    objectName:"greeter-sync-now"
                    variant: "primary"
                    actionFeedback:true
                    pending:!!root.sync && root.sync.busy
                    requestedEnabled:!!root.sync && !root.sync.busy
                    text:root.sync && root.sync.confirming ? root.services.text("Confirm") : root.services.text("Sync now")
                    onClicked: {
                        if(root.sync.confirming){root.sync.confirm();return;}
                        const wall=root.services.wallpaper;
                        const path=wall?wall.displayPathFor(""):"";
                        const fill=wall && wall.document ? String(wall.document.fill||"crop"):"crop";
                        const layout=root.services.config.documents.layout||{};
                        root.sync.prepare(Theme.tokens,path,fill,layout.clockFormat);
                    }
                }
            }
        }
    }
}
