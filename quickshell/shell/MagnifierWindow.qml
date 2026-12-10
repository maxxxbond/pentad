import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.theme
import qs.components
import "../logic/workspaces.mjs" as Workspaces

// Shows the enlarged capture made by the magnifier tool. Escape, a click, a click on another output
// or the close hint dismisses it.
PanelWindow {
    id: window
    objectName: "magnifier-window"
    required property var services
    readonly property string source: services.desktop.magnifierSource
    readonly property alias picture: picture
    // Opens on the focused output and stays there while open, even when the pointer and the focus
    // move to another output.
    property var heldScreen: null
    screen: {
        if (heldScreen && Quickshell.screens.indexOf(heldScreen) >= 0)
            return heldScreen;
        const focused = Workspaces.focusedOutput(services.hyprland.state);
        return Quickshell.screens.find(output => focused && output.name === focused.name) || Quickshell.screens[0] || null;
    }
    visible: source !== ""
    onVisibleChanged: {
        heldScreen = visible ? screen : null;
        services.popups.hostVisibility('magnifier', visible);
        if (visible) stage.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility('magnifier', false)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: 'transparent'
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-magnifier'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // It takes the keyboard, so a click anywhere else (another output included) closes it rather
    // than leave it holding the keys while the user types into a window it does not cover.
    HyprlandFocusGrab {
        active: window.visible
        windows: [window]
        onCleared: if (window.visible)
            window.services.desktop.closeMagnifier()
    }
    Rectangle {
        id: stage
        objectName: "magnifier-stage"
        anchors.fill: parent
        color: Theme.tokens.scrim
        focus: true
        Keys.onEscapePressed: window.services.desktop.closeMagnifier()
        MouseArea {
            anchors.fill: parent
            onClicked: window.services.desktop.closeMagnifier()
        }
        Rectangle {
            id: frame
            anchors.centerIn: parent
            width: picture.width + 16
            height: picture.height + 16
            color: Theme.tokens.surface
            radius: Metrics.radiusBlock
            Image {
                id: picture
                objectName: "magnifier-image"
                anchors.centerIn: parent
                source: window.source ? "file://" + window.source : ""
                cache: false
                smooth: false
                asynchronous: false
                fillMode: Image.PreserveAspectFit
                width: Math.min(implicitWidth, Math.max(1, window.width - 64))
                height: implicitWidth > 0 ? width * implicitHeight / implicitWidth : 0
            }
        }
        PentadText {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: frame.bottom
            anchors.topMargin: Metrics.space3
            role: "caption"
            color: Theme.tokens.onGlass
            text: window.services.text("Esc or click to close")
        }
    }
}
