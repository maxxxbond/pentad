pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Quickshell.Networking
import qs.components
import "../logic/network.mjs" as NetworkLogic
import "../logic/wifi-code.mjs" as WifiCode

QtObject {
    id: root
    property bool preview: false
    property bool safeMode: false
    property var backendOverride: null
    property bool healthProbeOverride: false
    // Owner probe cadence while a request is pending; the idle one applies once NetworkManager is known present.
    property int healthProbeInterval: 2500
    property int healthProbeIdleInterval: 60000
    property bool wifiReadbackOverride: false
    // Fallback readback cadence while the confirmed Wi-Fi state is unknown or disagrees with the native one.
    property int wifiReadbackInterval: 30000
    property int nextRequestId: 1
    property var operation: null
    property bool ownerKnown: false
    property bool ownerPresent: false
    property int ownerProbeMisses: 0
    property string ownerProbeReason: "health-probe-pending"
    property int ownerProbeGeneration: 0
    property var ownerProbeProcess: null
    property bool wifiReadbackKnown: false
    property bool wifiReadbackReady: false
    property bool confirmedWifiEnabled: false
    property string wifiReadbackReason: "read-only-pending"
    property int wifiReadbackGeneration: 0
    property var wifiReadbackProcess: null
    readonly property bool active: !preview
    readonly property var nativeBackend: backendOverride || (active ? Networking : null)
    readonly property bool nativeBackendAvailable: active && nativeBackend !== null
        && (nativeBackend.backend !== undefined && nativeBackend.backend !== NetworkBackendType.None)
        && (!backendOverride || typeof nativeBackend.ready !== "boolean" || nativeBackend.ready)
    readonly property bool ownerProbeEnabled: active && (backendOverride ? healthProbeOverride : nativeBackendAvailable)
    readonly property bool backendReady: nativeBackendAvailable
        && (!ownerProbeEnabled || (ownerKnown && ownerPresent))
    readonly property bool wifiReadbackRequired: !backendOverride || wifiReadbackOverride
    readonly property var actualWifiEnabled: wifiReadbackRequired
        ? (wifiReadbackReady && wifiReadbackKnown ? confirmedWifiEnabled : null)
        : (backendReady ? nativeBackend.wifiEnabled : null)
    // While NetworkManager scans, every access point reports its signal on its own, many times a
    // second. Views read the settled copy, published only when the data changed and at most five
    // times a second; the live network handles are not compared (logic/live-lists.mjs).
    readonly property var state: settledState.value || liveState
    property SettledValue settledState: SettledValue { source: root.liveState; skip: ["network"] }
    onCommandFinished: function(requestId, result) {
        settledState.flush();
        root.settleCode(requestId, result);
    }
    readonly property var liveState: {
        if (!backendReady) {
            let reason = preview ? "preview" : "service-missing";
            if (nativeBackendAvailable && ownerProbeEnabled) reason = ownerProbeReason;
            return ({ kind: "unavailable", reason: reason });
        }
        const devices = nativeBackend.devices.values;
        let connectedDevice = null;
        let connectedCount = 0;
        const accessPoints = [];
        for (let i = 0; i < devices.length; ++i) {
            const device = devices[i];
            if (device.connected) { connectedDevice = device; ++connectedCount; }
            if (device.type !== DeviceType.Wifi) continue;
            const networks = device.networks.values;
            for (let j = 0; j < networks.length; ++j) {
                const network = networks[j];
                accessPoints.push({
                    name: network.name,
                    connected: network.connected,
                    known: network.known,
                    state: NetworkLogic.connectionState(network.state),
                    security: NetworkLogic.securityName(network.security),
                    canUsePsk: NetworkLogic.supportsPsk(network.security),
                    signal: Math.round(Math.max(0, Math.min(1, network.signalStrength)) * 100),
                    bars: NetworkLogic.signalBars(Math.round(Math.max(0, Math.min(1, network.signalStrength)) * 100)),
                    device: device.name,
                    profiles: Array.prototype.map.call(network.nmSettings || [], function(profile) {
                        return { uuid: profile.uuid, name: profile.id };
                    }),
                    network: network
                });
            }
        }
        let primary = "none", label = null;
        if (connectedCount > 1) {
            // The native model does not expose a primary route. Never combine one adapter's
            // profile name with another adapter's type. The Wi-Fi list has its own connected AP.
            primary = "unknown";
        } else if (connectedDevice) {
            primary = connectedDevice.type === DeviceType.Wifi ? "wifi"
                : connectedDevice.type === DeviceType.Wired ? "wired" : "unknown";
            label = connectedDevice.name;
            const current = connectedDevice.networks.values.find(function(item) { return item.connected; });
            if (current) label = current.name;
        }
        return ({ kind: "ready", value: {
            primary: primary, connected: connectedCount > 0, label: label,
            connectivity: NetworkLogic.connectivityName(nativeBackend.connectivity),
            wifiEnabled: actualWifiEnabled,
            wifiReadbackReason: wifiReadbackReason,
            wifiHardwareEnabled: nativeBackend.wifiHardwareEnabled,
            wifiScanEnabled: devices.some(function(device) {
                return device.type === DeviceType.Wifi && device.scannerEnabled;
            }),
            devices: devices.map(function(device) {
                return { name: device.name, type: device.type === DeviceType.Wifi ? "wifi"
                    : device.type === DeviceType.Wired ? "wired" : "unknown",
                    carrier: device.type === DeviceType.Wired && typeof device.hasLink === "boolean" ? device.hasLink : null,
                    connected: device.connected,
                    scannerEnabled: device.type === DeviceType.Wifi && device.scannerEnabled };
            }),
            accessPoints: NetworkLogic.sortAccessPoints(accessPoints)
        } });
    }
    signal commandFinished(string requestId, var result)

    property Component ownerProbeWorker: Component {
        Process {
            id: process
            required property int generation
            property bool startedOnce: false
            property bool outputOverflow: false
            property string output: ""
            command: ["busctl", "--system", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
                "org.freedesktop.DBus", "NameHasOwner", "s", "org.freedesktop.NetworkManager"]
            stdout: SplitParser {
                splitMarker: ""
                onRead: function(chunk) { process.captureChunk(chunk); }
            }
            stderr: SplitParser { splitMarker: "" }
            property Timer deadline: Timer {
                interval: 1000
                running: false
                onTriggered: {
                    if (process.running) process.signal(9);
                    root.finishOwnerProbe(process, null, "read-only-unavailable");
                }
            }
            onStarted: { startedOnce = true; output = ""; outputOverflow = false; deadline.restart(); }
            onRunningChanged: if (!running && !startedOnce)
                root.finishOwnerProbe(process, null, "read-only-unavailable");
            onExited: function(code, exitStatus) {
                deadline.stop();
                if (code !== 0 || exitStatus !== 0 || outputOverflow) {
                    root.finishOwnerProbe(process, null, "read-only-unavailable"); return;
                }
                const match = /^\s*b\s+(true|false)\s*$/.exec(output);
                if (!match) { root.finishOwnerProbe(process, null, "read-only-unavailable"); return; }
                root.finishOwnerProbe(process, match[1] === "true", match[1] === "true" ? "" : "service-missing");
            }
            function captureChunk(chunk) {
                const text = String(chunk);
                if (output.length + text.length > 512) {
                    outputOverflow = true;
                    if (running) signal(9);
                    return;
                }
                output += text;
            }
        }
    }
    property Component wifiReadbackWorker: Component {
        Process {
            id: process
            required property int generation
            property bool startedOnce: false
            property bool outputOverflow: false
            property string output: ""
            command: ["busctl", "--system", "get-property", "org.freedesktop.NetworkManager",
                "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager", "WirelessEnabled"]
            stdout: SplitParser {
                splitMarker: ""
                onRead: function(chunk) { process.captureChunk(chunk); }
            }
            stderr: SplitParser { splitMarker: "" }
            property Timer deadline: Timer {
                interval: 1000
                running: false
                onTriggered: {
                    if (process.running) process.signal(9);
                    root.finishWifiReadback(process, null, "timeout");
                }
            }
            onStarted: { startedOnce = true; output = ""; outputOverflow = false; deadline.restart(); }
            onRunningChanged: if (!running && !startedOnce)
                root.finishWifiReadback(process, null, "read-only-unavailable");
            onExited: function(code, exitStatus) {
                deadline.stop();
                if (code !== 0 || exitStatus !== 0 || outputOverflow) {
                    root.finishWifiReadback(process, null, "read-only-unavailable"); return;
                }
                const match = /^\s*b\s+(true|false)\s*$/.exec(output);
                if (!match) { root.finishWifiReadback(process, null, "read-only-unavailable"); return; }
                root.finishWifiReadback(process, match[1] === "true", "");
            }
            function captureChunk(chunk) {
                const text = String(chunk);
                if (output.length + text.length > 512) {
                    outputOverflow = true;
                    if (running) signal(9);
                    return;
                }
                output += text;
            }
        }
    }
    // Idle, both probes stay quiet: native signals carry the state, and NetworkLogic explains what each
    // remaining poll covers.
    property Timer ownerProbeTimer: Timer {
        interval: NetworkLogic.ownerProbeInterval({
            busy: root.operation !== null,
            present: root.ownerKnown && root.ownerPresent,
            misses: root.ownerProbeMisses,
            fastMs: root.healthProbeInterval,
            idleMs: root.healthProbeIdleInterval
        })
        repeat: true
        running: root.ownerProbeEnabled
        triggeredOnStart: true
        onTriggered: root.startOwnerProbe()
    }
    readonly property int wifiReadbackDelay: wifiReadbackRequired && backendReady
        ? NetworkLogic.wifiReadbackInterval({
            pending: !!operation && operation.kind === "wifi",
            confirmed: actualWifiEnabled,
            native: nativeBackend.wifiEnabled,
            fallbackMs: wifiReadbackInterval
        })
        : 0
    property Timer wifiReadbackTimer: Timer {
        interval: Math.max(100, root.wifiReadbackDelay)
        repeat: true
        running: root.wifiReadbackDelay > 0
        triggeredOnStart: true
        onTriggered: root.startWifiReadback()
    }

    function startOwnerProbe() {
        if (!ownerProbeEnabled || ownerProbeProcess) return;
        const generation = ++ownerProbeGeneration;
        const worker = ownerProbeWorker.createObject(root, { generation: generation });
        if (!worker) { applyOwnerProbeResult(generation, null, "read-only-unavailable"); return; }
        ownerProbeProcess = worker;
        worker.running = true;
    }
    function finishOwnerProbe(worker, present, reason) {
        if (!worker) return;
        const current = ownerProbeProcess === worker && worker.generation === ownerProbeGeneration;
        if (ownerProbeProcess === worker) ownerProbeProcess = null;
        worker.deadline.stop();
        if (current) applyOwnerProbeResult(worker.generation, present, reason);
        worker.destroy();
    }
    function applyOwnerProbeResult(generation, present, reason) {
        if (generation !== ownerProbeGeneration) return;
        const wasPresent = ownerKnown && ownerPresent;
        ownerKnown = true;
        ownerPresent = present === true;
        ownerProbeMisses = ownerPresent ? 0 : ownerProbeMisses + 1;
        ownerProbeReason = reason || (ownerPresent ? "" : "service-missing");
        if (!ownerPresent) invalidateWifiReadback("service-missing", true);
        else if (wifiReadbackRequired && !wasPresent) startWifiReadback();
        checkOperation();
    }
    function invalidateWifiReadback(reason, resetActual) {
        ++wifiReadbackGeneration;
        const worker = wifiReadbackProcess;
        wifiReadbackProcess = null;
        if (worker) {
            worker.deadline.stop();
            if (worker.running) worker.signal(9);
            worker.destroy();
        }
        if (resetActual) {
            wifiReadbackReady = false;
            wifiReadbackReason = reason || "read-only-unavailable";
        }
    }
    function startWifiReadback() {
        if (!wifiReadbackRequired || !backendReady || wifiReadbackProcess) return;
        const generation = ++wifiReadbackGeneration;
        const worker = wifiReadbackWorker.createObject(root, { generation: generation });
        if (!worker) { applyWifiReadbackResult(generation, null, "read-only-unavailable"); return; }
        wifiReadbackProcess = worker;
        worker.running = true;
    }
    function finishWifiReadback(worker, actual, reason) {
        if (!worker) return;
        const current = wifiReadbackProcess === worker && worker.generation === wifiReadbackGeneration;
        if (wifiReadbackProcess === worker) wifiReadbackProcess = null;
        worker.deadline.stop();
        if (current) applyWifiReadbackResult(worker.generation, actual, reason);
        worker.destroy();
    }
    function applyWifiReadbackResult(generation, actual, reason) {
        if (generation !== wifiReadbackGeneration) return;
        if (actual === true || actual === false) {
            wifiReadbackKnown = true;
            wifiReadbackReady = true;
            confirmedWifiEnabled = actual;
            wifiReadbackReason = "";
            checkOperation();
            return;
        }
        wifiReadbackReady = false;
        wifiReadbackReason = reason || "read-only-unavailable";
        if (operation && operation.kind === "wifi") finishOperation(false, wifiReadbackReason);
    }

    property Timer deadline: Timer {
        interval: 20000
        repeat: false
        onTriggered: root.finishOperation(false, "timeout")
    }

    // Hold Quickshell's native AP subscription for exactly as long as a visible selector needs
    // it. Each selector has its own lease. A hidden panel cannot stop a second panel's scan.
    property var scanOwners: []
    property var ownedScanners: []
    readonly property var scanRadios: backendReady && !safeMode && actualWifiEnabled === true
        && nativeBackend.wifiHardwareEnabled ? nativeBackend.devices.values.filter(function(radio) {
            return radio.type === DeviceType.Wifi;
        }) : []
    onScanRadiosChanged: Qt.callLater(updateScanners)
    function setScanOwner(owner, enabled) {
        if (!owner) return;
        if (scanOwners.includes(owner) === !!enabled) return;
        const owners = scanOwners.filter(function(item) { return item && item !== owner; });
        if (enabled) owners.push(owner);
        scanOwners = owners;
        updateScanners();
    }
    function updateScanners() {
        const wanted = scanOwners.length ? scanRadios : [];
        const claimed = [];
        for (const radio of ownedScanners) {
            if (!radio) continue;
            if (wanted.indexOf(radio) >= 0) claimed.push(radio);
            else if (radio.scannerEnabled) radio.scannerEnabled = false;
        }
        for (const radio of wanted) {
            if (!radio.scannerEnabled) {
                radio.scannerEnabled = true;
                if (claimed.indexOf(radio) < 0) claimed.push(radio);
            }
        }
        ownedScanners = claimed;
        if (!wanted.length && scanRequestId) finishRescan(scanRequestId, false, "scan-unavailable");
    }

    // A user-triggered refresh requests a *new* scan without dropping the native AP model or
    // taking the operation slot needed by an authentication prompt. No SSID or secret in argv.
    property string scanRequestId: ""
    readonly property bool rescanning: scanRequestId !== ""
    property var rescanProcess: null
    property Timer rescanDeadline: Timer {
        interval: 12000
        onTriggered: root.finishRescan(root.scanRequestId, false, "timeout")
    }
    property Component rescanWorker: Component {
        Process {
            id: scanWorker
            required property string requestId
            command: ["nmcli", "--terse", "--wait", "10", "--fields", "IN-USE", "device", "wifi", "list", "--rescan", "yes"]
            stdout: SplitParser {}
            stderr: SplitParser {}
            onExited: function(code, status) {
                root.finishRescan(scanWorker.requestId, code === 0 && status === 0, code === 3 ? "timeout" : "scan-unavailable");
            }
        }
    }
    function rescan(owner) {
        if (!owner || scanOwners.indexOf(owner) < 0 || !scanRadios.length) return unavailable("scan-unavailable");
        if (scanRequestId) return scanRequestId;
        const id = "network-" + nextRequestId++;
        scanRequestId = id;
        rescanDeadline.start();
        if (backendOverride) {
            // A fixture never invokes nmcli. Its completion may arrive after a release or a retry.
            if (typeof backendOverride.requestRescan === "function")
                backendOverride.requestRescan(function(ok) { root.finishRescan(id, ok === true, "scan-unavailable"); });
            else finishRescan(id, false, "scan-unavailable");
        } else {
            rescanProcess = rescanWorker.createObject(root, { requestId: id });
            if (rescanProcess) rescanProcess.running = true;
            else finishRescan(id, false, "scan-unavailable");
        }
        return id;
    }
    function finishRescan(id, ok, reason) {
        if (!id || id !== scanRequestId) return;
        const worker = rescanProcess;
        rescanProcess = null;
        rescanDeadline.stop();
        scanRequestId = "";
        if (worker) {
            if (worker.running) worker.signal(9);
            worker.destroy();
        }
        Qt.callLater(function() { root.commandFinished(id, ok ? {ok: true} : {ok: false, reason: reason}); });
    }

    function findDevice(name) {
        if (!backendReady || !nativeBackend.devices) return null;
        return nativeBackend.devices.values.find(function(device) { return device.name === name; }) || null;
    }
    function findNetwork(name, deviceName, securityLabel) {
        const device = findDevice(deviceName);
        if (!device) return null;
        if (device.type === DeviceType.Wifi)
            return NetworkLogic.findWifiNetwork(device.networks.values, name, securityLabel);
        if (securityLabel != null || device.type !== DeviceType.Wired) return null;
        return device.networks.values.find(function(network) { return network.name === name; }) || null;
    }
    function begin(kind, target) {
        const requestId = `network-${nextRequestId++}`;
        if (operation) {
            Qt.callLater(function() { commandFinished(requestId, { ok: false, reason: "busy" }); });
            return requestId;
        }
        operation = { requestId: requestId, kind: kind, target: target,
            previousWifiEnabled: kind === "wifi" ? actualWifiEnabled : null,
            wifiDevices: kind === "wifi" && nativeBackend.devices
                ? nativeBackend.devices.values.filter(function(device) { return device.type === DeviceType.Wifi; })
                : [] };
        if (kind === "wifi") deadline.interval = 5000;
        deadline.restart();
        return requestId;
    }
    function finishOperation(ok, reason) {
        if (!operation) return;
        const current = operation;
        operation = null;
        deadline.stop();
        deadline.interval = 20000;
        // Native state/failure signals can be synchronous. The UI must have received the ID
        // before it is asked to match the result (in particular, a missing-secret prompt).
        const requestId = current.requestId;
        Qt.callLater(function() { root.commandFinished(requestId, ok ? { ok: true } : { ok: false, reason: reason }); });
    }
    function checkOperation() {
        if (!operation) return;
        if (!backendReady || !nativeBackend.devices) {
            if (operation.kind === "wifi" && wifiReadbackRequired)
                invalidateWifiReadback("service-missing", true);
            finishOperation(false, "service-missing"); return;
        }
        const current = operation;
        if (current.kind === "wifi") {
            if (nativeBackend.wifiHardwareEnabled !== true) {
                finishOperation(false, "wifi-control-unavailable"); return;
            }
            if (current.wifiDevices.length > 0 && current.wifiDevices.some(function(device) {
                return !devicePresent(device);
            })) {
                if (wifiReadbackRequired) invalidateWifiReadback("device-removed", true);
                finishOperation(false, "device-removed"); return;
            }
            const actual = wifiReadbackRequired ? actualWifiEnabled : nativeBackend.wifiEnabled;
            if (actual === current.target) finishOperation(true, "");
        } else if (current.kind === "scan") {
            if (!current.target || !devicePresent(current.target)) finishOperation(false, "device-removed");
        } else {
            const network = current.target;
            if (!network || !networkPresent(network)) { finishOperation(false, "network-removed"); return; }
            if (current.kind === "connect" && network.connected) finishOperation(true, "");
            else if (current.kind === "disconnect" && !network.connected && !network.stateChanging)
                finishOperation(true, "");
        }
    }
    function isCurrentOperation(requestId) { return !!operation && operation.requestId === requestId; }
    function devicePresent(target) {
        return backendReady && nativeBackend.devices && nativeBackend.devices.values.indexOf(target) >= 0;
    }
    function networkPresent(target) {
        return devicePresent(target.device) && target.device.networks
            && target.device.networks.values.indexOf(target) >= 0;
    }
    function setWifiEnabled(enabled) {
        if (!backendReady || safeMode || nativeBackend.wifiHardwareEnabled !== true || !nativeBackend.devices
            || !nativeBackend.devices.values.some(device => device.type === DeviceType.Wifi))
            return unavailable("wifi-control-unavailable");
        if (typeof actualWifiEnabled !== "boolean")
            return unavailable(wifiReadbackReason || "read-only-unavailable");
        if (wifiReadbackRequired && (!wifiReadbackReady || !wifiReadbackKnown))
            return unavailable(wifiReadbackReason || "read-only-unavailable");
        const requestId = begin("wifi", !!enabled);
        if (isCurrentOperation(requestId)) {
            if (wifiReadbackRequired) invalidateWifiReadback("", false);
            nativeBackend.wifiEnabled = !!enabled;
            if (wifiReadbackRequired) startWifiReadback();
        }
        return requestId;
    }
    function scan(deviceName) {
        if (!backendReady || safeMode) return unavailable("scan-unavailable");
        const device = findDevice(deviceName);
        if (!device || device.type !== DeviceType.Wifi || actualWifiEnabled !== true)
            return unavailable("scan-unavailable");
        const requestId = begin("scan", device);
        if (isCurrentOperation(requestId)) {
            device.scannerEnabled = true;
            Qt.callLater(function() {
                if (!NetworkLogic.requestIsCurrent(operation, requestId)) return;
                if (!devicePresent(device)) finishOperation(false, "device-removed");
                else if (!device.scannerEnabled) finishOperation(false, "scan-unavailable");
                else finishOperation(true, "");
            });
        }
        return requestId;
    }
    function stopScan(deviceName) {
        if (!backendReady || safeMode) return unavailable("scan-unavailable");
        const device = findDevice(deviceName);
        if (!device || device.type !== DeviceType.Wifi) return unavailable("scan-unavailable");
        const requestId = `network-${nextRequestId++}`;
        if (device.scannerEnabled) device.scannerEnabled = false;
        Qt.callLater(function() {
            if (!devicePresent(device)) commandFinished(requestId, { ok: false, reason: "device-removed" });
            else if (device.scannerEnabled) commandFinished(requestId, { ok: false, reason: "scan-unavailable" });
            else commandFinished(requestId, { ok: true });
        });
        return requestId;
    }
    function connectNetwork(name, deviceName, password, securityLabel, expectedProfileToken) {
        if (!backendReady || safeMode) return unavailable("network-unavailable");
        const network = findNetwork(name, deviceName, securityLabel);
        if (!network) return unavailable("network-unavailable");
        const withPassword = password !== undefined && password !== "";
        if (withPassword && (network.device.type !== DeviceType.Wifi || !NetworkLogic.supportsPsk(network.security)))
            return unavailable("credentials-unsupported");
        if (network.device.type === DeviceType.Wifi) {
            const problem = NetworkLogic.wifiProfileProblem(network, expectedProfileToken, withPassword);
            if (problem) return unavailable(problem);
        }
        if (withPassword) {
            const requestId = begin("connect", network);
            if (isCurrentOperation(requestId)) network.connectWithPsk(password);
            return requestId;
        }
        const requestId = begin("connect", network);
        if (isCurrentOperation(requestId)) network.connect();
        return requestId;
    }
    // Join the network of a scanned Wi-Fi code (logic/wifi-code.mjs parseWifiCode). A network that is
    // not in the list yet gets one scan first. `done` receives { ok, reason }. The password goes to
    // NetworkManager only; nothing here keeps or logs it.
    property var pendingCode: null
    property var codeCallbacks: ({})
    property Timer codeScanTimer: Timer {
        interval: 4000
        onTriggered: root.retryCode()
    }
    function wifiCandidates() {
        const list = [];
        if (!backendReady || !nativeBackend.devices) return list;
        nativeBackend.devices.values.forEach(function(device) {
            if (device.type !== DeviceType.Wifi) return;
            device.networks.values.forEach(function(network) {
                list.push({ name: network.name, security: network.security, known: network.known === true,
                    device: device.name });
            });
        });
        return list;
    }
    function connectCode(code, done) {
        const callback = typeof done === "function" ? done : function() {};
        const finish = function(reason) { Qt.callLater(function() { callback({ ok: false, reason: reason }); }); };
        if (!backendReady || safeMode) { finish("network-unavailable"); return; }
        if (actualWifiEnabled !== true) { finish("wifi-off"); return; }
        if (pendingCode) { finish("busy"); return; }
        const target = WifiCode.wifiCodeTarget(wifiCandidates(), code);
        if (target.network) { joinCode(code, target.network, callback); return; }
        if (target.problem !== "not-found") { finish(target.problem); return; }
        // Not seen yet: scan once on every radio, then look again.
        const radios = nativeBackend.devices.values.filter(function(device) { return device.type === DeviceType.Wifi; });
        if (!radios.length) { finish("not-found"); return; }
        pendingCode = { code: code, callback: callback, radios: radios.filter(function(device) { return !device.scannerEnabled; }) };
        pendingCode.radios.forEach(function(device) { device.scannerEnabled = true; });
        codeScanTimer.restart();
    }
    function retryCode() {
        const pending = pendingCode;
        pendingCode = null;
        if (!pending) return;
        pending.radios.forEach(function(device) { if (devicePresent(device)) device.scannerEnabled = false; });
        const target = backendReady ? WifiCode.wifiCodeTarget(wifiCandidates(), pending.code) : { problem: "network-unavailable" };
        if (target.network) joinCode(pending.code, target.network, pending.callback);
        else pending.callback({ ok: false, reason: target.problem });
    }
    function joinCode(code, target, callback) {
        const requestId = connectNetwork(target.name, target.device, code.security === "wpa" ? code.password : "",
            NetworkLogic.securityName(target.security));
        const next = Object.assign({}, codeCallbacks);
        next[requestId] = callback;
        codeCallbacks = next;
    }
    function settleCode(requestId, result) {
        const callback = codeCallbacks[requestId];
        if (!callback) return;
        const next = Object.assign({}, codeCallbacks);
        delete next[requestId];
        codeCallbacks = next;
        callback(result && result.ok ? { ok: true } : { ok: false, reason: result && result.reason ? String(result.reason) : "connection-failed" });
    }
    function disconnectNetwork(name, deviceName, securityLabel) {
        if (!backendReady || safeMode) return unavailable("network-unavailable");
        const network = findNetwork(name, deviceName, securityLabel);
        if (!network || !network.connected) return unavailable("network-unavailable");
        const requestId = begin("disconnect", network);
        if (isCurrentOperation(requestId)) network.disconnect();
        return requestId;
    }
    function unavailable(reason) {
        const requestId = `network-${nextRequestId++}`;
        Qt.callLater(function() { commandFinished(requestId, { ok: false, reason: reason }); });
        return requestId;
    }
    function handleConnectionFailure(network, reason) {
        if (!operation || operation.kind !== "connect" || operation.target !== network) return;
        finishOperation(false, NetworkLogic.failureReason(reason));
    }

    property Connections networkChanges: Connections {
        target: root.operation && root.operation.target
            && root.operation.target.device !== undefined ? root.operation.target : null
        function onStateChanged() { root.checkOperation(); }
        function onStateChangingChanged() { root.checkOperation(); }
        function onConnectedChanged() { root.checkOperation(); }
        function onConnectionFailed(reason) { root.handleConnectionFailure(target, reason); }
    }
    property Connections deviceChanges: Connections {
        target: root.operation && root.operation.kind === "scan" ? root.operation.target : null
        function onScannerEnabledChanged() { root.checkOperation(); }
    }
    property Connections devicesChanges: Connections {
        target: root.backendReady ? root.nativeBackend.devices : null
        function onValuesChanged() { root.checkOperation(); }
    }
    property Connections networksChanges: Connections {
        target: root.backendReady && root.operation && root.operation.target && root.operation.target.device
            && root.operation.kind !== "wifi" && root.operation.kind !== "scan"
            ? root.operation.target.device.networks : null
        function onValuesChanged() { root.checkOperation(); }
    }
    property Connections nativeWifiChanges: Connections {
        target: root.active && !root.backendOverride ? root.nativeBackend : null
        function onWifiEnabledChanged() {
            if (root.wifiReadbackRequired) root.startWifiReadback();
            else root.checkOperation();
        }
        function onWifiHardwareEnabledChanged() { root.checkOperation(); }
    }
    property Connections overrideChanges: Connections {
        target: root.backendOverride
        function onWifiEnabledChanged() {
            if (root.wifiReadbackRequired) root.startWifiReadback();
            else root.checkOperation();
        }
        function onWifiHardwareEnabledChanged() { root.checkOperation(); }
        function onBackendChanged() { root.checkOperation(); }
        function onReadyChanged() { root.checkOperation(); }
        function onDevicesChanged() { root.checkOperation(); }
    }
    Component.onDestruction: {
        scanOwners = [];
        updateScanners();
        finishOperation(false, "service-stopped");
        ownerProbeGeneration++;
        const worker = ownerProbeProcess;
        ownerProbeProcess = null;
        if (worker) {
            worker.deadline.stop();
            if (worker.running) worker.signal(9);
            worker.destroy();
        }
        invalidateWifiReadback("service-stopped", false);
    }
}
