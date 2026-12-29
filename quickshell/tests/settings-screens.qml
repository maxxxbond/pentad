import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import Quickshell.Io
import qs.features.settings
import qs.services
import qs.theme
import "../logic/config.mjs" as ConfigLogic
import "../logic/i18n.mjs" as I18nLogic
import "../logic/settings-catalog.mjs" as Catalog

ShellRoot {
    id: root
    property var svc: fakeServices

    property TestEvent pointer: TestEvent {}
    property var checks: []
    property var saves: []

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }
    function finish() {
        console.log("PENTAD_TEST " + JSON.stringify({
            status: checks.length > 0 && checks.every(function(c) { return c.passed; }) ? "pass" : "fail",
            checks: checks,
        }));
        Qt.quit();
    }
    function findBy(item, predicate) {
        if (!item) return null;
        if (predicate(item)) return item;
        for (const child of item.children || []) {
            const found = root.findBy(child, predicate);
            if (found) return found;
        }
        return null;
    }
    function findNamed(item, name) {
        return root.findBy(item, function(candidate) { return candidate.objectName === name; });
    }
    // Scrolls the page so that the item sits below the page header.
    function pageFlick() {
        return root.findBy(page, function(candidate) {
            return candidate.contentY !== undefined && candidate.contentHeight !== undefined && candidate.contentItem !== undefined;
        });
    }
    function scrollTo(item) {
        if (!item) return;
        const flick = root.pageFlick();
        if (!flick) return;
        const y = flick.contentY + item.mapToItem(flick, 0, 0).y - 140;
        flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
    }
    function lastSave() { return root.saves.length > 0 ? root.saves[root.saves.length - 1] : null; }
    function click(item) {
        // A pointer only reaches what is on screen: the pages grew, so a row of the page that is
        // below the fold or under the page header is scrolled into view first, as a person would.
        const flick = root.pageFlick();
        let inPage = false;
        for (let parent = item.parent; flick && parent && !inPage; parent = parent.parent) inPage = parent === flick;
        const centre = item.mapToItem(flick, item.width / 2, item.height / 2);
        if (inPage && (centre.y < 140 || centre.y > flick.height)) root.scrollTo(item);
        root.pointer.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
    }

    QtObject {
        id: fakeConfig
        property var documents: {
            const value = JSON.parse(JSON.stringify(ConfigLogic.defaults));
            // The default weather placement only keeps settings; here it stands in the bar.
            const weather = value.layout.widgets.find(function(entry) { return entry.instanceId === "weather-main"; });
            weather.slot = "system";
            weather.settings._zones = ["right"];
            return value;
        }
        signal commandFinished(string requestId, var result)
        function save(name, document) {
            const requestId = "fixture-save-" + (root.saves.length + 1);
            root.saves = root.saves.concat([{ name: name, document: document, requestId: requestId }]);
            return requestId;
        }
        function checkpoint(name) { return "fixture-checkpoint-" + name; }
        function restore(name, id) { return "fixture-restore-" + name; }
    }
    QtObject {
        id: fakePlugins
        property int revision: 0
        property var sources: []
        function refreshSources() {}
        function refreshCommands() {}
        property var catalog: ({
            "pentad.weather": { manifest: {
                id: "pentad.weather", name: "Weather", version: "1.0.0", apiVersion: 1, entry: "View.qml",
                allowedSlots: ["system", "sidebar-right"], pentads: ["right", "right-menu"],
                settingsFields: [{ key: "units", label: "Units", kind: "select",
                    options: [{ value: "celsius", label: "Celsius" }, { value: "fahrenheit", label: "Fahrenheit" }] }]
            } }
        })
    }
    property string captureBase: Quickshell.env("PENTAD_ARTIFACT_PATH") || ""
    function grab(suffix) {
        if (root.captureBase === "") return;
        const target = root.captureBase + suffix;
        scene.grabToImage(function(result) { root.check("capture" + suffix, result.saveToFile(target), target); });
    }
    function settle(requestId) {
        const entry = root.saves.find(function(candidate) { return candidate.requestId === requestId; });
        if (entry) {
            const docs = JSON.parse(JSON.stringify(fakeConfig.documents));
            docs[entry.name] = entry.document;
            fakeConfig.documents = docs;
        }
        fakeConfig.commandFinished(requestId, { ok: true });
    }
    QtObject {
        id: fakeScreenshot
        signal bindingsExported(var result)
        property int exports: 0
        function openSettings() { return true; }
        function closeSettings() { return true; }
        function exportBindings(fragment) { exports += 1; return true; }
    }
    QtObject {
        id: fakeReplaySettings
        property string requestedTab: ""
        function openHubSettings(tab) { requestedTab = tab; }
    }
    QtObject {
        id: fakeServices
        readonly property QtObject selfCheck: QtObject {
            property int requests: 0
            property string fixing: ""
            property string lastError: ""
            property bool ready: true
            property var issues: [{ id: "programs:recording", kind: "programs", capability: "recording",
                    programs: ["wf-recorder"], packages: ["wf-recorder"] }]
            function check(done) { requests++; done(); }
            function markShown() {}
            function fix(id, choice, notice) {
                if (id === "programs:recording" && choice === "fix" && !notice) issues = [];
            }
        }
        property var instantReplay: null
        property var desktopSetup: QtObject {
            property bool ready: true
            property bool busy: false
            property string ioStep: ""
            property string savedPath: ""
            property var chosen: null
            property var chosenSummary: null
            property var lastUndo: null
            property string error: ""
            property var receipt: null
            function saveExport() {}
            function chooseImport() {}
            function cancelImport() {}
            function applyChosen() {}
        }
        property var cloudSync: QtObject {
            property bool loaded: true
            property bool locked: false
            property bool paired: false
            property bool cryptoAvailable: true
            property bool busy: false
            property bool requiresPull: false
            property int revision: 0
            property string error: ""
            property string notice: ""
            property string recoveryPath: ""
            function refresh() {}
            function init(confirmed) {}
            function chooseRecovery() {}
        }
        property var config: fakeConfig
        property var screenshot: fakeScreenshot
        property var plugins: fakePlugins
        property var settings: controller
        // Device pages borrow preview adapters: no system calls, but the real state shapes.
        readonly property var network: null
        readonly property var audio: null
        readonly property var power: null
        readonly property var hyprland: null
        readonly property var popups: null
        property var quickSettings: fakeBluetooth
        readonly property var systemSettings: fakeSystem
        readonly property var networkSettings: fakeNetwork
        readonly property var filePicker: null
        property bool safeMode: true
        property bool translated: false
        function brightnessFor(outputId) { return null; }
        function text(source, args) { return translated ? '[' + I18nLogic.format(source, args) + ']' : I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return translated ? '[' + I18nLogic.english.plural(count, one, other, args) + ']' : I18nLogic.english.plural(count, one, other, args); }
    }
    // System facts as pentad_system.py would report them; records the reads and writes the pages ask for.
    QtObject {
        id: fakeSystem
        property var calls: []
        property var about: null
        property var time: null
        property var timezones: []
        property var defaultApps: null
        property var recommendedApps: null
        property var idle: null
        property bool idleRestartRequired: false
        signal commandFinished(string requestId, var result)
        function record(name) { calls = calls.concat([name]); }
        function refreshAbout() {
            record("about");
            about = { ok: true, hostname: "fixture-host", os: "Arch Linux", kernel: "6.18.0", cpu: "Fixture CPU",
                memory: 32768000 * 1024, desktop: "Hyprland", uptime: 3725 };
        }
        function refreshTime() { record("time"); time = { ok: true, timezone: "Europe/Kyiv", ntp: true, canNtp: true, canSet: true }; }
        function loadTimezones() { record("timezones"); timezones = ["America/New_York", "Europe/Kyiv"]; }
        function refreshDefaultApps() {
            record("default-apps");
            defaultApps = { ok: true, categories: [
                { category: "web", current: "firefox.desktop", candidates: [{ id: "firefox.desktop", name: "Firefox" }] },
                { category: "image", current: "", candidates: [{ id: "loupe.desktop", name: "Loupe" }] }] };
        }
        function refreshRecommendedApps() {
            record("recommended-apps");
            recommendedApps = { ok: true, canInstall: true, categories: [
                { category: "shell", current: "fish", choices: [{ id: "fish", name: "fish", installed: true }] },
                { category: "files", current: "", choices: [{ id: "nautilus", name: "Files (Nautilus)", installed: true }] },
                { category: "media", current: "", choices: [{ id: "haruna", name: "Haruna", installed: false }] }] };
        }
        function installRecommendedApps(picks) { record("install-apps:" + Object.values(picks).join(",")); return "system-apps"; }
        function setTimezone(zone) { record("set-timezone:" + zone); return "system-1"; }
        function setNtp(on) { record("set-ntp:" + on); return "system-2"; }
        function setDefaultApp(category, id) { record("set-app:" + category + ":" + id); return "system-3"; }
        function refreshIdle() {
            record("idle");
            idle = Object.assign({}, idle || { ok: true, available: true, revision: "fixture-idle", display: 600, suspend: 900 });
        }
        function setIdleTimeout(action, seconds) { record("set-idle:" + action + ":" + seconds); return "system-idle"; }
    }
    // NetworkManager as pentad_network.py would report it: Ethernet carries the internet, a phone
    // tethers over USB, another is paired over Bluetooth, two VPN profiles and Tailscale run beside.
    QtObject {
        id: fakeNetwork
        property var calls: []
        property int consumers: 0
        property var details: ({})
        signal commandFinished(string requestId, var result)
        function device(fields) {
            return Object.assign({ id: "", kind: "ethernet", type: "ethernet", state: "disconnected", external: false, label: "",
                hwaddr: "", mtu: 1500, speed: null, carrier: null, driver: "", connection: "", uuid: "", ipv4: [], gateway4: "",
                ipv6: [], gateway6: "", dns: [], mobile: null }, fields);
        }
        readonly property var uuids: ({
            wired: "11111111-1111-1111-1111-111111111111", home: "22222222-2222-2222-2222-222222222222",
            cafe: "33333333-3333-3333-3333-333333333333", office: "44444444-4444-4444-4444-444444444444",
            homevpn: "55555555-5555-5555-5555-555555555555", usb: "66666666-6666-6666-6666-666666666666"
        })
        property var status: ({ ok: true, available: true, version: "1.58.1", networking: true, connectivity: "full",
            radios: { wifi: true, wifiHardware: true, wwan: false, wwanHardware: false },
            devices: [
                device({ id: "enp9s0", label: "RTL8125 2.5GbE Controller", state: "connected", speed: 1000, hwaddr: "02:00:00:00:00:01",
                    driver: "r8169", connection: "Wired connection 1", uuid: uuids.wired, ipv4: ["192.168.1.20/24"], gateway4: "192.168.1.1",
                    ipv6: ["2001:db8::35/64", "fe80::1/64"], dns: ["192.168.1.1"] }),
                device({ id: "wlan0", kind: "wifi", type: "wifi", label: "Wi-Fi 6 AX200", state: "disconnected" }),
                device({ id: "usb0", kind: "usb", label: "Pixel 8", driver: "cdc_ncm", state: "connected", connection: "Wired connection 2",
                    uuid: uuids.usb, ipv4: ["10.161.85.12/24"], gateway4: "10.161.85.1" }),
                device({ id: "AA:BB:CC:DD:EE:FF", kind: "bluetooth", type: "bt", label: "Galaxy S24", state: "disconnected" }),
                device({ id: "tailscale0", kind: "vpn", type: "tun", label: "tailscale0", state: "connected", external: true,
                    ipv4: ["100.64.0.7/32"] })
            ],
            connections: [
                { uuid: uuids.wired, name: "Wired connection 1", kind: "ethernet", type: "802-3-ethernet", vpnType: "", device: "enp9s0",
                    active: true, state: "activated", autoconnect: true, priority: 0, timestamp: 50 },
                { uuid: uuids.home, name: "Home", kind: "wifi", type: "802-11-wireless", vpnType: "", device: "", active: false,
                    state: "", autoconnect: true, priority: 0, timestamp: 40 },
                { uuid: uuids.cafe, name: "Corner Café", kind: "wifi", type: "802-11-wireless", vpnType: "", device: "", active: false,
                    state: "", autoconnect: false, priority: 0, timestamp: 30 },
                { uuid: uuids.office, name: "Office", kind: "vpn", type: "wireguard", vpnType: "wireguard", device: "wg-office",
                    active: true, state: "activated", autoconnect: false, priority: 0, timestamp: 20 },
                { uuid: uuids.homevpn, name: "Home VPN", kind: "vpn", type: "vpn", vpnType: "openvpn", device: "", active: false,
                    state: "", autoconnect: false, priority: 0, timestamp: 10 }
            ],
            hotspot: null, vpnPlugins: ["openvpn"], modemManager: false })
        function record(name) { calls = calls.concat([name]); }
        function acquire() { consumers += 1; record("acquire"); }
        function release() { consumers = Math.max(0, consumers - 1); record("release"); }
        function refresh() {}
        // Writes settle on the next turn, as the helper would.
        function finish(id) {
            Qt.callLater(function() { fakeNetwork.commandFinished(id, { ok: true }); });
            return id;
        }
        function loadDetails(uuid) {
            record("details:" + uuid);
            const next = Object.assign({}, details);
            next[uuid] = { ok: true, uuid: uuid, name: "Wired connection 1", kind: "ethernet", type: "802-3-ethernet",
                autoconnect: true, priority: 0, metered: "unknown",
                ipv4: { method: "auto", addresses: [], gateway: "", dns: ["1.1.1.1", "1.0.0.1"], ignoreAutoDns: true },
                ipv6: { method: "auto", addresses: [], gateway: "", dns: [], ignoreAutoDns: false },
                mac: "", ssid: "", hidden: false, security: "", hasSecret: uuid === uuids.home, apn: "" };
            details = next;
        }
        function revealSecret(uuid) { record("secret:" + uuid); return finish("net-secret"); }
        function activate(uuid) { record("activate:" + uuid); return finish("net-1"); }
        function deactivate(uuid) { record("deactivate:" + uuid); return finish("net-2"); }
        function forget(uuid) { record("forget:" + uuid); return finish("net-3"); }
        function connectDevice(id) { record("connect:" + id); return finish("net-4"); }
        function disconnectDevice(id) { record("disconnect:" + id); return finish("net-5"); }
        function setRadio(radio, on) { record("radio:" + radio + ":" + on); return finish("net-6"); }
        function update(uuid, settings) { record("update:" + uuid + ":" + JSON.stringify(settings)); return finish("net-7"); }
        function joinHidden(ssid, security, password) { record("hidden:" + ssid + ":" + security); return finish("net-8"); }
        function setHotspot(on, ssid, password) { record("hotspot:" + on + ":" + ssid); return finish("net-9"); }
        function setBluetoothTether(address, on) { record("bt:" + address + ":" + on); return finish("net-10"); }
        function addMobile(apn, user, password) { record("apn:" + apn); return finish("net-11"); }
        function importVpn(path) { record("import:" + path); return finish("net-12"); }
    }
    // An adapter with one paired headset and one speaker nearby; records what the page asks for.
    QtObject {
        id: fakeBluetooth
        property var calls: []
        property bool discovering: false
        signal commandFinished(string requestId, var result)
        readonly property var state: ({ kind: "ready", value: {
            bluetooth: true, bluetoothAvailable: true, bluetoothDiscovering: discovering,
            bluetoothDevices: [{ id: "AA", label: "Headset", kind: "headset", connected: true, paired: true, pairing: false, battery: 80 }],
            bluetoothNearby: [{ id: "BB", label: "Speaker", kind: "speaker", connected: false, paired: false, pairing: false, battery: null }]
        } })
        function setBluetoothDiscovering(on) { discovering = on; calls = calls.concat(["scan:" + on]); return true; }
        function toggleBluetoothDevice(id) { calls = calls.concat(["toggle:" + id]); return "bt-1"; }
        function pairBluetoothDevice(id) { calls = calls.concat(["pair:" + id]); return "bt-2"; }
        function forgetBluetoothDevice(id) { calls = calls.concat(["forget:" + id]); return "bt-3"; }
        function toggleBluetooth() { calls = calls.concat(["power"]); return "bt-4"; }
    }
    SettingsController {
        id: controller
        services: fakeServices
    }

    Process { id: shot }
    FloatingWindow {
        id: win
        width: 1200
        height: 780
        visible: true
        color: Theme.windowFill
        Item {
            id: scene
            width: win.width
            height: win.height
            Rectangle { anchors.fill: parent; color: Theme.windowFill }
            SettingsSidebar {
                id: sidebar
                x: 0
                y: 0
                z: 5
                width: preferredWidth
                height: parent.height
                services: root.svc
                collapsed: scene.width - Metrics.settingsNavWidth < Metrics.settingsPageMinWithNavigation
            }
            SettingsPage {
                id: page
                x: sidebar.width
                width: parent.width - x
                height: parent.height
                services: root.svc
            }
        }
        TestCase {
            id: screensCase
            name: "settings-screens"
            when: false
            function flick() {
                function find(node) {
                    if (!node) return null;
                    if (node.contentY !== undefined && node.contentHeight !== undefined && node.contentItem !== undefined) return node;
                    for (const child of node.children || []) { const f = find(child); if (f) return f; }
                    return null;
                }
                return find(page);
            }
            function shoot(name, w, h, tall, half) {
                win.width = w; win.height = h; scene.width = w; scene.height = h;
                wait(700);
                if (tall) {
                    const f = flick();
                    const extra = f ? Math.max(0, f.contentHeight - f.height) : 0;
                    scene.height = Math.min(9000, h + extra);
                    win.height = scene.height;
                    wait(500);
                }
                let done = false;
                const target = root.captureBase + "." + name + ".jpg";
                const size = half ? Qt.size(Math.round(scene.width / 2), Math.round(scene.height / 2)) : Qt.size(scene.width, scene.height);
                scene.grabToImage(function(result) { done = true; root.check("capture " + name, result.saveToFile(target), target); }, size);
                for (let i = 0; i < 40 && !done; i++) wait(50);
                if (!done) {
                    root.check("grab " + name, false, "timeout, using spectacle");
                    shot.command = ["spectacle", "-b", "-n", "-f", "-o", target.replace(/\.jpg$/, ".png")];
                    shot.running = true;
                    for (let i = 0; i < 100 && shot.running; i++) wait(50);
                }
            }
            function test_all() {
                Theme.resolve(Object.assign({}, ConfigLogic.defaults.theme, { appearance: Quickshell.env("PENTAD_GALLERY_APPEARANCE") || "dark" }));
                wait(500);
                const sizes = (Quickshell.env("PENTAD_SCREEN_SIZES") || "960x640,1200x780,1728x972,2304x1296").split(",");
                const only = (Quickshell.env("PENTAD_SCREEN_PAGES") || "").split(",").filter(function(p) { return p !== ""; });
                for (const page of Catalog.pages) {
                    if (only.length && only.indexOf(page.id) < 0) continue;
                    const tabs = page.tabs && page.tabs.length ? page.tabs.map(function(t) { return t.id; }) : [""];
                    for (const tab of tabs) {
                        root.svc.settings.openPage(page.id, tab || undefined);
                        for (const s of sizes) {
                            const parts = s.split("x");
                            const w = Number(parts[0]), h = Number(parts[1]);
                            const name = page.id + (tab ? "-" + tab : "") + "." + s;
                            shoot(name + ".view", w, h, false, w > 1700);
                            if (w >= 1200) shoot(name + ".full", w, h, true, true);
                        }
                    }
                }
                console.log("PENTAD_TEST " + JSON.stringify({ status: "pass", checks: root.checks }));
                Qt.quit();
            }
        }
        Timer {
            interval: 300
            running: true
            repeat: false
            onTriggered: screensCase.test_all()
        }
    }
}
