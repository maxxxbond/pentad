pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/wallpaper.mjs" as Paths
import "../../logic/launch-profile-view.mjs" as LaunchProfiles

Column {
    id: root
    required property var services
    readonly property var links: services.networkSettings?.links || null
    readonly property var routes: links?.routes || ({})
    readonly property var rules: routes.rules || ({})
    readonly property var apps: services.spotlight?.catalog || []
    readonly property string app: apps[picker.currentIndex]?.id || ""
    readonly property bool writable: !!links && links.writable && !links.saving && routes.ok === true
    readonly property var routeKinds: ["proxy", "wireguard", "tailscale"]
    readonly property string routeKind: routeKinds[kind.currentIndex] || "proxy"
    readonly property bool vpn: routeKind === "wireguard"
    readonly property bool tailscale: routeKind === "tailscale"
    readonly property string targetLabel: tailscale ? t("Tailscale exit node IP address")
        : vpn ? t("Absolute path to a WireGuard profile") : t("Proxy URL without credentials")
    spacing: Metrics.space2
    objectName: "settings-panel-network-apps"
    function t(source) { return services.text(source); }
    function selectRule() {
        const rule = rules[app];
        kind.currentIndex = Math.max(0, routeKinds.indexOf(rule?.kind));
        target.text = rule?.target || "";
    }
    property var life: ({alive: true})
    Component.onDestruction: life.alive = false
    function chooseProfile() {
        const owner = life;
        const selected = app;
        services.filePicker.pick({
            title: t("VPN profile"), multiple: false, filters: [t("WireGuard profiles (*.conf)")],
            done: function(result) {
                if (!owner.alive || !result?.ok || !result.uris?.length || selected !== root.app || !root.vpn) return;
                try { target.text = Paths.fileUrlToPath(result.uris[0]); } catch (error) { target.text = ""; }
            }
        });
    }
    Component.onCompleted: if (links) links.load()
    onAppChanged: Qt.callLater(selectRule)
    onRulesChanged: if (!links?.saveFailed) Qt.callLater(selectRule)

    SettingsRow {
        width: root.width
        label: root.t("Show Tailscale and Syncthing in the tray")
        PentadToggle {
            accessibleName: root.t("Show Tailscale and Syncthing in the tray")
            requestedEnabled: root.writable
            checked: !!root.routes.tray
            onClicked: {
                root.links.save({tray: checked});
                checked = Qt.binding(function() { return !!root.routes.tray; });
            }
        }
    }
    PentadText {
        width: root.width
        role: "caption"
        text: root.t("Rules apply to new app launches from Pentad. Quit the app before switching routes.")
    }
    PentadButton {
        text: root.t("Manage launch profiles")
        variant: "quiet"
        requestedEnabled: !!root.services.settings
        onClicked: root.services.settings.openField("system", "launchProfiles")
    }
    SettingsRow {
        width: root.width
        visible: root.tailscale || Object.values(root.routes.profiles || {}).some(profile => profile.kind === "tailscale")
            || Object.values(root.rules).some(rule => rule.kind === "tailscale")
        label: root.t("Isolated Tailscale")
        wideControl: true
        Column {
            width: parent.width
            spacing: Metrics.space2
            PentadText {
                width: parent.width
                role: "caption"
                wrapMode: Text.WordWrap
                text: !root.routes.ok ? root.t("Could not read application routes.")
                    : root.routes.tailscaleSetup?.reason
                        ? LaunchProfiles.reasonText(root.routes.tailscaleSetup.reason, source => root.t(source))
                            + (root.routes.tailscaleSetup.missing?.length ? " · " + root.routes.tailscaleSetup.missing.join(", ") : "")
                        : root.routes.tailscaleSetup?.exitVerified
                            ? root.t("Separate service online") + " · " + (root.routes.tailscaleSetup.exitIps || []).join(", ")
                            : root.t("The exit node and network guard are checked again at launch.")
            }
            PentadText {
                width: parent.width
                role: "caption"
                wrapMode: Text.WordWrap
                text: root.t("The separate service requires administrator setup and its own Tailscale sign-in. Your regular Tailscale connection is not changed.")
            }
            Flow {
                width: parent.width
                spacing: Metrics.space2
                PentadButton {
                    text: root.t("Setup guide")
                    onClicked: Qt.openUrlExternally("https://github.com/maxxxbond/pentad/blob/main/docs/development/quickshell.md#isolated-tailscale-setup")
                }
                PentadButton {
                    text: root.t("Check again")
                    requestedEnabled: !!root.links && !root.links.saving
                    onClicked: root.links.load()
                }
            }
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Application")
        controlWidth: 260
        PentadComboBox {
            id: picker
            width: parent.width
            accessibleName: root.t("Application")
            model: root.apps.map(item => item.name + " · " + item.id)
        }
    }
    SettingsRow {
        width: root.width
        label: root.t("Route")
        controlWidth: 220
        PentadComboBox {
            id: kind
            width: parent.width
            accessibleName: root.t("Route")
            model: ["HTTP / SOCKS5", "WireGuard", root.t("Tailscale exit node")]
            onActivated: target.text = root.rules[root.app]?.kind === root.routeKind
                ? root.rules[root.app].target : ""
        }
    }
    SettingsRow {
        width: root.width
        wideControl: true
        label: root.targetLabel
        Row {
            id: inputRow
            width: parent.width
            spacing: Metrics.space2
            PentadTextField {
                id: target
                width: Math.max(0, inputRow.width - (choose.visible ? choose.width + inputRow.spacing : 0))
                capsule: Metrics.settingsFieldCapsule
                accessibleName: root.targetLabel
                placeholderText: root.tailscale ? "100.64.0.2"
                    : root.vpn ? root.t("Select a trusted .conf file by path") : "socks5://127.0.0.1:1080"
            }
            PentadButton {
                id: choose
                visible: root.vpn && !!root.services.filePicker
                requestedEnabled: root.writable && !root.services.filePicker?.busy
                text: root.t("Choose…")
                onClicked: root.chooseProfile()
            }
        }
    }
    PentadText {
        width: root.width
        role: "caption"
        text: !root.routes.ok && !root.links?.saving ? root.t("Could not read application routes.")
            : root.links?.saveFailed ? root.t("Could not save. Check the route and try again.")
            : root.tailscale ? (root.routes.tailscaleReady
                ? root.t("Launch is blocked if the configured Tailscale exit node is unavailable.")
                : LaunchProfiles.reasonText(root.routes.tailscaleSetup?.reason || "tailscale-profile", source => root.t(source)))
            : !root.vpn ? root.t("Only apps that support proxy environment variables use this proxy.")
            : !root.routes.vpnReady ? root.t("WireGuard needs iproute2 and the vopono daemon. Launch is blocked without them.")
            : root.t("Launch is blocked if the WireGuard route is unavailable.")
    }
    Row {
        spacing: Metrics.space2
        PentadButton {
            text: root.t("Save")
            variant: "primary"
            requestedEnabled: root.writable && !!root.app && !!target.text.trim()
            onClicked: root.links.save({app: root.app, rule: {
                kind: root.routeKind, target: target.text.trim()
            }})
        }
        PentadButton {
            text: root.t("Refresh")
            requestedEnabled: !!root.links && !root.links.saving
            onClicked: root.links.load()
        }
    }
    Repeater {
        model: Object.keys(root.rules).sort()
        delegate: SettingsRow {
            id: savedRoute
            required property string modelData
            width: root.width
            label: modelData + " · " + (root.rules[modelData]?.target || "")
            PentadButton {
                text: root.t("Remove")
                requestedEnabled: root.writable
                onClicked: root.links.save({app: savedRoute.modelData, rule: null})
            }
        }
    }
}
