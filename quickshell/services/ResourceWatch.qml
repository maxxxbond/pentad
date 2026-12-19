pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/resource-watch.mjs" as Rules
import "../logic/i18n.mjs" as Words

// Warnings when the computer runs short for a while (logic/resource-watch.mjs): memory or video
// memory over 90 %, or the processor or graphics card over 90 °C, for a minute. Each warning is an
// ordinary notification from Pentad, so automatic Do not disturb holds it during a game and the
// summary afterwards counts it. The sensor files are found once by `pentad_game_stats.py sensors`;
// a computer without one of them simply never warns about it. Off with interface.resourceWarnings,
// and in preview and safe mode.
QtObject {
    id: root
    property var config
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool active: !preview && !safeMode && documentValue.resourceWarnings !== false
    readonly property string helpersDir: config && config.helperPath ? String(config.helperPath).replace(/\/[^\/]*$/, "") : ""
    property var sensors: null
    property var watch: Rules.emptyState()

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : Words.translate(null, source, args); }
    function read(view, path) {
        if (!path) return "";
        view.path = path;
        view.reload();
        return String(view.text() || "");
    }
    function check() {
        if (!root.active || !root.sensors) return;
        const reading = Rules.sample({ meminfo: read(memoryFile, "/proc/meminfo"),
            vramUsed: read(vramUsedFile, root.sensors.vramUsed), vramTotal: read(vramTotalFile, root.sensors.vramTotal),
            gpuTemp: read(gpuTempFile, root.sensors.gpuTemp), cpuTemp: read(cpuTempFile, root.sensors.cpuTemp) });
        const next = Rules.step(root.watch, reading, Date.now());
        root.watch = next.state;
        next.warnings.forEach(function (warning) {
            const message = Rules.warningMessage(warning, root.t);
            if (message) Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=" + message.icon,
                "--", message.title, message.body]);
        });
    }
    onActiveChanged: {
        root.watch = Rules.emptyState();
        if (active && !sensors && helpersDir && !sensorProbe.running) sensorProbe.running = true;
    }
    Component.onCompleted: if (active && helpersDir) sensorProbe.running = true

    property Process sensorProbe: Process {
        command: ["python3", root.helpersDir + "/pentad_game_stats.py", "sensors"]
        stdout: StdioCollector { id: sensorOut }
        onExited: function (code) {
            root.sensors = Rules.parseSensors(code === 0 ? sensorOut.text : "");
        }
    }
    property Timer sampler: Timer {
        interval: Rules.sampleSeconds * 1000
        repeat: true
        running: root.active && root.sensors !== null
        onTriggered: root.check()
    }
    property FileView memoryFile: FileView { blockLoading: true; watchChanges: false; printErrors: false }
    property FileView vramUsedFile: FileView { blockLoading: true; watchChanges: false; printErrors: false }
    property FileView vramTotalFile: FileView { blockLoading: true; watchChanges: false; printErrors: false }
    property FileView gpuTempFile: FileView { blockLoading: true; watchChanges: false; printErrors: false }
    property FileView cpuTempFile: FileView { blockLoading: true; watchChanges: false; printErrors: false }
}
