import os, tempfile, pathlib, sys
for k in ('DISPLAY','WAYLAND_DISPLAY','HYPRLAND_INSTANCE_SIGNATURE','SWAYSOCK'):
    os.environ.pop(k,None)
os.environ.update(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',QML_DISABLE_DISK_CACHE='1')
from PySide6.QtCore import QUrl, QObject
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
repo=pathlib.Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as tmp:
    stage=pathlib.Path(tmp); imports=stage/'imports'; imports.mkdir(); (imports/'qs').symlink_to(repo/'quickshell')
    for module, types in {
        '': {'PopupWindow': 'import QtQuick\nItem {property bool grabFocus; property color color; property QtObject mask; property var screen:null; readonly property TestAnchor anchor: TestAnchor {} }',
             'TestAnchor':'import QtQuick\nQtObject { property Item item; property rect rect; property int edges; property int gravity; property int adjustment }',
             'Region':'import QtQml\nQtObject {}',
             'Edges':'import QtQml\nQtObject { enum Direction { Top=1, Bottom=2, Left=4, Right=8 } }',
             'PopupAdjustment':'import QtQml\nQtObject { enum Mode { SlideX=1, SlideY=2 } }'},
        'Hyprland': {'singleton Hyprland': 'pragma Singleton\nimport QtQml\nQtObject { readonly property string requestSocketPath: "" }'},
        'Io': {'Process': 'import QtQml\nQtObject { property var command; property bool stdinEnabled; property bool running; property QtObject stdout; signal started(); signal exited(int code, int status); function write(s) {} }',
               'Socket': 'import QtQml\nQtObject { property string path; property bool connected; property QtObject parser; signal connectionStateChanged(); signal error(); function write(s) {} function flush() {} }',
               'SplitParser': 'import QtQml\nQtObject {property string splitMarker; signal read(string data)}'}
    }.items():
        loc=imports/'Quickshell'/module; loc.mkdir(parents=True,exist_ok=True)
        lines=['module Quickshell'+('.'+module if module else '')]
        for kind, body in types.items():
            name=kind.split()[-1]+'.qml'; lines.append(kind+' 1.0 '+name); (loc/name).write_text(body)
        (loc/'qmldir').write_text('\n'.join(lines)+'\n')
    f=stage/'Fixture.qml'
    f.write_text('''
import QtQuick
import qs.features.settings
import qs.shell
Item {
    id: root
    width: 800; height: 900
    property int reloads: 0
    property int manages: 0
    QtObject {
        id: svc
        function text(s) { return s }
        property var settings: QtObject { function openField(a,b) {} }
        property var spotlight: ({catalog:[]})
        property var networkSettings: QtObject {
            property var links: QtObject {
                property bool writable: true
                property bool saving: false
                property bool saveFailed: false
                property var routes: ({ok:true, experimental:true, tailscaleReady:false, tailscaleSetup:{reason:"tailscale-service"}, rules:{}, profiles:{uk:{name:"Ukr",kind:"tailscale",target:"100.64.0.2"}}})
                function load() {root.reloads++}
            }
        }
        property var filePicker: null
    }
    SettingsAppRoutes {
        id: settings
        objectName: "settings"
        width: 440
        services: svc
    }
    SpotlightLaunchMenu {
        objectName: "menu"
        x: 450; width: 330; height: implicitHeight
        services: svc
        appTitle: "Chromium"
        rows: [{id:"uk", name:"Ukr", kind:"tailscale", label:"Tailscale exit node", ready:false, reason:"tailscale-service", detail:"The separate Tailscale service is not running."}]
        onManage: root.manages++
    }
}
''')
    app=QGuiApplication([]); view=QQuickView(); view.engine().addImportPath(str(imports)); view.setSource(QUrl.fromLocalFile(str(f)))
    assert view.status()==QQuickView.Ready, [err.toString() for err in view.errors()]
    view.show(); QTest.qWait(250)
    root=view.rootObject()
    def walk(item):
        yield item
        for child in item.childItems():
            yield from walk(child)
    elems=list(walk(root))
    texts=[(it.property('text'),it) for it in elems if it.metaObject().indexOfProperty('text')>=0]
    for expected in ('Set up isolated Tailscale','Check again','The separate Tailscale service is not running.'):
        assert any(t==expected for t,_ in texts), expected
    from PySide6.QtCore import Qt
    for expected, prop in [('Set up isolated Tailscale','manages'),('Check again','reloads')]:
        it=next(it for t,it in texts if t==expected and it.metaObject().indexOfSignal('clicked()')>=0)
        before=root.property(prop)
        assert it.isVisible() and it.width()>0 and it.height()>0
        QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,it.mapToScene(it.boundingRect().center()).toPoint()); QTest.qWait(100)
        assert root.property(prop)==before+1,(expected,root.property(prop),before)
    if len(sys.argv)>1:
        assert view.grabWindow().save(sys.argv[1])
    print('PASS: production menu/settings components, diagnostic visible, setup and refresh button actions')
