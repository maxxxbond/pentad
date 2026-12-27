#!/usr/bin/env python3
"""Exercise the actual production QML reconnect callbacks with Qt, no IPC client/compositor.

Run: python3 tests/tooling/workspace_activation_qt.py (requires PySide6).
Nothing executes or connects to a socket: only Quickshell's native Process/singleton are stubs.
"""
import shutil
import tempfile
from pathlib import Path

from PySide6.QtCore import QCoreApplication, QUrl, qVersion
from PySide6.QtQml import QQmlComponent, QQmlEngine

ROOT = Path(__file__).resolve().parents[2]

def fixture(directory, kind):
    (directory / "logic").symlink_to(ROOT / "quickshell/logic", target_is_directory=True)
    services = directory / "services"
    services.mkdir()
    # Copy rather than symlink so local QML import resolution is isolated from other shell services.
    for name in ("Compositor", "CompositorIpc", "Hyprland"):
        shutil.copy(ROOT / "quickshell/services" / (name + ".qml"), services)
    (services / "CompositorHyprland.qml").write_text(
        "import QtQml\nQtObject { property bool active: false; signal rawEvent(var event) }")
    shutil.copy(ROOT / "tests/fixtures/desktop-activation/Reconnect.qml", directory)
    stubs = directory / "Quickshell"
    io = stubs / "Io"
    io.mkdir(parents=True)
    (stubs / "qmldir").write_text("module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\n")
    (stubs / "Quickshell.qml").write_text(
        'pragma Singleton\nimport QtQml\nQtObject { property var screens: []; '
        'function env(name) {return name === "PENTAD_COMPOSITOR" ? "' + kind + '" : ""} }')
    (io / "qmldir").write_text("module Quickshell.Io\n" + "".join(
        f"{name} 1.0 {name}.qml\n" for name in ("Process", "SplitParser", "StdioCollector")))
    (io / "SplitParser.qml").write_text("import QtQml\nQtObject { signal read(string line) }")
    (io / "StdioCollector.qml").write_text("import QtQml\nQtObject { property string text: '' }")
    (io / "Process.qml").write_text("""import QtQml
QtObject {
    property var command: []; property QtObject stdout; property QtObject stderr
    property bool running: false; property int processId: 0; property var history: []
    signal started(); signal exited(int code, int status)
    onRunningChanged: if (running) history = history.concat([command.slice()])
}""")

def run(kind):
    with tempfile.TemporaryDirectory() as name:
        directory = Path(name)
        fixture(directory, kind)
        engine = QQmlEngine()
        warnings = []
        engine.warnings.connect(lambda items: warnings.extend(i.toString() for i in items))
        engine.addImportPath(name)
        component = QQmlComponent(engine, QUrl.fromLocalFile(str(directory / "Reconnect.qml")))
        harness = component.create()
        assert harness is not None, [i.toString() for i in component.errors()]
        result = harness.verify(kind)
        assert result == "ok", result
        QCoreApplication.processEvents()
        assert not warnings, warnings
        print(f"Qt {qVersion()} {kind}: retired replies and queued/recycled IDs dropped; one direct focus for fresh target")

if __name__ == "__main__":
    app = QCoreApplication([])
    for backend in ("sway", "mango"):
        run(backend)
