pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.ring
import "../logic/drag-drop.mjs" as DropLogic
import "../logic/drag-chip.mjs" as Chip
import "../logic/ring-drop.mjs" as Drops
import "../logic/tool-catalog.mjs" as Tools
import "../logic/shelf.mjs" as Shelf
import "../logic/stash-actions.mjs" as Sending
import "../logic/phone.mjs" as Phone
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
    readonly property var slots: window.dropMode ? window.dragSlots : ring.slots
    // Where the pointer was when the ring opened, and the ring's centre (pulled in from the edges).
    property point origin: Qt.point(0, 0)
    property point centre: Qt.point(0, 0)
    property real geometryScale: 1
    property bool placed: false
    property bool interacted: false
    // The pointer has left the spot the ring opened on. A ring pulled in from an edge does not
    // start under the pointer, so until then the pointer chooses nothing.
    property bool armed: false
    property var choice: ({ slot: -1, sub: -1, group: -1 })
    property var fired: null
    property string outputId: ''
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
        const output = Workspaces.focusedScreen(window.services.hyprland?.state, Quickshell.screens);
        window.screen = output;
        window.outputId = output ? output.name : '';
        window.openedAt = Date.now();
        if (pointer.containsMouse)
            window.place(pointer.mouseX, pointer.mouseY);
        else if (window.services.compositor && window.services.compositor.requestSocketPath)
            cursorSocket.connected = true;
        placeFallback.start();
    }

    function place(x, y) {
        if (window.placed)
            return;
        placeFallback.stop();
        window.origin = Qt.point(x, y);
        window.placed = true;
        window.reposition();
    }
    function reposition() {
        if (!window.placed)
            return;
        const scale = Ring.geometryScaleFor(window.width, window.height);
        const placement = Ring.placementFor(window.origin, window.width, window.height, window.interacted, scale);
        if (!placement)
            return;
        window.geometryScale = scale;
        window.centre = Qt.point(placement.centre.x, placement.centre.y);
        window.armed = placement.armed;
    }
    onWidthChanged: reposition()
    onHeightChanged: reposition()
    function point(x, y, dropping) {
        if (!window.placed)
            window.place(x, y);
        if (x !== window.origin.x || y !== window.origin.y)
            window.interacted = true;
        const previous = window.choice;
        let next = previous;
        if (!window.fired) {
            if (!window.armed && !(Math.abs(x - window.origin.x) + Math.abs(y - window.origin.y) < 12))
                window.armed = true;
            if (window.armed)
                next = Ring.pick((x - window.centre.x) / window.geometryScale, (y - window.centre.y) / window.geometryScale, window.slots, next.group);
        }
        // A drop must land inside the visible sector. Resolve its final choice before
        // publishing, avoiding a transient highlight outside the ring.
        let item = null;
        if (dropping) {
            item = Drops.dropTarget(next, window.slots, (x - window.centre.x) / window.geometryScale, (y - window.centre.y) / window.geometryScale);
            if (!item && next.group < 0)
                next = {
                    slot: -1,
                    sub: -1,
                    group: -1
                };
        }
        // As in the standalone Ring, only a distinct place/subpiece/group changes the view.
        if (next.slot !== previous.slot || next.sub !== previous.sub || next.group !== previous.group)
            window.choice = next;
        return item;
    }
    function fire(item) {
        window.interacted = true;
        if (window.fired)
            return;
        window.fired = { slot: window.choice.slot, sub: window.choice.sub };
        fireTimer.item = item;
        fireTimer.start();
    }
    // The key or button went up.
    function letGo() {
        if (window.dropMode)
            return;
        if (window.placed)
            window.interacted = true;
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
    // The Ring-owned traversal model is shared with the standalone menu.
    function step(by) {
        if (window.dropMode || window.fired)
            return;
        if (!window.placed)
            window.place(window.width / 2, window.height / 2);
        window.interacted = true;
        window.ring.held = false;
        window.choice = Ring.keyboardStep(window.choice, window.slots, by, window.ring.actions, window.ring.sendsKeys);
    }
    function enter() {
        if (window.dropMode || window.fired)
            return;
        if (!window.placed)
            window.place(window.width / 2, window.height / 2);
        window.interacted = true;
        window.ring.held = false;
        const item = Ring.chosen(window.choice, window.slots);
        if (item && Ring.keyboardReady(item, window.ring.actions, window.ring.sendsKeys))
            window.fire(item);
        else
            window.choice = Ring.keyboardEnterGroup(window.choice, window.slots, window.ring.actions, window.ring.sendsKeys);
    }
    function back() {
        if (window.dropMode || window.fired)
            return;
        window.interacted = true;
        window.ring.held = false;
        window.choice = Ring.keyboardBack(window.choice, window.slots);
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
                const local = Ring.cursorOnScreen(decoded, window.screen);
                if (local)
                    window.place(local.x, local.y);
            }
        }
    }

    // Keep an active drag separate from the shortcut release and keyboard paths.
    property bool dragging: false
    property var dragSlots: []
    readonly property bool dropMode: window.dragging || !!window.ring.dropOnly
    property bool localSendInstalled: false
    property var dragItems: []
    readonly property var dragPhone: window.dragging ? window.services.phone : null
    onDragPhoneChanged: if (window.dragPhone)
        window.dragPhone.acquire('ring-drop')
    Component.onDestruction: if (window.dragPhone)
        window.dragPhone.release('ring-drop')
    Connections {
        target: window.dragPhone
        function onPrimaryChanged() {
            if (window.dragging && window.choice.slot < 0 && !window.interacted)
                window.buildSlots();
        }
    }
    Process {
        id: localSendProbe
        command: ["sh", "-c", "command -v localsend >/dev/null"]
        onExited: code => {
            window.localSendInstalled = code === 0;
            if (window.dragging && window.choice.slot < 0 && !window.interacted)
                window.buildSlots();
        }
    }
    function buildSlots() {
        const services = window.services;
        const shelf = services.shelf;
        const phone = services.phone?.primary;
        const files = window.dragItems.filter(item => item.kind === 'file').map(item => item.uri);
        const routes = files.length && files.length === window.dragItems.length ? Sending.routeActions({
            uris: files, phone: phone, localSendInstalled: window.localSendInstalled,
            method: services.config.documents.interface.sendFiles
        }, services.i18n).map(row => Object.assign({}, row, { device: phone?.id })) : [];
        window.dragSlots = Drops.dropSlots(window.ring.slots, window.ring.actions,
            Tools.toolEntries(services.plugins.catalog), window.dragItems, shelf && shelf.ready && shelf.writable, routes);
    }
    function startDrag(drag) {
        window.dragItems = Chip.offerItems(drag);
        window.dragging = true;
        window.ring.held = false;
        window.buildSlots();
        if (window.ring.writable && window.dragItems.some(item => item.kind === 'file'))
            localSendProbe.running = true;
        window.targetAt(drag);
    }
    function targetAt(drag) {
        return window.point(drag.x, drag.y, true);
    }
    function receiveDrop(drop, item) {
        if (!item || !window.ring.writable || window.fired || !(drop.supportedActions & Qt.CopyAction))
            return false;
        const services = window.services;
        if (item.stash) {
            const shelf = services.shelf;
            const data = DropLogic.readShelfOffer(drop);
            const request = data.ok ? DropLogic.shelfDropRequest(data.offer) : null;
            return !!(request && shelf?.ready && shelf.writable && shelf[request.method](request.uris || request.offer));
        }
        const offer = DropLogic.readOffer(drop);
        if (item.send) {
            const files = offer.ok && offer.mime === 'text/uri-list' ? Shelf.parseUriList(offer.value) : null;
            if (!files || !files.ok || files.uris.length !== window.dragItems.length
                    || !files.uris.every((uri, index) => uri === window.dragItems[index].uri))
                return false;
            if (item.send === 'send-localsend') {
                const parsed = Shelf.localFilePaths(files.uris);
                if (!window.localSendInstalled || !parsed.ok)
                    return false;
                Quickshell.execDetached(['localsend'].concat(parsed.paths));
                return true;
            }
            const phone = services.phone;
            if (!phone?.active || !item.device || phone.primary?.id !== item.device
                    || !Phone.can(phone.primary, 'share') || !Phone.shareableUris(files.uris).ok)
                return false;
            phone.share(item.device, files.uris);
            return true;
        }
        const workspace = services.toolWorkspace;
        const input = Drops.toolInput(offer, item, window.outputId);
        if (!input || !workspace || workspace.picked || !services.popups
                || (input.targetId && !Tools.toolEntries(services.plugins.catalog).some(entry => entry.manifest.id === input.targetId)))
            return false;
        if (!services.popups.open('left', input.outputId))
            return false;
        workspace.picked = input;
        return true;
    }
    // A drag may end before the layer receives its first Wayland enter.
    Timer {
        id: arrival
        interval: 1000
        running: !!window.ring.dropOnly && !window.dragging
        onTriggered: window.ring.close()
    }
    DropArea {
        anchors.fill: parent
        onEntered: function (drag) {
            if (window.fired || !window.ring.writable || !DropLogic.offerMime(drag.formats) || !(drag.supportedActions & Qt.CopyAction)) {
                drag.accepted = false;
                return;
            }
            window.startDrag(drag);
            // Keep tracking from the centre, where there is no target yet.
            drag.accept(Qt.CopyAction);
        }
        onPositionChanged: function (drag) {
            if (window.targetAt(drag))
                drag.accept(Qt.CopyAction);
            else
                drag.accepted = false;
        }
        onDropped: function (drop) {
            if (window.receiveDrop(drop, window.targetAt(drop)))
                drop.accept(Qt.CopyAction);
            else
                drop.accepted = false;
            window.ring.close();
        }
        onExited: window.ring.close()
    }

    MouseArea {
        enabled: !window.dropMode
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onEntered: window.point(mouseX, mouseY, false)
        onPositionChanged: function (mouse) {
            window.point(mouse.x, mouse.y, false);
        }
        onPressed: function (mouse) {
            if (!window.placed)
                window.place(mouse.x, mouse.y);
            window.interacted = true;
        }
        onClicked: function (mouse) {
            if (mouse.button !== Qt.LeftButton) {
                window.ring.close();
                return;
            }
            window.point(mouse.x, mouse.y, false);
            const item = Ring.chosen(window.choice, window.slots);
            if (item)
                window.fire(item);
            else if (window.choice.group < 0)
                window.ring.close();
        }
    }
    FocusScope {
        enabled: !window.dropMode
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.ring.close()
        Keys.onRightPressed: window.step(1)
        Keys.onDownPressed: window.step(1)
        Keys.onTabPressed: window.step(1)
        Keys.onLeftPressed: window.step(-1)
        Keys.onUpPressed: window.step(-1)
        Keys.onBacktabPressed: window.step(-1)
        Keys.onPressed: function (event) {
            if (event.key === Qt.Key_Backspace) {
                window.back();
                event.accepted = true;
            }
        }
        Keys.onReturnPressed: function (event) {
            if (!event.isAutoRepeat)
                window.enter();
        }
        Keys.onEnterPressed: function (event) {
            if (!event.isAutoRepeat)
                window.enter();
        }
        Keys.onSpacePressed: function (event) {
            if (!event.isAutoRepeat)
                window.enter();
        }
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
        viewport: Qt.rect(-view.x, -view.y, window.width, window.height)
        geometryScale: window.geometryScale
        services: window.services
        slots: window.slots
        actions: window.ring.actions
        sendsKeys: window.ring.sendsKeys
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
