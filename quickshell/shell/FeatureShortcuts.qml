pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../logic/workspaces.mjs" as Workspaces

// One GlobalShortcut (`pentad:<id>`) for every action of the hotkey registry (services/Hotkeys.qml,
// logic/hotkeys.mjs) and what each one does. The keys themselves are Hyprland binds that the
// registry keeps in step with Settings > Shortcuts. A new feature adds its action to the registry
// and its line to `run()`.
Scope {
    id: root
    required property var services
    readonly property var hotkeys: services.hotkeys

    function focusedOutputName() {
        const focused = Workspaces.focusedOutput(services.hyprland ? services.hyprland.state : null);
        return focused ? focused.name : '';
    }
    function togglePopup(name) {
        const output = focusedOutputName();
        if (output && services.popups)
            services.popups.toggle(name, output);
    }
    function openTool(toolId) {
        const output = focusedOutputName();
        if (!output || !services.popups)
            return;
        services.toolWorkspace.selectTool(toolId);
        services.popups.open('left', output);
    }
    function run(id) {
        const item = hotkeys.actions.find(entry => entry.id === id);
        if (!item)
            return;
        if (item.tool) {
            openTool(item.tool);
            return;
        }
        if (item.instant) {
            services.instantText.run(item.instant, item.label);
            return;
        }
        if (item.command) {
            services.desktop.command(item.command);
            return;
        }
        switch (id) {
        case 'search':
            services.spotlight.toggle();
            break;
        case 'clipboard':
            services.spotlight.toggle('cb ');
            break;
        case 'emoji':
            services.spotlight.toggle(':');
            break;
        case 'overview':
            services.navigation.toggleOverview();
            break;
        case 'cheatsheet':
            services.cheatsheet.toggle();
            break;
        case 'stash':
            services.stash.toggle();
            break;
        case 'shelf':
            services.pointerShelf.toggle();
            break;
        // From `pentad hotkey ring` there is no key to let go of: the ring stays open to be clicked.
        case 'ring':
        case 'ring-button':
            services.ring.open(false);
            break;
        case 'capture-replay':
            services.instantReplay.save();
            break;
        case 'capture-game-record':
            services.instantReplay.toggleRecording();
            break;
        case 'capture-game-screenshot':
            services.instantReplay.screenshot();
            break;
        case 'capture-game-mark':
            services.instantReplay.placeMark();
            break;
        case 'capture-game-note':
            services.instantReplay.toggleNote();
            break;
        case 'game-overlay':
            services.instantReplay.toggleOverlay();
            break;
        case 'capture-pin-close':
            services.capturePins.closeLast();
            break;
        case 'tools':
            togglePopup('left');
            break;
        case 'activity-list':
            {
                const output = focusedOutputName();
                if (!output)
                    break;
                services.toolWorkspace.showActivity();
                services.popups.open('left', output);
                break;
            }
        case 'control-center':
            togglePopup('right');
            break;
        case 'bar-focus':
            {
                const output = focusedOutputName();
                if (output)
                    services.barFocusRequested(output);
                break;
            }
        case 'settings':
            if (services.settings.open)
                services.settings.close();
            else
                services.settings.openPage();
            break;
        case 'pip':
            services.pip.toggleActive();
            break;
        case 'layout-edit':
            if (typeof services.settings.toggleLayoutEdit === 'function')
                services.settings.toggleLayoutEdit();
            break;
        case 'window-next':
            services.navigation.beginSwitcher('all', 1);
            break;
        case 'window-previous':
            services.navigation.beginSwitcher('all', -1);
            break;
        case 'application-next':
            services.navigation.beginSwitcher('application', 1);
            break;
        case 'application-previous':
            services.navigation.beginSwitcher('application', -1);
            break;
        case 'screenshot-capture':
            services.screenshot.open('capture', '');
            break;
        case 'screenshot-edit':
            services.screenshot.open('edit', '');
            break;
        case 'screenshot-copy':
            services.screenshot.open('copy', '');
            break;
        case 'screenshot-window':
            services.screenshot.open('window', '');
            break;
        case 'screenshot-monitor':
            services.screenshot.open('monitor', '');
            break;
        case 'lock':
            services.session.request('lock');
            break;
        case 'dnd':
            services.notifications.toggleDnd(!services.notifications.quiet);
            break;
        case 'focus':
            services.focusSessions.toggle();
            break;
        case 'night-light':
            services.quickSettings.toggleNight();
            break;
        }
    }

    // `pentad hotkey <id>`: how a compositor without global shortcuts runs an action from its own bind.
    Connections {
        target: root.hotkeys
        function onTriggered(id) {
            root.run(id);
        }
    }

    Instantiator {
        model: root.services.compositor.capabilities.globalShortcuts ? root.hotkeys.actions.map(item => item.id) : []
        delegate: GlobalShortcut {
            required property string modelData
            appid: 'pentad'
            name: modelData
            // The ring opens while its key or button is down and runs the choice when it goes up.
            readonly property bool held: modelData === 'ring' || modelData === 'ring-button'
            onPressed: {
                if (held)
                    root.services.ring.open(true);
                else
                    root.run(modelData);
            }
            onReleased: if (held)
                root.services.ring.release()
        }
    }
}
