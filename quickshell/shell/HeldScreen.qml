import QtQml
import "../logic/workspaces.mjs" as Workspaces

// Follow focus until the window opens. If its screen disappears, pin the replacement as well:
// a later pointer movement must not move a dialog the user is still working in.
QtObject {
    id: hold
    required property var outputs
    required property var hyprland
    required property bool active
    property bool ready: false
    property var held: null
    readonly property var target: active && held ? held : preferred()

    function preferred() {
        if (!outputs || !outputs.length) return null;
        const focused = Workspaces.focusedOutput(hyprland ? hyprland.state : null);
        return outputs.find(output => output && focused && output.name === focused.name) || outputs[0] || null;
    }
    function sync() {
        if (!active) held = null;
        else if (!held || outputs.indexOf(held) < 0) held = preferred();
    }
    onOutputsChanged: if (ready) sync()
    onActiveChanged: if (ready) sync()
    Component.onCompleted: {
        ready = true;
        sync();
    }
}
