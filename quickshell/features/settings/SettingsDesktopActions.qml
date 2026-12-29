pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// The Wallpaper & appearance page ends on four tiles: share this desktop, import one, and start a
// private encrypted sync or join one with its recovery file. Paired, the last two upload and
// download. What follows a tile (a review, the pairing's tools, a saved path or an error) shows on a
// card under them, only while there is something to show.
Column {
    id: root
    required property var services
    readonly property var setup: services.desktopSetup
    readonly property var cloud: services.cloudSync
    readonly property bool paired: !!cloud && cloud.paired === true
    readonly property bool cloudReady: !!cloud && cloud.cryptoAvailable === true && !cloud.busy && !cloud.locked
    spacing: Metrics.settingsCardGap
    function t(source, args) { return services.text(source, args); }

    Grid {
        id: tiles
        objectName: "settings-desktop-actions"
        width: root.width
        // Four in a row while each keeps room for its name, otherwise two by two.
        columns: width >= 4 * 150 + 3 * spacing ? 4 : 2
        spacing: Metrics.settingsCardGap
        readonly property real tileWidth: (width - (columns - 1) * spacing) / columns
        SettingsActionTile {
            objectName: "desktop-share-export"
            visible: !!root.setup
            width: tiles.tileWidth
            label: root.t("Share")
            caption: root.t("Your colors and layout as a file")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/network/upload-file-symbolic.svg")
            pending: !!root.setup && root.setup.busy && root.setup.ioStep === "export"
            enabled: !!root.setup && root.setup.ready && !root.setup.busy
            onClicked: root.setup.saveExport()
        }
        SettingsActionTile {
            objectName: "desktop-share-import"
            visible: !!root.setup
            width: tiles.tileWidth
            label: root.t("Import")
            caption: root.t("Review a setup before it applies")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/tools/folder-open-symbolic.svg")
            pending: !!root.setup && root.setup.busy && ["choose", "inspect"].includes(root.setup.ioStep)
            enabled: !!root.setup && root.setup.ready && !root.setup.busy
            onClicked: root.setup.chooseImport()
        }
        SettingsActionTile {
            objectName: root.paired ? "cloud-upload" : "cloud-init"
            visible: !!root.cloud
            width: tiles.tileWidth
            label: !root.paired ? root.t("Create a private sync") : root.cloud.revision === 0 ? root.t("Upload") : root.t("Replace copy")
            caption: !root.paired ? root.t("Encrypted, no account") : root.t("Encrypted cloud copy")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/media/cloud-upload-symbolic.svg")
            pending: !!root.cloud && root.cloud.busy
            enabled: root.cloudReady && (!root.paired || (!root.cloud.requiresPull && !!root.setup && root.setup.ready && !root.setup.busy))
            onClicked: root.paired ? root.cloud.push(true) : root.cloud.init(true)
        }
        SettingsActionTile {
            objectName: root.paired ? "cloud-pull" : "cloud-pair"
            visible: !!root.cloud
            width: tiles.tileWidth
            label: !root.paired ? root.t("Use a recovery file") : root.t("Download and review")
            caption: !root.paired ? root.t("Join a sync you made") : root.t("Nothing applies until you confirm")
            iconSource: Qt.resolvedUrl(root.paired ? "../../assets/icons/material/activity/download-symbolic.svg"
                : "../../assets/icons/material/tools/key-symbolic.svg")
            enabled: root.cloudReady && (!root.paired || (!!root.setup && root.setup.ready && !root.setup.busy))
            onClicked: root.paired ? root.cloud.pull() : root.cloud.chooseRecovery()
        }
    }
    SettingsDesktopShare {
        width: root.width
        visible: !!root.setup && implicitHeight > 0
        height: visible ? implicitHeight : 0
        services: root.services
        tiled: true
    }
    SettingsCloudSync {
        width: root.width
        visible: !!root.cloud && implicitHeight > 0
        height: visible ? implicitHeight : 0
        services: root.services
        tiled: true
    }
}
