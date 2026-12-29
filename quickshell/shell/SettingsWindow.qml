import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../features/settings"
import "../logic/settings-state.mjs" as State
import "../logic/window-mode.mjs" as WindowMode
import "../logic/settings-catalog.mjs" as Catalog

FloatingWindow {
    id: window
    required property var services
    title: services.text("Pentad Settings")
    visible: true
    HeldScreen {
        id: initialScreen
        outputs: Quickshell.screens.slice()
        hyprland: window.services.hyprland
        active: true
    }
    readonly property var initialBox: WindowMode.settingsGeometry(initialScreen.target)
    implicitWidth: initialBox ? initialBox.width : Metrics.settingsWindowWidth
    implicitHeight: initialBox ? initialBox.height : Metrics.settingsWindowHeight
    minimumSize: Qt.size(Math.min(480, implicitWidth), Math.min(400, implicitHeight))
    color: "transparent"
    onClosed: services.settings.close()
    onVisibleChanged: services.popups.hostVisibility("settings", visible && !minimized)
    onMinimizedChanged: services.popups.hostVisibility("settings", visible && !minimized)
    onScreenChanged: if (services) services.settings.peeking = false
    Component.onDestruction: {
        services.settings.peeking = false;
        services.popups.hostVisibility("settings", false);
    }

    // A native toplevel can still be tiled. Float only this window, once, on Hyprland, unless
    // Settings → Windows → Settings window asks for it to be tiled.
    readonly property var toplevel: ToplevelManager.toplevels.values.find(item =>
        item.appId === Quickshell.appId && item.title === window.title) || null
    property bool placed: false
    readonly property var client: !placed && toplevel && services.windowMode.enabled && services.windowMode.settingsFloats && services.compositor.hyprland
        ? services.compositor.toplevels.values.find(item => item.wayland === window.toplevel) || null : null
    readonly property string address: client ? services.hyprland.canonicalAddress(client.address) : ""
    // This window's Hyprland client for as long as it is open, for the tiling switch in the header.
    readonly property var ownClient: toplevel && services.windowMode.enabled && services.compositor.hyprland
        ? services.compositor.toplevels.values.find(item => item.wayland === window.toplevel) || null : null
    readonly property bool tiled: services.windowMode.settingsWindow === "tile"
    readonly property var settingsWindowItem: {
        for (const page of Catalog.pages)
            for (const section of page.sections)
                for (const item of section.items) if (item.key === "settingsWindow") return item;
        return null;
    }
    // Saves the choice and moves this window at once: into the layout, or floating at its standard size.
    function toggleTiling() {
        const next = !tiled;
        if (settingsWindowItem) services.settings.commit(settingsWindowItem, next ? "tile" : "float");
        if (ownClient)
            services.windowMode.setSettingsTiled(services.hyprland.canonicalAddress(ownClient.address), next, initialScreen.target);
    }
    onAddressChanged: if (address) Qt.callLater(place)
    onInitialBoxChanged: if (initialBox && address) Qt.callLater(place)
    function place() {
        if (!placed && address && initialScreen.target && visible)
            placed = services.windowMode.placeSettings(address, initialScreen.target);
    }
    Connections {
        target: window.services.settings
        function onWindowRequested() {
            if (!window.minimized && card.Window.window?.active) return;
            if (window.minimized) window.minimized = false;
            if (window.toplevel) window.toplevel.activate();
            else if (card.Window.window) card.Window.window.requestActivate();
        }
    }

    Connections {
        target: window.services.screenshot || null
        function onActiveChanged() { if (window.services.screenshot.active) window.services.settings.peeking = false; }
    }

    function dismiss() {
        const settings = window.services.settings;
        if (settings.peeking) {
            settings.peeking = false;
        } else if (settings.widgetId !== '') {
            settings.closeWidget();
        } else if (settings.flow !== '') {
            if (typeof settings.closeFlow === 'function') settings.closeFlow();
            else settings.flow = '';
        } else {
            settings.close();
        }
    }

    // Keep the eye mapped and its pointer/keyboard grab alive while the wallpaper is above
    // applications, icons and panels. A preview of another output leaves Settings visible here.
    Item {
        id: stage
        visible: !window.minimized
        anchors.fill: parent
        opacity: window.services.settings.peekingOn(window.screen ? window.screen.name : "") ? 0 : 1
        Rectangle {
            id: card
            anchors.fill: parent
            color: Theme.windowFill
            focus: true
            Keys.onEscapePressed: window.dismiss()

            Keys.onPressed: function(event) {
                // "/" focuses the sidebar search when no text field consumed it.
                if (event.key === Qt.Key_Slash && event.modifiers === Qt.NoModifier) {
                    sidebar.focusSearch();
                    event.accepted = true;
                }
            }

            // The empty header and its title are draggable. Controls above this area take the press first.
            MouseArea {
                x: sidebar.width
                width: parent.width - x
                height: Metrics.space6 * 2
                onPressed: if (card.Window.window) card.Window.window.startSystemMove()
            }
            SettingsSidebar {
                id: sidebar
                x: 0
                y: 0
                z: 5
                width: preferredWidth
                height: parent.height
                services: window.services
                collapsed: card.width - Metrics.settingsNavWidth < Metrics.settingsPageMinWithNavigation
                badges: ({ widgets: State.enabledWidgetCount(window.services.config.documents) })
            }
            Item {
                id: content
                x: sidebar.width
                y: 0
                width: parent.width - x
                height: parent.height
                SettingsPage {
                    anchors.fill: parent
                    visible: window.services.settings.query === '' && window.services.settings.widgetId === ''
                    services: window.services
                    tilingControl: window.ownClient !== null && window.settingsWindowItem !== null
                    tiled: window.tiled
                    onTilingToggled: window.toggleTiling()
                }
                Loader {
                    anchors.fill: parent
                    active: window.services.settings.query === '' && window.services.settings.widgetId !== ''
                    sourceComponent: WidgetSettings {
                        services: window.services
                        instanceId: window.services.settings.widgetId
                        onBack: window.services.settings.closeWidget()
                    }
                }
                SettingsSearchResults {
                    anchors.fill: parent
                    visible: window.services.settings.query !== ''
                    services: window.services
                    onSearchCleared: sidebar.focusSearch()
                }
            }
            Loader {
                anchors.fill: parent
                active: window.services.settings.flow === 'add-widget'
                onActiveChanged: if (!active) card.forceActiveFocus()
                sourceComponent: AddWidgetSheet { services: window.services }
            }
            Loader {
                anchors.fill: parent
                active: window.services.settings.flow === 'model-provider'
                onActiveChanged: if (!active) card.forceActiveFocus()
                sourceComponent: SettingsProviderSheet { services: window.services }
            }
        }
        // A palette change, such as an accent picked here, fades through a blur instead of snapping.
        PentadRecolorVeil {
            source: card
            margin: 0
        }
    }

    Component.onCompleted: {
        services.popups.hostVisibility("settings", visible && !minimized);
        card.forceActiveFocus();
    }
}
