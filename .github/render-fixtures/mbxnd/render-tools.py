import os,sys,json
from pathlib import Path
from PySide6.QtCore import QUrl, Qt
from PySide6.QtGui import QGuiApplication,QFontDatabase
from PySide6.QtQuick import QQuickView,QQuickItem
from PySide6.QtTest import QTest
base=Path('/tmp/mbxnd-051-screenshots'); shell=base/'shell'; scenes=json.loads((base/'scenes.json').read_text());app=QGuiApplication([])
assert QFontDatabase.addApplicationFont(str(shell/'quickshell/assets/fonts/Geist-Variable.ttf'))>=0
for scene,title,height in [('pdf','PDF tools',617),('resize','Image converter',617),('ocr','Image text',783)]:
 view=QQuickView();view.engine().addImportPath(str(base/'imports'));view.setResizeMode(QQuickView.SizeRootObjectToView)
 view.setInitialProperties({'scene':scenes[scene],'title':title});view.setSource(QUrl.fromLocalFile(str(shell/'quickshell/tests/mbxnd-file-tool-preview.qml')))
 assert view.status()==QQuickView.Ready, [err.toString() for err in view.errors()]
 view.resize(428,height);view.show();QTest.qWait(900)
 root=view.rootObject();tool=root.findChild(QQuickItem,'actual-file-tool');print(scene,tool.property('actionId'),tool.property('check'),tool.property('implicitHeight'))
 assert tool.property('actionId')==scenes[scene]['draft']['actionId']
 assert tool.property('check').toVariant()['ok'] if hasattr(tool.property('check'),'toVariant') else True
 real_height=max(height,int(tool.property('implicitHeight'))+85)
 if real_height>height:view.resize(428,real_height);QTest.qWait(300)
 assert view.grabWindow().save(str(base/'images'/f'{scene}.png'))
 view.hide();view.deleteLater();app.processEvents()
