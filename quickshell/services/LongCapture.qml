pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import '../logic/capture.mjs' as Capture

// Long screenshot: after the capture overlay closes on an area (Screenshot.longCaptureRequested), the
// helper (tools/pentad_long_capture.py) films that area while the user scrolls it and stitches the new
// rows into one tall picture, which opens in the editor. The island shows the capture and finishes it
// on a press; a quiet area finishes it by itself. Needs grim; nothing runs in preview or safe mode.
QtObject {
    id: root
    required property var services
    readonly property string helperPath: services.config.helperPath
        ? services.config.helperPath.replace(/pentad-files\.py$/, 'pentad_long_capture.py') : ''
    // idle | capturing | stitching
    property string phase: 'idle'
    readonly property bool busy: phase !== 'idle'
    readonly property bool capturing: phase === 'capturing'
    // The area in compositor coordinates ({ x, y, width, height }) and the output holding its middle.
    property var area: null
    property string output: ''
    property int frames: 0
    property int pictureHeight: 0
    property int misses: 0
    property double startedAt: 0
    property var process: null
    property bool cancelled: false
    // `result` is { ok, reason, message }, for the island (logic/tool-feedback.mjs feedbackFor 'long').
    signal finished(var result)

    function outputFor(rect) {
        const screens = Quickshell.screens;
        const cx = rect.x + rect.width / 2, cy = rect.y + rect.height / 2;
        for (let i = 0; i < screens.length; i++) {
            const screen = screens[i];
            if (cx >= screen.x && cy >= screen.y && cx < screen.x + screen.width && cy < screen.y + screen.height) return screen.name;
        }
        return screens.length ? screens[0].name : '';
    }

    function start(rect) {
        if (busy) return false;
        const fail = function(reason, message) {
            Qt.callLater(function() { root.finished({ ok: false, reason: reason, message: message || '' }); });
            return false;
        };
        if (services.preview || services.safeMode) return fail('denied');
        const command = Capture.longCaptureCommand(helperPath, rect);
        if (!command) return fail('long-area');
        const worker = workerComponent.createObject(root, { command: command });
        if (!worker) return fail('unavailable', 'Could not start the long screenshot helper');
        area = { x: rect.x, y: rect.y, width: rect.width, height: rect.height };
        output = outputFor(rect);
        frames = 0;
        pictureHeight = 0;
        misses = 0;
        cancelled = false;
        startedAt = Date.now();
        process = worker;
        phase = 'capturing';
        worker.running = true;
        return true;
    }

    // Keep what was taken and open it in the editor.
    function finish() {
        if (!capturing || !process) return false;
        phase = 'stitching';
        process.signal(10);
        return true;
    }

    // Stop and keep nothing.
    function cancel() {
        if (!busy || !process) return false;
        cancelled = true;
        process.signal(15);
        return true;
    }

    function line(text) {
        const event = Capture.longCaptureLine(text);
        if (!event) return;
        if (event.kind === 'frame') {
            frames = event.frames;
            pictureHeight = event.height;
            misses = event.misses;
        } else if (event.kind === 'done') {
            const opened = services.screenshot && services.screenshot.openLong(event.result, output);
            settle(opened ? { ok: true, reason: 'ok', message: '' } : { ok: false, reason: 'busy', message: '' });
        } else settle({ ok: false, reason: cancelled ? 'cancelled' : /grim/.test(event.error) ? 'missing-grim' : 'service-failed',
            message: event.error });
    }

    property var outcome: null
    function settle(result) {
        if (!outcome) outcome = result;
    }

    function exited(worker, code) {
        if (worker !== process) return;
        process = null;
        const result = outcome || { ok: false, reason: cancelled ? 'cancelled' : 'service-failed',
            message: code === 0 ? '' : 'The long screenshot stopped' };
        outcome = null;
        phase = 'idle';
        area = null;
        output = '';
        worker.destroy();
        finished(result);
    }

    property Component workerComponent: Component {
        Process {
            id: worker
            property bool startedOnce: false
            stdout: SplitParser {
                onRead: function(data) { root.line(data); }
            }
            stderr: StdioCollector {}
            onStarted: startedOnce = true
            // The last line may still be on its way when the exit arrives.
            onExited: function(code) { Qt.callLater(function() { root.exited(worker, code); }); }
            onRunningChanged: if (!running && !startedOnce) root.exited(worker, 127)
            // The helper ends itself within three minutes; this only catches one that hangs.
            property Timer deadline: Timer {
                interval: 200000
                running: true
                onTriggered: if (worker.running) worker.signal(9)
            }
        }
    }

    property Connections screenshotConnections: Connections {
        target: root.services.screenshot || null
        ignoreUnknownSignals: true
        function onLongCaptureRequested(area) { root.start(area); }
    }

    Component.onDestruction: if (process && process.running) process.signal(15)
}
