import QtQuick
import Quickshell
import qs.shell
import '../logic/ring.mjs' as Ring

// A deliberately small layer gets its cursor reply before a later configure grows it.
ShellRoot {
    id: root
    property var checks: []
    property int step: 0
    function check(name, passed) { checks.push({ name: name, passed: passed === true }); }
    function cursorReply(screen, x, y) { return { x: screen.x + x, y: screen.y + y }; }
    property QtObject services: QtObject {
        property var hyprland: ({ state: { kind: 'ready', value: {
            outputs: [{ id: 'fixture', name: Quickshell.screens[0].name }], focusedOutputId: 'fixture'
        } } })
        property var compositor: null
        property var hotkeys: null
        property QtObject ring: QtObject {
            property var slots: Ring.DEFAULT_SLOTS
            property var actions: []
            property bool held: true
            property bool sendsKeys: false
            signal released()
            function close() {}
            function run(item) {}
        }
        function text(source) { return source; }
    }
    RingWindow {
        id: ring
        services: root.services
        anchors { top: true; left: true; bottom: false; right: false }
        implicitWidth: 500
        implicitHeight: 500
        Component.onCompleted: {
            // Only scripted inputs take part in this configure race.
            for (const child of ring.contentItem.children) {
                if (child.hoverEnabled !== undefined) child.enabled = false;
            }
        }
    }
    Timer {
        interval: 400
        running: true
        repeat: true
        onTriggered: {
            const step = root.step++;
            if (step === 0) {
                ring.placed = false;
                ring.interacted = false;
                const local = Ring.cursorOnScreen(root.cursorReply(ring.screen, 450, 450), ring.screen);
                root.check('reply-is-on-screen', !!local);
                if (local) ring.place(local.x, local.y);
                root.check('initial-size-clamps-pointer', ring.width === 500 && ring.height === 500
                    && ring.centre.x === 316 && ring.centre.y === 316);
                ring.implicitWidth = 960;
            } else if (step === 1) {
                root.check('width-configure-corrects-x', ring.width === 960 && ring.centre.x === 450 && ring.centre.y === 316);
                ring.implicitHeight = 800;
            } else if (step === 2) {
                root.check('height-configure-corrects-y-and-arms', ring.height === 800 && ring.centre.y === 450 && ring.armed);
                ring.step(1);
                ring.implicitWidth = 500;
                ring.implicitHeight = 500;
            } else {
                root.check('resize-after-keyboard-use-keeps-centre', ring.centre.x === 450 && ring.centre.y === 450);
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(c => c.passed) ? 'pass' : 'fail', checks: root.checks }));
                Qt.quit();
            }
        }
    }
}
