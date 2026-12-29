from pathlib import Path
from PySide6.QtCore import QUrl
from PySide6.QtGui import QGuiApplication,QFontDatabase
from PySide6.QtQuick import QQuickView,QQuickItem
from PySide6.QtTest import QTest
base=Path('/tmp/mbxnd-051-screenshots'); shell=base/'shell';app=QGuiApplication([])
assert QFontDatabase.addApplicationFont(str(shell/'quickshell/assets/fonts/Geist-Variable.ttf'))>=0
for scene,name in [(0,'ring'),(1,'network'),(2,'replay')]:
 view=QQuickView();view.engine().addImportPath(str(base/'imports'));view.setResizeMode(QQuickView.SizeRootObjectToView)
 view.setInitialProperties({'step':scene});view.setSource(QUrl.fromLocalFile(str(shell/'quickshell/tests/mbxnd-more-qt.qml')))
 assert view.status()==QQuickView.Ready, [err.toString() for err in view.errors()]
 view.resize(1240,760);view.show();QTest.qWait(500)
 if scene==2: view.rootObject().findChild(QQuickItem,'actual-game-replay').setProperty('presented',True)
 QTest.qWait(1200)
 assert view.grabWindow().save(str(base/'images'/f'{name}.png'))
 view.hide();view.deleteLater();app.processEvents()
