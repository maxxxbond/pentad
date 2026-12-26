pragma ComponentBehavior: Bound
import QtQml
import Quickshell.Io

// Deliberately non-detached. Disposing this stream on close, pause, minimize,
// source change or shell teardown also terminates its one read-only helper.
Process {
    id: stream
    required property string key
    required property string helperDir
    signal lineReady(string line)
    signal ended(int exitCode)
    command: key === "system"
        ? ["python3", "-u", helperDir + "/pentad_resource_monitor.py"]
        : ["python3", "-u", helperDir + "/pentad_resource_gpu.py", key]
    stdout: SplitParser { onRead: function(line) { stream.lineReady(line); } }
    onExited: function(code) { ended(code); }
    function begin() { running = true; }
    function halt() { running = false; }
}
