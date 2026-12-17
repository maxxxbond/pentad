import QtQuick
import Quickshell.Hyprland

// Hyprland through Quickshell's own module. Nothing here touches the module while `active` is
// false, so a session on another compositor never tries to reach Hyprland's socket.
QtObject {
    id: root
    property bool active: false
    readonly property QtObject emptyModel: QtObject {
        readonly property var values: []
    }
    readonly property var monitors: active ? Hyprland.monitors : emptyModel
    readonly property var workspaces: active ? Hyprland.workspaces : emptyModel
    readonly property var toplevels: active ? Hyprland.toplevels : emptyModel
    readonly property var activeToplevel: active ? Hyprland.activeToplevel : null
    readonly property var focusedWorkspace: active ? Hyprland.focusedWorkspace : null
    readonly property var focusedMonitor: active ? Hyprland.focusedMonitor : null
    readonly property bool usingLua: active && !!Hyprland.usingLua
    readonly property string requestSocketPath: active ? String(Hyprland.requestSocketPath || '') : ''
    readonly property bool screencasting: false
    signal rawEvent(var event)

    property Connections events: Connections {
        target: root.active ? Hyprland : null
        function onRawEvent(event) {
            root.rawEvent(event);
        }
    }

    function dispatch(request) {
        if (active)
            Hyprland.dispatch(request);
    }
    function refreshMonitors() {
        if (active)
            Hyprland.refreshMonitors();
    }
    function refreshWorkspaces() {
        if (active)
            Hyprland.refreshWorkspaces();
    }
    function refreshToplevels() {
        if (active)
            Hyprland.refreshToplevels();
    }
}
