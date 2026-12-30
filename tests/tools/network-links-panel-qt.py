"""Pointer/geometry proof of the real NetworkLinksView with a fake host daemon."""
import os, tempfile, pathlib, sys
for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'SWAYSOCK'):
    os.environ.pop(key, None)
os.environ.update(QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software', QML_DISABLE_DISK_CACHE='1')
from PySide6.QtCore import QUrl, Qt, QPointF
from PySide6.QtGui import QGuiApplication, QFontDatabase
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
repo=pathlib.Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as tmp:
    stage=pathlib.Path(tmp); imports=stage/'imports'; imports.mkdir(); (imports/'qs').symlink_to(repo/'quickshell')
    modules={
        '': {'ScriptModel':'import QtQuick\nListModel {property var values: []; onValuesChanged: {clear(); for (const v of values) append({modelData:v})}}'},
        'Hyprland': {'singleton Hyprland':'pragma Singleton\nimport QtQml\nQtObject {readonly property string requestSocketPath: ""}'},
        'Io': {'SplitParser':'import QtQml\nQtObject {property string splitMarker; signal read(string line)}',
               'Socket':'import QtQml\nQtObject {property string path; property bool connected:false; property var parser; signal connectionStateChanged; signal error; function write(s){} function flush(){}}'}
    }
    for module, types in modules.items():
        loc=imports/'Quickshell'/module;loc.mkdir(parents=True,exist_ok=True)
        lines=['module Quickshell'+('.'+module if module else '')]
        for kind,body in types.items():
            name=kind.split()[-1]+'.qml';lines.append(kind+' 1.0 '+name);(loc/name).write_text(body)
        (loc/'qmldir').write_text('\n'.join(lines)+'\n')
    f=stage/'Fixture.qml'
    f.write_text("""
import QtQuick
import qs.features.system
import qs.theme
Rectangle {
  id: root
  width: 385; height: 394
  color: Theme.tokens.surface
  property var tailState: ({ok:false, reason:"daemon-stopped", canStart:true})
  property string errorReason: ""
  property int actions: 0
  property string lastAction: ""
  property bool busy: false
  property bool writable: true
  property bool syncPage: false
  property bool light: false
  onLightChanged: Theme.config=({appearance:light ? "light":"dark",accent:"#6684a1",fontFamily:"Geist",reducedMotion:true})
  Component.onCompleted: Theme.config=({appearance:"dark",accent:"#6684a1",fontFamily:"Geist",reducedMotion:true})
  QtObject {
    id: svc
    function text(s) {return s}
    property var networkSettings: QtObject {
      property var links: QtObject {
        property bool writable: root.writable
        property bool busy: root.busy
        property string pendingAction: root.busy ? root.lastAction : ""
        property string failedService: root.errorReason ? "tail" : ""
        property int viewers: 0
        property var status: ({tail:root.tailState,sync:{ok:true,folders:[],devices:[]}})
        property var failures: ({tail:root.errorReason,sync:""})
        function refresh(action,target) {root.actions++;root.lastAction=action||""}
      }
    }
  }
  NetworkLinksView { id: panel; width: root.width; services:svc; syncPage:root.syncPage; viewportHeight:root.height }
}
""")
    app=QGuiApplication([]); QFontDatabase.addApplicationFont(str(repo/'quickshell/assets/fonts/Geist-Variable.ttf'))
    view=QQuickView();view.engine().addImportPath(str(imports));view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(str(f)))
    assert view.status()==QQuickView.Ready,[e.toString() for e in view.errors()]
    view.show();QTest.qWait(170);root=view.rootObject()
    def walk(item):
        yield item
        for child in item.childItems():
            yield from walk(child)
    def button(text):
        found=[item for item in walk(root) if item.isVisible() and item.property('text')==text and item.metaObject().indexOfSignal('clicked()')>=0]
        assert len(found)==1, (text,len(found))
        return found[0]
    def click(text,action):
        target=button(text);assert target.isEnabled()
        before=root.property('actions');pos=target.mapToScene(QPointF(target.width()/2,target.height()/2)).toPoint()
        QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,pos);QTest.qWait(90)
        assert root.property('actions')==before+1 and root.property('lastAction')==action
    for width in (320,385,500):
        view.resize(width,394)
        for light in (False,True):
            root.setProperty('light',light);root.setProperty('tailState',{'ok':False,'reason':'daemon-stopped','canStart':True});root.setProperty('errorReason','');QTest.qWait(100)
            click('Start service','start-service')
            root.setProperty('busy',True);QTest.qWait(90);assert not button('Start service').isEnabled()
            root.setProperty('busy',False)
            root.setProperty('tailState',{'ok':True,'state':'Running','ip':'100.64.0.1','peers':[], 'canGrant':True})
            root.setProperty('errorReason','needs-operator');QTest.qWait(100)
            assert button('Disconnect').isEnabled() is False
            click('Allow management','grant-operator')
            if width==385 and not light and len(sys.argv)>1:
                assert view.grabWindow().save(sys.argv[1])
            root.setProperty('errorReason','');root.setProperty('tailState',{'ok':True,'state':'Stopped','peers':[]});QTest.qWait(100);click('Connect','up')
            root.setProperty('tailState',{'ok':True,'state':'NeedsLogin','peers':[]});QTest.qWait(100);click('Sign in','up')
            root.setProperty('tailState',{'ok':False,'reason':'invalid-status'});QTest.qWait(100);click('Check again','')
    root.setProperty('syncPage',True);QTest.qWait(100)
    assert not any(i.isVisible() and i.property('text')=='Check again' for i in walk(root))
    print("PASS: real panel, six width/theme combinations, start/auth/connect/login/check actions and busy/sync isolation")
