pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.ring
import "../logic/ring.mjs" as Ring
import "../logic/workspaces.mjs" as Workspaces

// The Ring over the focused output, centred where the pointer is (features/ring/RingView.qml).
//
// The window covers the output, so every pointer move reaches it. The first one tells where the
// pointer is and the ring opens there; a compositor that reports the pointer (Hyprland) is asked
// as well, for a pointer that does not move. Near an edge the ring is pulled in so it fits.
// The direction from the centre picks a piece (Ring.pick). Letting the key or button go runs the
// choice; let go in the calm middle and the ring stays, to be clicked. Esc, a press outside the
// pieces or the other mouse buttons close it.
PanelWindow {
    id: window
    required property var services
    readonly property var ring: services.ring
    readonly property var slots: ring.slots
    // Where the pointer was when the ring opened, and the ring's centre (pulled in from the edges).
    property point origin: Qt.point(0, 0)
    property point centre: Qt.point(0, 0)
    property bool placed: false
    // The pointer has left the spot the ring opened on. A ring pulled in from an edge does not
    // start under the pointer, so until then the pointer chooses nothing.
    property bool armed: false
    property var choice: ({ slot: -1, sub: -1, group: -1 })
    property var fired: null
    property double openedAt: 0

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "pentad-ring"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    onClosed: window.ring.close()
    Component.onCompleted: {
        window.screen = window.focusedScreen();
        window.openedAt = Date.now();
        if (pointer.containsMouse)
            window.place(pointer.mouseX, pointer.mouseY);
        else if (window.services.compositor && window.services.compositor.requestSocketPath)
            cursorSocket.connected = true;
        placeFallback.start();
    }

    function focusedScreen() {
        const focused = Workspaces.focusedOutput(window.services.hyprland ? window.services.hyprland.state : null);
        return Quickshell.screens.find(screen => !!focused && screen.name === focused.name) || null;
    }
    function place(x, y) {
        if (window.placed)
            return;
        placeFallback.stop();
        window.origin = Qt.point(x, y);
        const centre = Ring.centreFor(x, y, window.width, window.height);
        window.centre = Qt.point(centre.x, centre.y);
        window.armed = centre.x === Math.round(x) && centre.y === Math.round(y);
        window.placed = true;
    }
    function point(x, y) {
        if (!window.placed)
            window.place(x, y);
        if (window.fired)
            return;
        if (!window.armed) {
            if (Math.abs(x - window.origin.x) + Math.abs(y - window.origin.y) < 12)
                return;
            window.armed = true;
        }
        window.choice = Ring.pick(x - window.centre.x, y - window.centre.y, window.slots, window.choice.group);
    }
    function fire(item) {
        if (window.fired)
            return;
        window.fired = { slot: window.choice.slot, sub: window.choice.sub };
        fireTimer.item = item;
        fireTimer.start();
    }
    // The key or button went up.
    function letGo() {
        const item = Ring.chosen(window.choice, window.slots);
        if (item) {
            window.fire(item);
            return;
        }
        // On a group's own piece, or a quick tap that never left the middle: the ring stays to be clicked.
        const tapped = window.choice.slot < 0 && Date.now() - window.openedAt < 400;
        if (window.choice.group >= 0 || tapped)
            window.ring.held = false;
        else
            window.ring.close();
    }
    // Keyboard: arrows go round the pieces and into a group, Enter runs.
    function step(by) {
        const filled = [];
        for (let i = 0; i < window.slots.length; i++)
            if (window.slots[i])
                filled.push(i);
        if (!filled.length)
            return;
        if (window.choice.sub >= 0) {
            const count = window.slots[window.choice.group].items.length;
            window.choice = { slot: window.choice.slot, group: window.choice.group, sub: (window.choice.sub + by + count) % count };
            return;
        }
        const at = filled.indexOf(window.choice.slot);
        const next = filled[((at < 0 ? (by > 0 ? -1 : 0) : at) + by + filled.length) % filled.length];
        window.choice = { slot: next, sub: -1, group: window.slots[next].kind === 'group' ? next : -1 };
        window.ring.held = false;
    }
    function enter() {
        const item = Ring.chosen(window.choice, window.slots);
        if (item)
            window.fire(item);
        else if (window.choice.group >= 0 && window.slots[window.choice.group].items.length)
            window.choice = { slot: window.choice.slot, group: window.choice.group, sub: 0 };
    }

    Connections {
        target: window.ring
        function onReleased() {
            window.letGo();
        }
    }
    Timer {
        id: fireTimer
        property var item: null
        interval: Motion.reducedMotion ? 0 : 110
        onTriggered: window.ring.run(fireTimer.item)
    }
    // No pointer move and no answer from the compositor: the ring opens in the middle of the screen.
    Timer {
        id: placeFallback
        interval: 250
        onTriggered: {
            cursorSocket.connected = false;
            window.place(window.width / 2, window.height / 2);
        }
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
                // The compositor answers in the layout's coordinates; the window starts at its screen's corner.
                const x = decoded.x - window.screen.x;
                const y = decoded.y - window.screen.y;
                if (x >= 0 && y >= 0 && x <= window.width && y <= window.height)
                    window.place(x, y);
            }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onEntered: window.point(mouseX, mouseY)
        onPositionChanged: function (mouse) {
            window.point(mouse.x, mouse.y);
        }
        onClicked: function (mouse) {
            if (mouse.button !== Qt.LeftButton) {
                window.ring.close();
                return;
            }
            window.point(mouse.x, mouse.y);
            const item = Ring.chosen(window.choice, window.slots);
            if (item)
                window.fire(item);
            else if (window.choice.group < 0)
                window.ring.close();
        }
    }
    FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.ring.close()
        Keys.onRightPressed: window.step(1)
        Keys.onDownPressed: window.step(1)
        Keys.onTabPressed: window.step(1)
        Keys.onLeftPressed: window.step(-1)
        Keys.onUpPressed: window.step(-1)
        Keys.onBacktabPressed: window.step(-1)
        Keys.onReturnPressed: window.enter()
        Keys.onEnterPressed: window.enter()
        Keys.onSpacePressed: window.enter()
    }
    // Wide enough for the open group and a name on either side; the ring's centre is its middle.
    RingView {
        id: view
        readonly property real reach: Ring.GEOMETRY.subOuter + Ring.GEOMETRY.labelGap
        width: 2 * (reach + 360)
        height: 2 * (reach + 48)
        x: Math.round(window.centre.x - width / 2)
        y: Math.round(window.centre.y - height / 2)
        visible: window.placed
        services: window.services
        slots: window.slots
        actions: window.ring.actions
        choice: window.choice
        fired: window.fired
        shown: false
        appInfo: function (id) {
            const entry = DesktopEntries.byId(String(id).replace(/\.desktop$/, ''));
            return entry ? { name: entry.name, icon: entry.icon ? Quickshell.iconPath(entry.icon, true) : '' } : null;
        }
        layer.enabled: true
        layer.effect: OverlayShadowEffect {}
    }
    onPlacedChanged: if (placed)
        Qt.callLater(function () {
            view.shown = true;
        })
}
