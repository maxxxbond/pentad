import QtQuick
import Quickshell
import "../logic/pip.mjs" as Pip

// Live copies of windows on top of the desktop (logic/pip.mjs). shell/PipHost.qml gives each one its
// layer window; a window is captured only while its picture is open. Kept for the session.
QtObject {
    id: root
    required property var services
    property var pips: []
    readonly property var compositor: services.compositor
    // A compositor that cannot hand over single windows has no pictures to show.
    readonly property bool available: !services.preview && !services.safeMode && compositor.capabilities.windowCapture === true
    // The part of each output a picture may use: all of it but the bar's strip.
    readonly property var areas: {
        const out = ({});
        Quickshell.screens.forEach(screen => {
            out[screen.name] = root.areaOf(screen);
        });
        return out;
    }
    readonly property var openAddresses: Array.from(compositor.toplevels.values).filter(item => !!item).map(item => Pip.pipAddress(item.address))

    onOpenAddressesChanged: reconcile()
    onAreasChanged: reconcile()

    function areaOf(screen) {
        const bar = services.config.documents.layout.barHeight;
        return {
            x: 0,
            y: bar,
            width: screen.width,
            height: screen.height - bar
        };
    }
    function reconcile() {
        if (pips.length)
            apply(Pip.reconcilePips(pips, openAddresses, areas));
    }
    // Every change of the list passes here, so a window that lost its picture stops drawing for it.
    function apply(next) {
        if (next === pips)
            return;
        const before = pips;
        pips = next;
        before.filter(item => !Pip.findPip(next, item.address)).forEach(item => root.keepDrawing(item.address, false));
        next.filter(item => !Pip.findPip(before, item.address)).forEach(item => root.keepDrawing(item.address, true));
    }
    function keepDrawing(address, on) {
        const command = available && compositor.capabilities.runtimeConfig ? Pip.keepDrawing(address, on) : null;
        // A window that is gone has nothing to set.
        if (command && toplevelFor(address))
            compositor.dispatch(compositor.usingLua ? command[0] : command[1]);
    }
    function toplevelFor(address) {
        const target = Pip.pipAddress(address);
        return target ? Array.from(compositor.toplevels.values).find(item => item && Pip.pipAddress(item.address) === target) || null : null;
    }
    function isOpen(address) {
        return !!Pip.findPip(pips, address);
    }

    function open(address) {
        const toplevel = available ? toplevelFor(address) : null;
        if (!toplevel)
            return false;
        const details = toplevel.lastIpcObject || ({});
        const size = Array.isArray(details.size) ? details.size : [0, 0];
        const monitor = toplevel.monitor || compositor.focusedMonitor;
        const output = monitor && areas[monitor.name] ? monitor.name : Object.keys(areas)[0];
        apply(Pip.openPip(pips, {
            address: address,
            output: output,
            width: Number(size[0]),
            height: Number(size[1])
        }, areas[output]));
        return isOpen(address);
    }
    function close(address) {
        apply(Pip.closePip(pips, address));
    }
    // The hotkey: a picture of the focused window, or away with the one it has. With no window
    // focused it closes the newest.
    function toggleActive() {
        const active = compositor.activeToplevel;
        const address = active ? Pip.pipAddress(active.address) : '';
        if (address && !isOpen(address))
            open(address);
        else if (address)
            close(address);
        else if (pips.length)
            close(pips[pips.length - 1].address);
    }
    function move(address, x, y) {
        const item = Pip.findPip(pips, address);
        if (item)
            apply(Pip.movePip(pips, address, x, y, areas[item.output]));
    }
    function resize(address, width, ax, ay) {
        const item = Pip.findPip(pips, address);
        if (item)
            apply(Pip.resizePip(pips, address, width, ax, ay, areas[item.output]));
    }
    function reshape(address, width, height) {
        const item = Pip.findPip(pips, address);
        if (item)
            apply(Pip.reshapePip(pips, address, width, height, areas[item.output]));
    }
    // To the real window, on whatever workspace it is.
    function show(address) {
        const target = Pip.pipAddress(address);
        if (!available || !target)
            return;
        if (!compositor.focusWindow(target))
            compositor.dispatch(compositor.usingLua ? 'hl.dsp.focus({ window = "address:' + target + '" })' : 'focuswindow address:' + target);
    }

    Component.onDestruction: apply([])
}
