pragma ComponentBehavior: Bound
import QtQml
import Quickshell.Io
import "../logic/steam-download-poll.mjs" as Poll

// A single read of the Steam library can serve the island and game care. Neither consumer owns
// the other's lifetime: closing the hub does not turn off the island or the background sleep check.
QtObject {
    id: root
    property string helperPath: ""
    property bool preview: false
    property bool safeMode: false
    property bool careWanted: false
    property bool islandWanted: false
    property bool islandBusy: false
    signal careSample(string text)
    signal islandSample(string text)

    readonly property string directory: !preview && !safeMode && helperPath
        ? helperPath.replace(/\/[^\/]*$/, "") : ""
    readonly property var demand: [directory, careWanted, islandWanted, islandBusy]
    readonly property var schedule: Poll.createSteamDownloadPoll()
    property bool ready: false
    onDemandChanged: if (ready) sync()
    Component.onCompleted: { ready = true; sync(); }

    // Timers are relative; a wall-clock adjustment must not put a minute's sleep check hours away.
    // Use their elapsed intervals as ticks. Estimate only the part between ticks when demand changes.
    property double base: 0
    property double wall: 0
    property double armed: -1
    function now() {
        return armed < 0 ? base : Math.min(armed, base + Math.max(0, Date.now() - wall));
    }
    function arm(at) {
        const next = schedule.nextAt();
        if (next === armed) return;
        base = at;
        wall = Date.now();
        armed = next;
        if (next < 0) timer.stop();
        else {
            timer.interval = Math.max(1, next - at);
            timer.restart();
        }
    }
    function sync() {
        const at = now();
        schedule.demand(demand[0], demand[1], demand[2], demand[3], at);
        arm(at);
    }

    readonly property Timer timer: Timer {
        repeat: false
        onTriggered: {
            const at = root.armed;
            root.armed = -1;
            root.base = at;
            const source = root.schedule.tick(at, root.reader.running);
            root.arm(at);
            if (source) {
                root.reader.command = ["python3", source + "/pentad_game_downloads.py"];
                root.reader.running = true;
            }
        }
    }
    readonly property Process reader: Process {
        stdout: StdioCollector { id: output }
        stderr: StdioCollector {}
        onExited: function(code) {
            const at = root.now();
            const receivers = root.schedule.finish(at);
            const text = code === 0 ? String(output.text || "") : "";
            if (receivers.care && root.directory && root.careWanted) root.careSample(text);
            if (receivers.island && root.directory && root.islandWanted) root.islandSample(text);
            // A projection may have changed the island cadence synchronously.
            root.arm(root.now());
        }
    }
}
