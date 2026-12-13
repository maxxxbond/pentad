import QtQuick
import Quickshell
import "../logic/capture-pins.mjs" as Pins

// Captures pinned over the desktop (logic/capture-pins.mjs). The picture of each pin is a private
// file the screenshot helper wrote to $XDG_RUNTIME_DIR/pentad-pins; closing a pin removes it, and
// files left by an earlier run of the shell are removed at start. Pins are kept for the session.
QtObject {
    id: root
    required property var services
    property var pins: []
    property int serial: 0
    readonly property bool enabled: !services.preview && !services.safeMode
    readonly property string directory: (Quickshell.env('XDG_RUNTIME_DIR') || '/tmp') + '/pentad-pins'

    function screenSize(output) {
        const screen = Quickshell.screens.find(item => item.name === output);
        return screen ? {
            width: screen.width,
            height: screen.height
        } : null;
    }
    function outputNames() {
        return Quickshell.screens.map(item => item.name);
    }

    // `placement`: { output, x, y, width, height } from Screenshot.outputPlacement. Without a known
    // output or place, the pin opens in the middle of the first output.
    function add(path, placement) {
        const names = outputNames();
        if (!enabled || !Pins.isPinFile(path) || !placement || !names.length) {
            discard(path);
            return '';
        }
        const output = screenSize(placement.output) ? String(placement.output) : names[0];
        const screen = screenSize(output);
        const known = value => typeof value === 'number' && isFinite(value);
        const entry = {
            id: 'pin-' + (++serial),
            path: path,
            output: output,
            width: placement.width,
            height: placement.height,
            x: known(placement.x) && output === placement.output ? placement.x : Math.round((screen.width - placement.width) / 2),
            y: known(placement.y) && output === placement.output ? placement.y : Math.round((screen.height - placement.height) / 2)
        };
        const dropped = Pins.overflow(pins);
        const next = Pins.addPin(pins, entry, screen);
        if (next === pins) {
            discard(path);
            return '';
        }
        dropped.forEach(pin => discard(pin.path));
        pins = next;
        return entry.id;
    }
    function move(id, x, y) {
        const pin = find(id);
        if (pin)
            pins = Pins.movePin(pins, id, x, y, screenSize(pin.output));
    }
    function zoom(id, factor, x, y) {
        const pin = find(id);
        if (pin)
            pins = Pins.zoomPin(pins, id, factor, x, y, screenSize(pin.output));
    }
    function resetZoom(id) {
        const pin = find(id);
        if (pin)
            pins = Pins.resetZoom(pins, id, screenSize(pin.output));
    }
    function close(id) {
        const pin = find(id);
        if (!pin)
            return;
        pins = Pins.removePin(pins, id);
        discard(pin.path);
    }
    // The newest pin (the list keeps the order they were pinned in).
    function closeLast() {
        if (pins.length)
            close(pins[pins.length - 1].id);
    }
    function closeAll() {
        const list = pins;
        pins = [];
        list.forEach(pin => discard(pin.path));
    }
    function copy(id) {
        const pin = find(id);
        if (!enabled || !pin)
            return false;
        Quickshell.execDetached(['sh', '-c', 'wl-copy --type image/png < "$1"', 'pentad', pin.path]);
        return true;
    }
    function find(id) {
        return pins.find(pin => pin.id === id) || null;
    }
    function discard(path) {
        if (enabled && Pins.isPinFile(path) && path.indexOf(directory + '/') === 0)
            Quickshell.execDetached(['rm', '-f', '--', path]);
    }

    readonly property Connections screens: Connections {
        target: Quickshell
        function onScreensChanged() {
            root.pins = Pins.rehome(root.pins, root.outputNames());
        }
    }
    Component.onCompleted: {
        if (enabled)
            Quickshell.execDetached(['find', directory, '-maxdepth', '1', '-type', 'f', '-name', 'pin-*.png', '-delete']);
    }
    Component.onDestruction: closeAll()
}
