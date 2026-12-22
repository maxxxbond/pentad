import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.theme
import "../features/calendar"

// A real toplevel, not a layer-shell overlay. The shell's Loader owns its lifetime.
FloatingWindow {
    id: window
    required property var services
    title: services.text("Pentad Calendar")
    visible: true
    implicitWidth: 1160
    implicitHeight: 710
    minimumSize: Qt.size(420, 400)
    color: Theme.tokens.surface
    readonly property var toplevel: ToplevelManager.toplevels.values.find(item =>
        item.appId === Quickshell.appId && item.title === window.title) || null
    // Quickshell's onClosed is a notification after hiding. Veto a user close on the
    // backing Qt Quick Window before that notification can unload this workspace.
    Connections {
        target: workspace.Window.window
        function onClosing(close) {
            if (!workspace.allowWindowClose()) close.accepted = false;
        }
    }
    onClosed: services.organizer.closeCalendarApp()
    Connections {
        target: window.services.organizer
        function onCalendarAppRouteRequested() {
            if (window.minimized) window.minimized = false;
            if (window.toplevel) window.toplevel.activate();
            else if (workspace.Window.window) workspace.Window.window.requestActivate();
        }
    }
    CalendarWorkspace {
        id: workspace
        services: window.services
        anchors.fill: parent
        focus: true
    }
}
