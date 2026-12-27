pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../logic/workspaces.mjs" as Workspaces
import qs.theme

// No startup probe, polling, settings migration, network listener or package installation.
// "Connect" is a user gesture and covers this shell session only.
QtObject {
    id: root
    required property var services
    property bool optedIn: false
    property string setupOutput: ""
    property string installingProvider: ""
    property var installedProviders: ({})
    property string installError: ""
    property Timer setupExpiry: Timer { interval: 3000; onTriggered: root.setupOutput = "" }
    function openSetup() {
        if (!writableSession || !services.popups) return false;
        // An action in an already-open right drawer should reveal its own details, not
        // open a second drawer merely because a different monitor has keyboard focus.
        const existing = (services.popups.surfaces || []).filter(item => item.name === "right");
        const current = existing.length === 1 ? Quickshell.screens.find(screen => screen.name === existing[0].output) : null;
        const output = current || Workspaces.focusedScreen(services.hyprland?.state, Quickshell.screens) || Quickshell.screens[0];
        if (!output || !output.name) return false;
        setupOutput = output.name;
        setupExpiry.restart();
        if (services.popups.open("right", output.name)) return true;
        setupOutput = "";
        setupExpiry.stop();
        return false;
    }
    function takeSetup(output) {
        if (!output || setupOutput !== output) return false;
        setupOutput = "";
        setupExpiry.stop();
        return true;
    }
    function installOvernightProvider(provider, confirmed) {
        // Only the two fixed optional packages, after the user's explicit compatible-hardware
        // confirmation. Never infer support from the notification or silently install/start anything.
        const packages = { openrgb: "openrgb", razer: "python-openrazer" };
        const missing = { openrgb: "OpenRGB not installed", razer: "OpenRazer not installed" };
        if (!writableSession || !!installingProvider || confirmed !== true
            || !Object.prototype.hasOwnProperty.call(packages, provider) || installedProviders[provider]
            || !(services.overnight?.lightingProblems?.[provider] === missing[provider]
                || (provider === "openrgb" && services.overnight?.lightingInventory?.openrgb === false))
            || !services.plugins || typeof services.plugins.installPackages !== "function") return false;
        installingProvider = provider;
        installError = "";
        services.plugins.installPackages([packages[provider]], function(reply) {
            if (reply && reply.ok === true) {
                installedProviders = Object.assign({}, installedProviders, { [provider]: true });
            } else installError = (reply && reply.reason) || "failed";
            installingProvider = "";
        });
        return true;
    }
    function openOpenRgb() {
        if (!writableSession || installingProvider === "openrgb"
            || !(installedProviders.openrgb || services.overnight?.lightingInventory?.openrgb === true)) return false;
        Quickshell.execDetached(["openrgb"]);
        return true;
    }
    property bool connected: false
    property bool busy: false
    property int generation: 0
    property var transport: null
    property string inFlight: ""
    property string error: ""
    property var devices: []
    property int missingSaved: 0
    property var followed: []
    property bool followInterrupted: false
    readonly property bool following: followed.length > 0
    readonly property string desktopAccent: String(Theme.config.accent).toLowerCase()
    readonly property bool writableSession: !services.preview && !services.safeMode
    readonly property bool overnightOwns: !!services.overnight
        && (services.overnight.active === true || services.overnight.pending === true)
    readonly property bool ready: connected && !busy && writableSession && !overnightOwns
    readonly property var eligible: devices.filter(d => d.writable)
    readonly property var saved: eligible.filter(d => d.saved)
    readonly property var lit: eligible.filter(d => d.on && !d.saved)
    readonly property bool canMaster: ready && (saved.length > 0 || lit.length > 0)
    readonly property string helper: services.config && services.config.helperPath
        ? services.config.helperPath.replace(/pentad-files\.py$/, "pentad_lighting.py") : ""
    // Not a policy daemon: entering Overnight relinquishes theme follow; leaving it does not
    // restore or apply colors. A later manual action revalidates the device and mode first.
    onOvernightOwnsChanged: if (overnightOwns) {
        followed = []; accentDelay.stop();
        if (inFlight && inFlight !== "list") {
            disconnectLighting();
            error = "changed";
        }
    }
    onWritableSessionChanged: if (!writableSession) disconnectLighting()
    onDesktopAccentChanged: if (following && ready) accentDelay.restart()
    property Timer accentDelay: Timer {
        interval: 260
        onTriggered: if (root.ready && root.following) root.applyDesktop()
    }

    function request(payload, isRefresh) {
        if (!optedIn || !writableSession || !helper || busy || (!isRefresh && (!ready || !connected))) return;
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: helper, payload: payload, timeout: 9000 }) : null;
        if (!worker) { error = "unavailable"; return; }
        const sentAccent = desktopAccent;
        const captured = generation;
        const prior = devices;
        const requested = payload.targets || ({});
        transport = worker; inFlight = payload.operation;
        busy = true;
        worker.finished.connect(function(raw) {
            let result;
            try { result = JSON.parse(raw); } catch (_) { result = {ok: false, reason: "unavailable"}; }
            root.busy = false; root.transport = null; root.inFlight = "";
            if (captured !== root.generation || !root.optedIn || !root.writableSession) return;
            if (result && result.ok && Array.isArray(result.devices)) {
                // Every helper reply includes an inventory. Undoing or adjusting one device
                // is not permission to adopt unrelated edits made in another OpenRGB client.
                // Disarm follow before refreshing revisions if any untargeted follower changed.
                const externallyChanged = root.followed.some(id => {
                    if (Object.prototype.hasOwnProperty.call(requested, id)) return false;
                    const oldDevice = prior.find(d => d.id === id);
                    const newDevice = result.devices.find(d => d.id === id);
                    return !oldDevice || !newDevice || !newDevice.writable
                        || newDevice.revision !== oldDevice.revision;
                });
                if (externallyChanged) {
                    root.followInterrupted = true;
                    root.followed = [];
                    root.accentDelay.stop();
                }
                root.connected = true;
                root.devices = result.devices;
                root.missingSaved = result.missingSaved || 0;
                root.error = "";
                if (root.following && root.desktopAccent !== sentAccent && !root.overnightOwns)
                    root.accentDelay.restart();
            } else {
                // A failed mutation might be partial. Require an explicit fresh inventory
                // before offering another write. The helper has already journaled every mute.
                root.connected = false;
                root.devices = [];
                root.followed = [];
                root.error = (result && result.reason) || "unavailable";
            }
        });
        worker.running = true;
    }
    function connectLighting() {
        if (busy || !writableSession) return;
        optedIn = true;
        request({ operation: "list" }, true);
    }
    function disconnectLighting() {
        generation++;
        if (transport && transport.running && typeof transport.signal === "function") transport.signal(15);
        optedIn = false; connected = false; followed = []; devices = [];
        error = ""; missingSaved = 0; followInterrupted = false; accentDelay.stop();
    }
    function send(operation, rows, extra) {
        if (!ready || !rows.length) return;
        const targets = {};
        for (const row of rows) targets[row.id] = row.revision;
        request(Object.assign({ operation: operation, targets: targets }, extra || {}), false);
    }
    function powerOne(row) {
        if (!row || !row.writable || (!row.saved && !row.on)) return;
        send(row.saved ? "restore" : "off", [row]);
    }
    function master() {
        if (!canMaster) return;
        send(saved.length ? "restore" : "off", saved.length ? saved : lit);
    }
    function setColor(hex, id) {
        if (!ready || !/^#[0-9a-f]{6}$/i.test(hex)) return;
        const rows = eligible.filter(d => !d.saved && (!id || id === d.id));
        followed = id ? followed.filter(key => key !== id) : [];
        send("color", rows, { color: hex });
    }
    function setLevel(percent, id) {
        if (Number.isFinite(percent))
            send("brightness", eligible.filter(d => !d.saved && d.brightness >= 0 && (!id || id === d.id)),
                 { percent: Math.round(Math.min(100, Math.max(0, percent))) });
    }
    function applyDesktop() {
        if (!ready) return;
        send("color", eligible.filter(d => !d.saved && d.on && followed.indexOf(d.id) >= 0),
             {color: desktopAccent});
    }
    function toggleFollow() {
        if (!ready) return;
        if (following) { followed = []; accentDelay.stop(); return; }
        followInterrupted = false;
        followed = lit.map(d => d.id);
        if (following) applyDesktop();
    }
}
