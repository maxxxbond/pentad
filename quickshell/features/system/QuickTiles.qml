pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import "../../logic/quick-settings.mjs" as Rules
import "../../logic/network.mjs" as NetworkLogic

// The control center's tiles as data: what each one shows (title, status, icon, on or off) and what a
// press does. The control center grid and the tiles pinned to the bar read the same list, so a tile
// behaves the same in both places.
QtObject {
    id: root
    required property var services
    readonly property var quickSettings: services.quickSettings
    readonly property var quickState: quickSettings ? quickSettings.state : ({ kind: "unavailable" })
    readonly property var tiles: makeTiles()
    // The desktop state is replaced on every telemetry sample; reading only this flag keeps the
    // tiles from being rebuilt every second while nothing they show has changed.
    readonly property bool inhibited: !!services.desktop && !!services.desktop.state.value
        && services.desktop.state.value.inhibited === true
    property string tailscaleRequest: ""
    property string tailscaleError: ""
    property string themeRequest: ""
    property string networkRequest: ""
    property string networkError: ""
    signal detailsRequested(string section)

    function tile(key) {
        return tiles.find(function(item) { return item.key === key; }) || null;
    }

    function makeTiles() {
        const t = function(source, args) { return services.text(source, args); };
        // A connected headset or a selected access point may use the same adapter. Block a
        // competing press, but only animate the tile that owns this kind of command.
        const networkOp = services.network ? services.network.operation : null;
        const quickOp = quickSettings ? quickSettings.operation : null;
        const canIssue = kind => !quickOp || quickOp.kind === kind;
        const ready = quickState.kind === "ready" ? quickState.value : ({});
        const networkState = services.network ? services.network.state : ({ kind: "unavailable" });
        const wifi = Rules.wifiTileState(networkState, t, networkOp);
        const wifiControl = NetworkLogic.wifiControlState(networkState, networkOp);
        const notifyState = services.notifications ? services.notifications.state : ({});
        const profileState = services.power ? services.power.profileState : ({ kind: "unavailable" });
        const themeDocument = services.config.documents.theme || ({});
        const screenshot = services.screenshot || null;
        const bluetoothAvailable = ready.bluetoothAvailable === true;
        const vpnProfiles = ready.vpns || [];
        const vpn = vpnProfiles.find(function(item) { return item.active; }) || vpnProfiles[0];
        const profiles = profileState.kind === "ready" ? profileState.value.profiles : [];
        const actual = profileState.kind === "ready" ? profileState.value.actual : "";
        const lighting = services.lighting || null;
        const overnight = services.overnight || null;
        const overnightOn = !!overnight && overnight.active === true;
        const overnightEnd = overnightOn && overnight.endsAt > 0 ? Qt.formatTime(new Date(overnight.endsAt), "HH:mm") : "";
        const modes = services.modes || null;
        return [
            { key: "modes", title: t("Modes"), subtitle: modes && modes.activeId ? modes.activeName : t("Off"), icon: "activity/target-symbolic.svg", available: !!modes && modes.writable, active: !!modes && !!modes.activeId, pending: !!modes && modes.busy, section: "modes" },
            { key: "tailscale", title: "Tailscale", subtitle: services.desktop && services.desktop.tailscaleAvailable ? t("Open Trayscale") : t("Trayscale unavailable"), icon: "shield-symbolic.svg", available: !!services.desktop && services.desktop.tailscaleAvailable === true, active: false, pending: !!tailscaleRequest, error: tailscaleError },
            { key: "network", title: "Wi-Fi", subtitle: wifi.subtitle, icon: "controls/wifi-symbolic.svg", available: wifi.available && !services.network.safeMode && (!networkOp || networkOp.kind === "wifi") && (!networkRequest || wifiControl.pending), active: wifi.active, pending: wifiControl.pending, error: networkError, section: "network" },
            { key: "bluetooth", title: "Bluetooth", subtitle: bluetoothAvailable ? (ready.bluetooth ? ((ready.bluetoothDevices || []).find(function(item) { return item.connected; })?.label || t("Not connected")) : "") : t("Unavailable"), icon: "controls/bluetooth-symbolic.svg", available: bluetoothAvailable && canIssue("bluetooth"), active: ready.bluetooth === true, pending: ready.busy && quickSettings.operation && quickSettings.operation.kind === "bluetooth", error: ready.errorSetting === "bluetooth" ? ready.error : "", section: "bluetooth" },
            { key: "vpn", title: "VPN", subtitle: vpn ? vpn.name : t("No saved VPN"), icon: "controls/vpn-key-symbolic.svg", available: vpnProfiles.length > 0 && canIssue("vpn"), active: !!vpn && vpn.active, pending: ready.busy && quickSettings.operation && quickSettings.operation.kind === "vpn", error: ready.errorSetting === "vpn" ? ready.error : "", section: "vpn", vpns: vpnProfiles },
            { key: "airplane", title: t("Airplane mode"), subtitle: ready.airplaneAvailable === true ? "" : t("Unavailable"), icon: "controls/flight-symbolic.svg", available: ready.airplaneAvailable === true && canIssue("airplane"), active: ready.airplane === true, pending: ready.busy && quickSettings.operation && quickSettings.operation.kind === "airplane", error: ready.errorSetting === "airplane" ? ready.error : "" },
            { key: "inhibit", title: t("Keep awake"), subtitle: "", icon: "controls/coffee-symbolic.svg", available: !!services.desktop && !services.desktop.preview && !services.desktop.safeMode, active: root.inhibited, pending: !!(services.desktop && services.desktop.inhibitRequest) },
            { key: "overnight", title: t("Overnight mode"), subtitle: !overnightOn ? "" : overnightEnd ? t("Until {time}", { time: overnightEnd }) : t("Until turned off"), icon: "controls/bedtime-symbolic.svg", available: !!overnight && overnight.available === true, active: overnightOn, pending: !!overnight && overnight.pending === true },
            { key: "night", title: t("Night light"), subtitle: ready.nightAvailable ? "" : t("Unavailable"), icon: "controls/dark-mode-symbolic.svg", available: ready.nightAvailable === true && canIssue("night"), active: ready.night === true, pending: ready.busy && quickSettings.operation && quickSettings.operation.kind === "night", error: ready.errorSetting === "night" ? ready.error : "" },
            { key: "dnd", title: t("Do not disturb"), subtitle: notifyState.status === "available" ? (notifyState.dnd !== true && notifyState.focus === true ? focusReasonLabel(notifyState.focusReason) : "") : notifyState.status === "another-server" ? t("Other service") : t("No service"), reason: notifyState.status === "another-server" ? t("Another service manages notifications") : t("Notification service unavailable"), icon: "controls/notifications-off-symbolic.svg", available: notifyState.status === "available", active: notifyState.status === "available" && (notifyState.dnd === true || notifyState.focus === true), pending: false },
            { key: "energy", title: t("Energy"), subtitle: actual ? profileLabel(actual) : t("No service"), icon: actual === "power-saver" || actual === "powersave" ? "controls/eco-symbolic.svg" : "controls/speed-symbolic.svg", available: profiles.length > 0, active: false, pending: profileState.kind === "ready" && profileState.value.pending, section: "energy" },
            { key: "appearance", title: t("Dark theme"), subtitle: themeDocument.appearance === "auto" ? t("Automatic") : Theme.config.appearance === "light" ? t("Off") : t("On"), icon: "controls/contrast-symbolic.svg", available: !services.preview, active: Theme.config.appearance !== "light", pending: !!themeRequest },
            { key: "lighting", title: t("Lighting"), subtitle: lighting && lighting.connected ? t("{count} devices", { count: lighting.devices.length }) : t("Set up"), icon: "lighting-symbolic.svg", available: !!lighting, active: !!lighting && lighting.lit.length > 0, pending: !!lighting && lighting.busy, canMaster: !!lighting && lighting.canMaster, section: "lighting" },
            { key: "screenshot", title: t("Screenshot"), subtitle: "", icon: "controls/screenshot-region-symbolic.svg", available: !!screenshot && !screenshot.active && !screenshot.busy, active: false, pending: false },
            { key: "brightness", title: t("Brightness"), subtitle: "", icon: "controls/light-mode-symbolic.svg", available: true, active: false, pending: false },
            { key: "audio-output", title: t("Volume"), subtitle: "", icon: "volume-up-symbolic.svg", available: true, active: false, pending: false },
            { key: "audio-input", title: t("Microphone"), subtitle: "", icon: "media/mic-symbolic.svg", available: true, active: false, pending: false },
        ];
    }

    // Why automatic Do not disturb is on (logic/notification-focus.mjs).
    function focusReasonLabel(reason) {
        if (reason === "fullscreen") return services.text("While fullscreen");
        if (reason === "screen-share") return services.text("While sharing the screen");
        if (reason === "schedule") return services.text("Scheduled");
        if (reason === "focus-session") return services.text("Focus session");
        if (reason === "mode") return services.text("Modes");
        if (reason === "game") return services.text("While playing");
        return services.text("Automatic");
    }

    function openTailscale() {
        if (!services.desktop || tailscaleRequest) return;
        tailscaleError = "";
        tailscaleRequest = services.desktop.command("tailscale") || "";
    }

    function activate(tile) {
        const action = Rules.actionForTile(tile.key, tile);
        if (!action) return;
        if (action.kind === "desktop") openTailscale();
        else if (action.kind === "wifi" && !networkRequest) {
            networkError = "";
            networkRequest = services.network.setWifiEnabled(action.enabled) || "";
        }
        else if (action.kind === "details") detailsRequested(action.section);
        else if (action.kind === "toggle" && action.setting === "bluetooth") quickSettings.toggleBluetooth();
        else if (action.kind === "toggle" && action.setting === "airplane") quickSettings.toggleAirplane();
        else if (action.kind === "toggle" && action.setting === "night") quickSettings.toggleNight();
        else if (action.kind === "vpn") quickSettings.toggleVpn(action.uuid);
        else if (action.kind === "inhibit") services.desktop.command("inhibit");
        else if (action.kind === "lighting-power") services.lighting.master();
        else if (action.kind === "overnight") services.overnight.toggle();
        else if (action.kind === "dnd") services.notifications.toggleDnd(action.enabled);
        else if (action.kind === "appearance" && !themeRequest)
            themeRequest = services.config.save("theme", Object.assign({}, services.config.documents.theme,
                { appearance: action.appearance })) || "";
        else if (action.kind === "screenshot") {
            // Let the drawer slide away first so it is not in the captured frame.
            if (services.popups) services.popups.close();
            root.screenshotDelay.restart();
        }
    }

    // The tile's status line has room for about one short word beside the icon and the chevron, so it names
    // the profile briefly; the energy details keep the full names.
    function profileLabel(profile) {
        if (profile === "balanced") return root.services.text("Balanced", { context: "power tile" });
        if (profile === "performance") return root.services.text("Max power");
        if (profile === "power-saver" || profile === "powersave") return root.services.text("Saver");
        return profile;
    }

    property Timer screenshotDelay: Timer {
        interval: Motion.longDuration
        onTriggered: if (root.services.screenshot) root.services.screenshot.open("edit", "")
    }

    property Connections desktopReplies: Connections {
        target: root.services.desktop || null
        function onCommandFinished(requestId, result) {
            if (!root.tailscaleRequest || requestId !== root.tailscaleRequest) return;
            root.tailscaleRequest = "";
            root.tailscaleError = result.ok ? "" : root.services.text("Could not open Trayscale.");
            if (result.ok && root.services.popups) root.services.popups.close();
        }
    }

    property Connections networkReplies: Connections {
        target: root.services.network || null
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) {
            if (!root.networkRequest || requestId !== root.networkRequest) return;
            root.networkRequest = "";
            root.networkError = result.ok ? "" : root.services.text("Could not switch Wi-Fi.");
        }
    }

    property Connections configReplies: Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (requestId === root.themeRequest) root.themeRequest = "";
        }
    }
}
