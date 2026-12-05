pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import "../logic/gamepad.mjs" as Rules
import "../logic/workspaces.mjs" as Workspaces

// The shell driven by a gamepad (logic/gamepad.mjs). tools/pentad_gamepad.py reports the buttons
// without grabbing the pads, so a game still gets every one; this service answers only outside
// games and never behind a lock screen. Home opens the game library, the bumpers move between
// Windows (the Win+Tab board), Games and the Island, A opens and B goes back.
//
// The helper runs while Settings → Games → "Control the shell with a gamepad" is on, outside preview
// and safe mode. `connected` lists the pads it reads; `denied` counts the pads it may not open.
QtObject {
    id: root
    required property var services

    readonly property var documentValue: services.config && services.config.documents && services.config.documents.interface
        ? services.config.documents.interface : ({})
    readonly property bool enabled: Rules.gamepadEnabled(documentValue) && !services.preview && !services.safeMode
    readonly property string helperPath: services.config.helperPath.replace(/pentad-files\.py$/, "pentad_gamepad.py")
    property var connected: []
    // Whether the helper has listed the pads since it started: the first list is what was already
    // plugged in, so the island announces only pads that come after it.
    property bool listed: false
    property int denied: 0
    property var held: []
    property string repeating: ""
    property bool chordUsed: false
    // The Win+Tab board follows these: "accept", "previous" and "next".
    signal overviewCommand(string command)

    function state() {
        const spotlight = services.spotlight;
        const output = focusedOutput();
        return {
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

    function run(command, where) {
        const spotlight = services.spotlight;
        if (command === "home") {
            if (Rules.surfaceOf(where)) closeAll();
            else openSurface("games");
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
            root.denied = event.denied;
            root.listed = true;
            if (!event.names.length) release();
            return;
        }
        root.held = Rules.heldAfter(root.held, event);
        if (event.event === "release") {
            if (event.button === root.repeating) stopRepeat();
            if (!Rules.homeChord(root.held)) homeHold.stop();
            if (!root.held.includes("view") && !root.held.includes("menu")) root.chordUsed = false;
            return;
        }
        if (event.locked) { stopRepeat(); homeHold.stop(); return; }
        if (Rules.homeChord(root.held)) {
            stopRepeat();
            if (!root.chordUsed && root.context() !== "game") homeHold.restart();
            return;
        }
        // Menu or View pressed while the other is held is the start of the chord, not a command.
        if ((event.button === "menu" && root.held.includes("view")) || (event.button === "view" && root.held.includes("menu"))) return;
        const where = root.context();
        const command = Rules.gamepadCommand(where, event.button, { steam: event.steam });
        if (!command) return;
        run(command, where);
        if (Rules.repeats(command)) {
            root.repeating = event.button;
            repeat.interval = Rules.REPEAT_DELAY_MS;
            repeat.restart();
        } else stopRepeat();
    }
    function stopRepeat() { root.repeating = ""; repeat.stop(); }
    function release() { root.held = []; stopRepeat(); homeHold.stop(); root.chordUsed = false; }

    property Timer repeat: Timer {
        repeat: true
        onTriggered: {
            interval = Rules.REPEAT_MS;
            const where = root.context();
            const command = Rules.gamepadCommand(where, root.repeating, {});
            if (Rules.repeats(command)) root.run(command, where);
            else root.stopRepeat();
        }
    }
    property Timer homeHold: Timer {
        interval: Rules.HOME_HOLD_MS
        onTriggered: {
            if (!Rules.homeChord(root.held)) return;
            root.chordUsed = true;
            const where = root.context();
            if (where !== "game") root.run("home", where);
        }
    }
    // A helper that stopped is started again after a pause, unless the switch went off.
    property Timer restart: Timer {
        interval: 5000
        onTriggered: root.reader.running = root.enabled
    }
    property Process reader: Process {
        command: ["python3", root.helperPath]
        stdout: SplitParser { onRead: line => root.handle(line) }
        stderr: SplitParser { onRead: () => {} }
        onRunningChanged: {
            if (running) return;
            root.listed = false;
            root.connected = [];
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
