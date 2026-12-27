import QtQuick
import Quickshell
import "../logic/compositor.mjs" as CompositorLogic

// The compositor Pentad runs on: which one it is, what it can do (`capabilities`), and its
// monitors, workspaces and windows in one shape for all of them. Everything in the shell that
// used Quickshell's Hyprland module directly reads this object instead; services/Hyprland.qml
// (services.hyprland) builds the desktop model on top of it.
QtObject {
    id: root
    required property bool preview
    property bool safeMode: false

    readonly property string kind: CompositorLogic.detectKindWith(name => Quickshell.env(name))
    readonly property var capabilities: CompositorLogic.capabilities(kind)
    readonly property bool hyprland: kind === 'hyprland'
    // A connected process alone does not establish a fresh window identity.
    readonly property bool activationReady: hyprland || ipc.activationReady

    readonly property CompositorHyprland hypr: CompositorHyprland {
        active: root.hyprland
        onRawEvent: function (event) {
            root.rawEvent(event);
        }
    }
    readonly property CompositorIpc ipc: CompositorIpc {
        kind: root.kind
        active: !root.hyprland && root.capabilities.desktop && !root.preview
        safeMode: root.safeMode
        onRawEvent: function (event) {
            root.rawEvent(event);
        }
    }
    readonly property QtObject backend: hyprland ? hypr : ipc

    readonly property var monitors: backend.monitors
    readonly property var workspaces: backend.workspaces
    readonly property var toplevels: backend.toplevels
    readonly property var activeToplevel: backend.activeToplevel
    readonly property var focusedWorkspace: backend.focusedWorkspace
    readonly property var focusedMonitor: backend.focusedMonitor
    readonly property bool usingLua: backend.usingLua
    readonly property string requestSocketPath: backend.requestSocketPath
    readonly property bool screencasting: backend.screencasting
    readonly property var keyboardLayouts: hyprland ? ({ names: [], current: 0 }) : ipc.keyboardLayouts
    signal rawEvent(var event)

    // Hyprland's own dispatch string; other compositors take the calls below.
    function dispatch(request) {
        backend.dispatch(request);
    }
    function refreshMonitors() {
        backend.refreshMonitors();
    }
    function refreshWorkspaces() {
        backend.refreshWorkspaces();
    }
    function refreshToplevels() {
        backend.refreshToplevels();
    }

    // Runs the compositor's own IPC commands, a list of argument lists, one after another.
    function run(commands) {
        return !hyprland && ipc.run(commands);
    }
    function focusWindow(address) {
        return !hyprland && ipc.focusWindow(address);
    }
    function focusWorkspace(workspace) {
        return !hyprland && ipc.focusWorkspace(workspace);
    }
    function moveWindow(address, workspace) {
        return !hyprland && ipc.moveWindow(address, workspace);
    }
    function windowAction(request, address) {
        return !hyprland && ipc.windowAction(request, address);
    }
    function switchKeyboardLayout(index) {
        return !hyprland && ipc.switchKeyboardLayout(index);
    }
}
