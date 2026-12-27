"""Actual Settings sync card and preview confirmation; native process boundary shimmed."""
import os,tempfile
from pathlib import Path
from PySide6.QtCore import QUrl,Qt,QPoint,QObject,qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
from chat_v4_qt import shims,find

ROOT=Path(__file__).resolve().parents[2]
def click(view,control):
    point=control.mapToScene(control.boundingRect().center())
    QTest.mouseClick(view,Qt.MouseButton.LeftButton,Qt.KeyboardModifier.NoModifier,QPoint(round(point.x()),round(point.y())))
    QTest.qWait(60)
def main():
    app=QGuiApplication([]);warn=[]
    qInstallMessageHandler(lambda level,context,text:warn.append(text) if "file:" in text else None)
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td);imports=tmp/"imports";imports.mkdir()
        (imports/"qs").symlink_to(ROOT/"quickshell",target_is_directory=True)
        shims(imports)
        fixture=tmp/"fixture.qml"
        fixture.write_text('''import QtQuick
import qs.features.settings
import qs.services
Rectangle {
    width:540;height:280;color:"#101410"
    property alias sync: service
    GreeterAppearance {id:service;objectName:"fixture-sync";preview:true}
    QtObject {
        id:services
        property var greeterAppearance: service
        property var wallpaper: QtObject { property var document: ({fill:"crop"});function displayPathFor(output){return "/tmp/fixture.jpg"} }
        property var config: QtObject {property var documents: ({layout:{clockFormat:"12h"}})}
        function text(source,args) { return args && args.name ? source.replace("{name}",args.name) : source }
    }
    SettingsGreeterSync { anchors.top:parent.top;anchors.topMargin:20;anchors.horizontalCenter:parent.horizontalCenter;width:500;services:services }
}
''')
        view=QQuickView();view.engine().addImportPath(str(imports));view.setSource(QUrl.fromLocalFile(str(fixture)))
        assert view.status()==QQuickView.Status.Ready,[e.toString() for e in view.errors()]
        view.show();QTest.qWait(120);root=view.rootObject();service=root.findChild(QObject,"fixture-sync")
        assert not service.property("confirming")
        click(view,find(root,"greeter-sync-now"));assert service.property("confirming")
        assert not service.property("busy")
        proof=Path(os.environ["GREETER_PROOF"]);assert view.grabWindow().save(str(proof/"08-settings-sync-confirm.png"))
        click(view,find(root,"greeter-sync-cancel"));assert not service.property("confirming") and service.property("status")==""
        click(view,find(root,"greeter-sync-now"));assert service.property("confirming")
        click(view,find(root,"greeter-sync-now"));assert service.property("status")=="preview" and not service.property("busy")
        click(view,find(root,"greeter-sync-rollback"));assert service.property("operation")=="rollback"
        click(view,find(root,"greeter-sync-cancel"));assert not service.property("confirming")
        view.close();QTest.qWait(30)
    assert not warn,warn
    print("Qt Settings sync/card cancellation and preview confirmation; worker never invoked; zero QML diagnostics")
if __name__=="__main__":main()
