"""Execute the real ChangeJournal QML with deterministic mocked Config I/O."""
from pathlib import Path
import sys
from PySide6.QtCore import QUrl, QTimer
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine

app = QGuiApplication([])
engine = QQmlApplicationEngine()
engine.exit.connect(app.exit)
engine.load(QUrl.fromLocalFile(str(Path(__file__).with_name('SessionFixture.qml').resolve())))
if not engine.rootObjects():
    sys.exit(1)
QTimer.singleShot(10000, lambda: app.exit(124))
sys.exit(app.exec())
