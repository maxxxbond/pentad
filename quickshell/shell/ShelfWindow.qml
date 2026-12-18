pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.shelf
import "../logic/pointer-shelf.mjs" as Model
import "../logic/workspaces.mjs" as Workspaces

// The shelf at the pointer: a small surface, never the whole screen (features/shelf/PointerShelfCard.qml).
//
// A layer surface cannot ask where the pointer is, so the compositor is asked (Hyprland answers);
// without an answer the card opens in the upper middle of the screen. The window is only as large
// as the card and the room its shadow needs, and it is anchored to the two screen edges nearest
// the pointer, so the card grows away from them and stays where it opened.
PanelWindow {
    id: window
    required property var services
    readonly property var pointerShelf: services.pointerShelf
    readonly property int room: Metrics.overlayShadowRoom
    property var spot: null
    readonly property bool placed: spot !== null

    anchors {
        top: !window.placed || !window.spot.bottom
        bottom: window.placed && window.spot.bottom
        left: !window.placed || !window.spot.right
        right: window.placed && window.spot.right
    }
    margins {
        left: window.placed && !window.spot.right ? window.spot.marginX : 0
        right: window.placed && window.spot.right ? window.spot.marginX : 0
        top: window.placed && !window.spot.bottom ? window.spot.marginY : 0
        bottom: window.placed && window.spot.bottom ? window.spot.marginY : 0
    }
    // The card changes size as it turns from a drop target into a stack or a list; the window keeps
    // the largest size it took (PentadSteadySize) and the card stays in the corner it is anchored by.
    PentadSteadySize {
        id: steadyWidth
        wanted: card.width + 2 * window.room
    }
    PentadSteadySize {
        id: steadyHeight
        wanted: card.height + 2 * window.room
    }
    implicitWidth: steadyWidth.value
    implicitHeight: steadyHeight.value
    visible: window.placed
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "pentad-shelf"
    WlrLayershell.layer: WlrLayer.Overlay
    // Only the list is typed in; a drop target or a stack never takes the keyboard from the app in use.
    WlrLayershell.keyboardFocus: window.pointerShelf.mode === 'list' ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // The shadow's room takes no input, except while the card waits for a drag to find it.
    mask: Region {
        item: window.pointerShelf.mode === 'probe' ? frame : card
    }
    onClosed: window.pointerShelf.close()
    Component.onCompleted: {
        window.screen = window.focusedScreen();
        if (window.services.compositor && window.services.compositor.requestSocketPath)
            cursorSocket.connected = true;
        placeFallback.start();
    }

    function focusedScreen() {
        const focused = Workspaces.focusedOutput(window.services.hyprland ? window.services.hyprland.state : null);
        return Quickshell.screens.find(screen => !!focused && screen.name === focused.name) || Quickshell.screens[0] || null;
    }
    function place(x, y) {
        if (window.placed)
            return;
        placeFallback.stop();
        const screen = window.screen;
        window.spot = Model.place(x, y, screen ? screen.width : 0, screen ? screen.height : 0, window.room);
        probe.start();
    }

    Timer {
        id: placeFallback
        interval: 250
        onTriggered: {
            cursorSocket.connected = false;
            window.place(NaN, NaN);
        }
    }
    Timer {
        id: probe
        interval: Model.PROBE_MS
        onTriggered: window.pointerShelf.event('wait')
    }
    // A drop target nothing is held over any more: the drag ended somewhere else.
    Timer {
        interval: Model.TARGET_IDLE_MS
        running: window.pointerShelf.mode === 'target' && !card.held
        onTriggered: window.pointerShelf.close()
    }
    Socket {
        id: cursorSocket
        property string reply: ''
        path: window.services.compositor ? window.services.compositor.requestSocketPath : ''
        onConnectionStateChanged: {
            if (!connected)
                return;
            reply = '';
            write("j/cursorpos");
            flush();
        }
        onError: connected = false
        parser: SplitParser {
            splitMarker: ""
            onRead: function (data) {
                cursorSocket.reply += String(data || '');
                let decoded = null;
                try {
                    decoded = JSON.parse(cursorSocket.reply);
                } catch (error) {
                    return;
                }
                cursorSocket.connected = false;
                if (!decoded || !Number.isFinite(decoded.x) || !Number.isFinite(decoded.y) || !window.screen)
                    return;
                // The compositor answers in the layout's coordinates; margins count from the screen's corner.
                window.place(decoded.x - window.screen.x, decoded.y - window.screen.y);
            }
        }
    }

    Item {
        id: frame
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.pointerShelf.close()
        PointerShelfCard {
            id: card
            // Held to the corner the window is anchored by, so it does not move as it changes size.
            x: window.placed && window.spot.right ? window.width - window.room - width : window.room
            y: window.placed && window.spot.bottom ? window.height - window.room - height : window.room
            width: implicitWidth
            height: implicitHeight
            services: window.services
            focus: true
            opacity: window.pointerShelf.mode === 'probe' ? 0 : 1
            onCloseRequested: window.pointerShelf.close()
            layer.enabled: true
            layer.effect: OverlayShadowEffect {}
            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.short
                    easing.type: Motion.easeStandard
                }
            }
        }
    }
}
