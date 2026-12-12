pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.theme
import '../../logic/config.mjs' as Config
import '../../logic/wallpaper.mjs' as WallpaperLogic
import '../../logic/lock-screen.mjs' as LockLogic
import '../../services' as Services

// What every lock surface reads: theme, language, wallpaper, keyboard state and the power
// actions logind allows without asking. It reads Pentad's config documents and never writes.
Scope {
    id: root

    // A fixture sets this: no files, processes or compositor events.
    property bool preview: false
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string configRoot: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/pentad"
    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
    readonly property string facePath: home !== "" ? home + "/.face" : ""
    property bool hasFace: false
    // Shown under the name, as in the control centre's session header.
    property string hostName: ""

    property string language: "auto"
    // The interface language and its catalog, as in the main shell.
    readonly property Services.I18n i18n: Services.I18n { choice: root.language }
    // Dates follow the interface language, not LC_TIME, so they never mix with other text.
    readonly property var locale: i18n.locale
    property var wallpaperDocument: WallpaperLogic.wallpaperDefaults

    property bool capsLock: false
    property string layout: ""
    // Set while a lock surface is shown: Caps Lock has no event, so its LED is re-read each second.
    property bool watchKeyboard: false
    property var ledPaths: []

    property var power: ({ suspend: false, reboot: false, poweroff: false })

    function text(source: string, args: var): string {
        return i18n.text(source, args);
    }

    function plural(count: int, one: string, other: string, args: var): string {
        return i18n.plural(count, one, other, args);
    }

    function wallpaperFor(output: string): string {
        return WallpaperLogic.expandHome(WallpaperLogic.wallpaperFor(wallpaperDocument, output), home);
    }

    function runPower(action: string): void {
        const command = LockLogic.powerCommand(action);
        if (!preview && command && root.power[action])
            Quickshell.execDetached(command);
    }

    function applyDocument(name: string, source: string): void {
        const parsed = Config.parseDocument(name, source);
        if (!parsed.ok)
            return;
        if (name === "theme")
            Theme.resolve(parsed.value);
        else if (name === "interface")
            root.language = parsed.value.language;
        else if (name === "wallpaper")
            root.wallpaperDocument = parsed.value;
    }

    // The keyboard the latest layout event named: the one being typed on.
    property string typingKeyboard: ""
    // Set when a key press or layout event arrives during a read, so one more read follows it.
    property bool devicesStale: false
    // The layout index the keyboards were last moved to, so a failed move is not repeated.
    property int syncedTo: -1

    function applyDevices(source: string): void {
        const found = LockLogic.keyboardLayout(source, root.typingKeyboard);
        if (!found)
            return;
        root.layout = found.label;
        // The keyboards disagree, so what a key types depends on which device it comes from.
        // Move them all to the layout the label names; the resulting events re-read the devices.
        if (found.inStep) {
            root.syncedTo = -1;
        } else if (!root.preview && root.syncedTo !== found.index) {
            root.syncedTo = found.index;
            const command = LockLogic.syncLayoutCommand(found.index);
            if (command)
                Quickshell.execDetached(command);
        }
    }

    // Re-reads the layout; a view calls it on key presses so the label can never stay stale.
    function refreshLayout(): void {
        if (root.preview)
            return;
        if (devices.running)
            root.devicesStale = true;
        else
            devices.running = true;
    }

    Variants {
        model: root.preview ? [] : ["theme", "interface", "wallpaper"]
        FileView {
            required property string modelData
            path: root.configRoot + "/" + modelData + ".json"
            blockLoading: true
            printErrors: false
            onLoaded: root.applyDocument(modelData, text())
        }
    }

    FileView {
        path: root.preview ? "" : "/etc/hostname"
        blockLoading: true
        printErrors: false
        onLoaded: root.hostName = text().trim()
    }

    FileView {
        path: root.preview || root.facePath === "" ? "" : root.facePath
        blockLoading: true
        printErrors: false
        onLoaded: root.hasFace = true
    }

    Process {
        id: devices
        running: !root.preview
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: root.applyDevices(text)
        }
        onRunningChanged: {
            if (!devices.running && root.devicesStale) {
                root.devicesStale = false;
                Qt.callLater(() => devices.running = true);
            }
        }
    }

    Connections {
        target: root.preview ? null : Hyprland
        function onRawEvent(event) {
            if (event.name !== "activelayout")
                return;
            const keyboard = LockLogic.layoutEventKeyboard(event.data);
            if (keyboard !== "")
                root.typingKeyboard = keyboard;
            root.refreshLayout();
        }
    }

    Process {
        running: !root.preview
        command: ["find", "/sys/class/leds/", "-maxdepth", "1", "-name", "*::capslock"]
        stdout: StdioCollector {
            onStreamFinished: root.ledPaths = text.split("\n").filter(line => line.length > 0).map(line => line + "/brightness")
        }
    }

    Instantiator {
        id: leds
        model: root.ledPaths
        delegate: FileView {
            required property string modelData
            path: modelData
            blockLoading: true
            printErrors: false
        }
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.watchKeyboard && root.ledPaths.length > 0
        onTriggered: {
            let on = false;
            for (let index = 0; index < leds.count; index++) {
                const led = leds.objectAt(index);
                if (!led)
                    continue;
                led.reload();
                const value = led.text().trim();
                if (value !== "" && value !== "0")
                    on = true;
            }
            root.capsLock = on;
        }
    }

    Variants {
        model: root.preview ? [] : LockLogic.powerActions
        Process {
            required property string modelData
            running: true
            command: LockLogic.powerCapabilityCommand(modelData)
            stdout: StdioCollector {
                onStreamFinished: {
                    const next = Object.assign({}, root.power);
                    next[modelData] = LockLogic.powerAllowed(text);
                    root.power = next;
                }
            }
        }
    }
}
