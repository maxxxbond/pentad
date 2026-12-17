pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/display-layout.mjs" as Layout

// Displays: what is connected, a draft the Displays page edits, and the profiles Pentad restores.
//
// `hyprctl monitors all -j` is read when the page opens, when a display is connected or removed and
// after Hyprland reloads its configuration. Apply runs one hyprctl command per display and starts a
// countdown: Keep saves the layout as the profile for this set of displays (displays.json), and
// anything else (Revert, the countdown, closing Pentad) puts the previous layout back. When a set of
// displays with a saved profile is connected, or a config reload resets the layout, the profile is
// applied again without asking. Hyprland's own configuration files are never written.
//
// Preview mode shows two sample displays and runs nothing; safe mode reads but never applies.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property bool preview: false
    property bool safeMode: false

    // { kind: 'loading' | 'ready' | 'unavailable', reason }
    property var state: ({
            kind: 'loading',
            reason: ''
        })
    property var outputs: []
    property var draft: []
    property string selected: ''
    // While a change waits for Keep: the layout to go back to.
    property var previous: null
    property int remaining: 0
    property bool applying: false
    property string lastError: ''
    // One automatic restore per connection change, so a display that refuses a mode is not retried forever.
    property string restoredKey: ''

    readonly property var document: config && config.documents && config.documents.displays ? config.documents.displays : ({})
    readonly property bool restore: document.restore !== false
    readonly property var profiles: document.profiles || ({})
    readonly property bool confirming: previous !== null
    readonly property bool changed: !Layout.sameLayout(draft, outputs)
    readonly property string problem: Layout.problem(draft)
    readonly property var selectedOutput: draft.find(output => output.name === selected) || draft[0] || null

    signal applied(bool ok, string reason)

    function usingLua() {
        return !!root.compositor.usingLua;
    }

    function refresh() {
        if (root.preview) {
            root.accept(root.sample());
            return;
        }
        if (!root.compositor.capabilities.runtimeConfig) {
            root.state = {
                kind: 'unavailable',
                reason: 'unsupported'
            };
            return;
        }
        if (root.reader.running) {
            root.rereadWanted = true;
            return;
        }
        root.readerStarted = false;
        root.reader.running = true;
    }

    function accept(monitors) {
        const next = Layout.outputsFrom(monitors);
        const keepDraft = root.changed && !root.confirming && Layout.profileKey(next) === Layout.profileKey(root.outputs);
        root.outputs = next;
        if (!keepDraft)
            root.draft = next;
        if (!next.some(output => output.name === root.selected))
            root.selected = next.length ? next[0].name : '';
        root.state = {
            kind: next.length ? 'ready' : 'unavailable',
            reason: next.length ? '' : 'no-displays'
        };
    }

    // ---- the draft the page edits ----

    function select(name) {
        root.selected = name;
    }
    function change(name, values) {
        root.draft = Layout.withChange(root.draft, name, values);
    }
    function move(name, x, y) {
        root.draft = Layout.placed(root.draft, name, Math.round(x), Math.round(y));
    }
    // The keyboard's move: to one side of all the other displays ("left", "right", "up", "down").
    function moveToSide(name, side) {
        root.draft = Layout.movedToSide(root.draft, name, side);
    }
    function discard() {
        root.draft = root.outputs;
    }

    // ---- applying ----

    function apply() {
        if (root.applying || root.confirming || root.problem !== '' || !root.changed)
            return false;
        if (root.safeMode) {
            root.lastError = 'safe-mode';
            return false;
        }
        root.previous = root.outputs;
        root.run(Layout.normalized(root.draft), function (ok) {
            if (!ok) {
                root.revert();
                return;
            }
            root.remaining = Layout.confirmSeconds;
            root.countdown.restart();
        });
        return true;
    }

    function keep() {
        if (!root.confirming)
            return;
        root.countdown.stop();
        const kept = root.draft;
        root.previous = null;
        root.restoredKey = Layout.profileKey(kept);
        if (root.config && !root.preview) {
            root.config.save('displays', {
                schemaVersion: 1,
                restore: root.restore,
                profiles: Layout.withProfile(root.profiles, kept, new Date().toISOString())
            });
        }
        root.applied(true, '');
    }

    function revert() {
        root.countdown.stop();
        const back = root.previous;
        root.previous = null;
        if (!back) {
            root.discard();
            return;
        }
        root.draft = back;
        root.run(back, function () {
            root.applied(false, root.lastError || 'reverted');
        });
    }

    // Puts the saved profile for the connected displays back when the layout differs from it.
    function restoreProfile() {
        if (!root.restore || root.preview || root.safeMode || root.confirming || root.applying)
            return;
        const key = Layout.profileKey(root.outputs);
        if (key === '' || key === root.restoredKey)
            return;
        root.restoredKey = key;
        const wanted = Layout.fromProfile(root.profiles, root.outputs);
        if (wanted && !Layout.sameLayout(wanted, root.outputs)) {
            root.draft = wanted;
            root.run(wanted, function () {});
        }
    }

    function run(layout, done) {
        root.applying = true;
        root.lastError = '';
        if (root.preview) {
            root.applying = false;
            root.outputs = layout;
            root.draft = layout;
            done(true);
            return;
        }
        root.queue = Layout.commands(layout, root.usingLua());
        root.queueDone = done;
        root.queueFailed = false;
        root.next();
    }

    property var queue: []
    property var queueDone: null
    property bool queueFailed: false
    property bool readerStarted: false
    property bool rereadWanted: false

    function next() {
        if (root.queue.length === 0) {
            root.applying = false;
            const done = root.queueDone;
            root.queueDone = null;
            root.settle.restart();
            if (done)
                done(!root.queueFailed);
            return;
        }
        root.writer.command = root.queue[0];
        root.queue = root.queue.slice(1);
        root.writer.running = true;
    }

    property Process writer: Process {
        stdout: StdioCollector {
            id: writerOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            const text = String(writerOut.text || '').trim();
            // hyprctl answers "ok"; eval also reports a Lua error as text with exit code 0.
            if (code !== 0 || (text !== '' && text.toLowerCase() !== 'ok')) {
                root.queueFailed = true;
                root.lastError = text || 'failed';
            }
            Qt.callLater(root.next);
        }
    }

    property Process reader: Process {
        command: ['hyprctl', 'monitors', 'all', '-j']
        stdout: StdioCollector {
            id: readerOut
        }
        stderr: StdioCollector {}
        onStarted: root.readerStarted = true
        onRunningChanged: if (!running && !root.readerStarted)
            root.state = {
                kind: 'unavailable',
                reason: 'missing'
            }
        onExited: function (code) {
            if (code === 0) {
                try {
                    root.accept(JSON.parse(readerOut.text || '[]'));
                    Qt.callLater(root.restoreProfile);
                } catch (error) {
                    root.state = {
                        kind: 'unavailable',
                        reason: 'invalid'
                    };
                }
            } else if (root.state.kind !== 'ready') {
                root.state = {
                    kind: 'unavailable',
                    reason: 'failed'
                };
            }
            if (root.rereadWanted) {
                root.rereadWanted = false;
                Qt.callLater(root.refresh);
            }
        }
    }

    // Hyprland settles a mode change over a few frames; read the result after it.
    property Timer settle: Timer {
        interval: 400
        onTriggered: root.refresh()
    }

    property Timer countdown: Timer {
        interval: 1000
        repeat: true
        onTriggered: {
            root.remaining = Math.max(0, root.remaining - 1);
            if (root.remaining === 0)
                root.revert();
        }
    }

    // Connections change in bursts (a dock brings several displays); one read after the last event.
    property Timer hotplug: Timer {
        interval: 700
        onTriggered: {
            root.restoredKey = '';
            root.refresh();
        }
    }

    property Connections events: Connections {
        target: root.compositor
        enabled: !root.preview
        function onRawEvent(event) {
            if (!event)
                return;
            const name = event.name;
            if (name === 'monitoradded' || name === 'monitoraddedv2' || name === 'monitorremoved' || name === 'monitorremovedv2' || name === 'configreloaded')
                root.hotplug.restart();
        }
    }

    function sample() {
        return [
            {
                name: 'eDP-1',
                description: 'Built-in display',
                make: 'BOE',
                model: 'NE160QDM',
                serial: '',
                width: 2560,
                height: 1600,
                refreshRate: 165,
                x: 0,
                y: 0,
                scale: 1.25,
                transform: 0,
                disabled: false,
                vrr: false,
                availableModes: ['2560x1600@165.00Hz', '2560x1600@60.00Hz', '1920x1200@60.00Hz']
            },
            {
                name: 'DP-1',
                description: 'Dell U2723QE',
                make: 'Dell Inc.',
                model: 'DELL U2723QE',
                serial: 'PREVIEW',
                width: 3840,
                height: 2160,
                refreshRate: 60,
                x: 2048,
                y: 0,
                scale: 1.5,
                transform: 0,
                disabled: false,
                vrr: false,
                availableModes: ['3840x2160@60.00Hz', '3840x2160@30.00Hz', '2560x1440@59.95Hz', '1920x1080@60.00Hz']
            }
        ];
    }

    Component.onCompleted: refresh()
    // Closing Pentad while a change waits for Keep leaves the previous layout, as the countdown would.
    Component.onDestruction: if (root.confirming && root.previous && !root.preview) {
        for (const argv of Layout.commands(root.previous, root.usingLua()))
            Quickshell.execDetached(argv);
    }
}
