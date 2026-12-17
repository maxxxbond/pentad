pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import "../logic/device-batteries.mjs" as Rules

// Batteries of connected accessories (gamepads, headsets, mice, keyboards) from UPower, plus the
// Bluetooth devices UPower does not list (services.quickSettings). UPower and BlueZ announce changes,
// so nothing here polls. Low-battery warnings go out through notify-send, once per level per discharge,
// and follow interface.batteryWarnings like the laptop's own. Preview and safe mode read nothing.
QtObject {
    id: root
    property var config
    property var quickSettings
    property var i18n
    property bool preview: false
    property bool safeMode: false
    readonly property bool active: !preview && !safeMode

    readonly property var upowerDevices: {
        if (!active) return [];
        const values = UPower.devices && UPower.devices.values ? UPower.devices.values : [];
        const list = [];
        for (let i = 0; i < values.length; ++i) {
            const device = values[i];
            if (!device || !device.ready) continue;
            list.push({
                type: device.type,
                typeName: UPowerDeviceType.toString(device.type),
                model: device.model,
                nativePath: device.nativePath,
                percentage: device.percentage,
                state: device.state === UPowerDeviceState.Charging ? "charging"
                    : device.state === UPowerDeviceState.FullyCharged ? "full"
                    : device.state === UPowerDeviceState.Discharging ? "discharging" : "unknown",
                isLaptopBattery: device.isLaptopBattery,
                powerSupply: device.powerSupply,
            });
        }
        return list;
    }
    readonly property var bluetoothDevices: {
        if (!active || !quickSettings) return [];
        // Unrelated Quick Settings changes must not postpone low-battery warnings.
        if (quickSettings.bluetoothSnapshot) return quickSettings.bluetoothSnapshot.devices;
        const state = quickSettings.state;
        return state && state.kind === "ready" && state.value ? state.value.bluetoothDevices || [] : [];
    }
    readonly property var devices: Rules.merge(upowerDevices, bluetoothDevices)
    readonly property var state: active
        ? ({ kind: "ready", value: { devices: devices } })
        : ({ kind: "unavailable", reason: preview ? "preview" : "safe-mode" })

    readonly property var interfaceDocument: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool warningsOn: interfaceDocument.batteryWarnings !== false
    property var warned: ({})

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }

    // Readings arrive one property at a time; a short delay lets a reconnecting device settle on its
    // real charge before a warning is judged.
    property Timer settle: Timer {
        interval: 1500
        repeat: false
        onTriggered: root.evaluate()
    }
    onDevicesChanged: if (active) settle.restart()

    function evaluate() {
        const next = Rules.step(devices, warned);
        warned = next.warned;
        if (!active || !warningsOn) return;
        for (const warning of next.warnings) {
            const message = Rules.warningMessage(warning, root.t);
            Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=" + Rules.notifyIcon(warning.reading.kind),
                "--urgency=" + message.urgency, "--", message.title, message.body]);
        }
    }
    Component.onDestruction: settle.stop()
}
