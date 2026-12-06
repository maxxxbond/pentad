pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import qs.theme
import "../logic/gamepad.mjs" as Rules
import "../logic/game-library.mjs" as Library
import "../logic/workspaces.mjs" as Workspaces

// The shell driven by a gamepad (logic/gamepad.mjs). tools/pentad_gamepad.py reports the buttons
// without grabbing the pads, so a game still gets every one; this service answers only outside
// games and never behind a lock screen. Home opens the game hub (shell/GameOverlayHost.qml), a held
// guide button Steam Big Picture; the bumpers move between Windows (the Win+Tab board), Games and the
// Island, or between the hub's tabs; A opens and B goes back.
//
// The helper runs while Settings → Games → "Control the shell with a gamepad" is on, outside preview
// and safe mode. `connected` lists the pads it reads; `denied` counts the pads it may not open;
// `pads` says each one's family, connection and battery. The helper also rumbles the pads when the hub
// opens or changes tab (Settings → "Vibrate on shell actions") and paints a DualSense's light bar.
QtObject {
    id: root
    required property var services

    readonly property var documentValue: services.config && services.config.documents && services.config.documents.interface
        ? services.config.documents.interface : ({})
    readonly property bool enabled: Rules.gamepadEnabled(documentValue) && !services.preview && !services.safeMode
    readonly property string guide: Rules.guideOwner(documentValue)
    readonly property string helperPath: services.config.helperPath.replace(/pentad-files\.py$/, "pentad_gamepad.py")
    readonly property bool rumbles: Rules.rumbleEnabled(documentValue)
    readonly property var lightbar: Rules.lightbarColor(Rules.lightbarChoice(documentValue), String(Theme.tokens.accent), Rules.lightbarCustom(documentValue))
    property var connected: []
    property var pads: []
    // The family of the pad pressed last ("xbox", "playstation", "nintendo", "other"), for the hints.
    property string lastFamily: ""
    // The pad pressed last (its evdev node): the shell's rumbles go to it, not to every pad.
    property string lastPad: ""
    readonly property string family: Rules.hintFamily(lastFamily, pads)
    // Whether the helper has listed the pads since it started: the first list is what was already
    // plugged in, so the island announces only pads that come after it.
    property bool listed: false
    property int denied: 0
    property var held: []
    property string repeating: ""
    property bool chordUsed: false
    // The guide button is down and its short press has not happened yet.
    property bool guidePending: false
    // The Win+Tab board follows these: "accept", "previous" and "next".
    signal overviewCommand(string command)
    // The game hub follows these: up, down, left, right, accept, back, secondary, tab-previous, tab-next.
    signal hubCommand(string command)

    function state() {
        const spotlight = services.spotlight;
        const output = focusedOutput();
        return {
            hub: !!services.instantReplay && services.instantReplay.overlayOpen === true,
            spotlight: { visible: !!spotlight && spotlight.visible === true, query: spotlight ? spotlight.query : "" },
            navigation: { mode: services.navigation ? services.navigation.mode : "" },
            island: !!services.popups && !!output && services.popups.isOpen("activity", output),
            playing: !!services.gameMode && services.gameMode.playing === true,
            fullscreen: !!services.hyprland && services.hyprland.activeFullscreen === true
        };
    }
    function context() { return Rules.gamepadContext(state()); }
    function focusedOutput() {
        const focused = services.hyprland ? Workspaces.focusedOutput(services.hyprland.state) : null;
        return focused ? focused.name : "";
    }

    function closeAll() {
        if (services.spotlight.visible) services.spotlight.close();
        if (services.navigation.active) services.navigation.cancel();
        services.popups.close();
    }
    function openSurface(name) {
        if (name === "games") {
            if (services.spotlight.visible) {
                services.spotlight.page = "results";
                services.spotlight.query = Rules.GAMES_QUERY;
            } else services.spotlight.toggle(Rules.GAMES_QUERY);
        } else if (name === "windows") {
            if (services.spotlight.visible) services.spotlight.close();
            services.navigation.openOverview();
        } else if (name === "island") {
            const output = focusedOutput();
            if (!output) return;
            if (services.spotlight.visible) services.spotlight.close();
            if (services.navigation.active) services.navigation.cancel();
            services.popups.open("activity", output);
        }
    }

    // A short rumble, "tick" or "confirm", on the pad pressed last. `always` and `pad` are the Settings
    // test button of one pad's row.
    function rumble(kind, always, pad) {
        if ((rumbles || always === true) && reader.running) reader.write(Rules.rumbleRequest(kind, pad || lastPad) + "\n");
    }
    function sendLightbar() {
        if (reader.running && lightbar) reader.write(JSON.stringify({ lightbar: lightbar }) + "\n");
    }
    onLightbarChanged: sendLightbar()

    function run(command, where) {
        const spotlight = services.spotlight;
        if (command === "home") {
            if (where === "hub") services.instantReplay.closeOverlay();
            else {
                if (Rules.surfaceOf(where)) closeAll();
                services.instantReplay.openHub("");
                rumble("confirm");
            }
        } else if (where === "hub") {
            if (command === "tab-previous" || command === "tab-next") rumble("tick");
            hubCommand(command);
        } else if (command === "surface-previous" || command === "surface-next") {
            openSurface(Rules.nextSurface(Rules.surfaceOf(where), command === "surface-previous" ? -1 : 1));
        } else if (where === "games" || where === "search") {
            if (command === "up" || command === "down") spotlight.move(command === "up" ? -1 : 1);
            else if (command === "actions") spotlight.showActions();
            else if (command === "back") { if (!spotlight.back()) spotlight.close(); }
            else if (command === "accept") {
                if (spotlight.page === "actions") spotlight.runAction(spotlight.actions[spotlight.actionIndex] ? spotlight.actions[spotlight.actionIndex].id : "");
                else spotlight.activate();
            }
        } else if (where === "windows") {
            if (command === "back") services.navigation.dismissTop();
            else overviewCommand(command);
        } else if (where === "island") {
            if (command === "previous" || command === "next") services.gameMode.cycle(command === "previous" ? -1 : 1);
            else if (command === "back") services.popups.close();
            else if (command === "accept" && services.gameMode.pickedGame) {
                services.popups.close();
                services.gameMode.resume();
            }
        }
    }

    function handle(line) {
        const event = Rules.parseGamepadLine(line);
        if (!event) return;
        if (event.event === "devices") {
            root.connected = event.names;
            root.pads = event.pads;
            root.denied = event.denied;
            root.listed = true;
            if (!event.names.length) release();
            return;
        }
        if (event.family) root.lastFamily = event.family;
        if (event.pad) root.lastPad = event.pad;
        root.held = Rules.heldAfter(root.held, event);
        if (event.event === "release") {
            if (event.button === "guide" && root.guidePending) {
                root.guidePending = false;
                guideHold.stop();
                if (!event.locked) root.run("home", root.context());
            }
            if (event.button === root.repeating) stopRepeat();
            if (!Rules.homeChord(root.held)) homeHold.stop();
            if (!root.held.includes("view") && !root.held.includes("menu")) root.chordUsed = false;
            return;
        }
        if (event.locked) { stopRepeat(); homeHold.stop(); guideHold.stop(); root.guidePending = false; return; }
        if (Rules.homeChord(root.held)) {
            stopRepeat();
            // Over a game too: the hub opens on what runs now.
            if (!root.chordUsed) homeHold.restart();
            return;
        }
        // Menu or View pressed while the other is held is the start of the chord, not a command.
        if ((event.button === "menu" && root.held.includes("view")) || (event.button === "view" && root.held.includes("menu"))) return;
        const where = root.context();
        const command = Rules.gamepadCommand(where, event.button, { guide: root.guide });
        if (!command) return;
        // The guide button acts when it is let go, or after a hold.
        if (event.button === "guide") {
            stopRepeat();
            root.guidePending = true;
            guideHold.restart();
            return;
        }
        run(command, where);
        if (Rules.repeats(command)) {
            root.repeating = event.button;
            repeat.interval = Rules.REPEAT_DELAY_MS;
            repeat.restart();
        } else stopRepeat();
    }
    function stopRepeat() { root.repeating = ""; repeat.stop(); }
    function release() { root.held = []; stopRepeat(); homeHold.stop(); guideHold.stop(); root.guidePending = false; root.chordUsed = false; }

    property Timer repeat: Timer {
        repeat: true
        onTriggered: {
            interval = Rules.REPEAT_MS;
            const where = root.context();
            const command = Rules.gamepadCommand(where, root.repeating, { guide: root.guide });
            if (Rules.repeats(command)) root.run(command, where);
            else root.stopRepeat();
        }
    }
    property Timer homeHold: Timer {
        interval: Rules.HOME_HOLD_MS
        onTriggered: {
            if (!Rules.homeChord(root.held)) return;
            root.chordUsed = true;
            root.run("home", root.context());
        }
    }
    // The guide button held: Steam Big Picture, with the hub out of its way.
    property Timer guideHold: Timer {
        interval: Library.GUIDE_HOLD_MS
        onTriggered: {
            if (!root.guidePending) return;
            root.guidePending = false;
            if (root.services.instantReplay && root.services.instantReplay.overlayOpen) root.services.instantReplay.closeOverlay();
            root.bigPicture.running = true;
        }
    }
    property Process bigPicture: Process {
        command: ["xdg-open", Library.BIG_PICTURE_URL]
        stdout: SplitParser { onRead: () => {} }
        stderr: SplitParser { onRead: () => {} }
    }
    // A helper that stopped is started again after a pause, unless the switch went off.
    property Timer restart: Timer {
        interval: 5000
        onTriggered: root.reader.running = root.enabled
    }
    property Process reader: Process {
        command: ["python3", root.helperPath]
        stdinEnabled: true
        onStarted: root.sendLightbar()
        stdout: SplitParser { onRead: line => root.handle(line) }
        stderr: SplitParser { onRead: () => {} }
        onRunningChanged: {
            if (running) return;
            root.listed = false;
            root.connected = [];
            root.pads = [];
            root.denied = 0;
            root.release();
            if (root.enabled) root.restart.restart();
        }
    }
    onEnabledChanged: {
        restart.stop();
        reader.running = enabled;
        if (!enabled) release();
    }
    Component.onCompleted: reader.running = enabled
}
