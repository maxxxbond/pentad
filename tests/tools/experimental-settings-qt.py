"""Actual QML pointer and geometry checks using disposable mock services."""
import sys
from pathlib import Path
from PySide6.QtCore import QPointF, Qt, QUrl
from PySide6.QtGui import QFontDatabase, QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

repo = Path(__file__).resolve().parents[2]
out = Path(sys.argv[1]).resolve()
out.mkdir(parents=True, exist_ok=True)
imports = out / 'imports'
imports.mkdir(exist_ok=True)
if not (imports / 'qs').exists():
    (imports / 'qs').symlink_to(repo / 'quickshell', target_is_directory=True)
# No compositor IPC: real ComboBox, inert cursor sampler transport.
io = imports / 'Quickshell/Io'
io.mkdir(parents=True, exist_ok=True)
(io/'qmldir').write_text('module Quickshell.Io\nSplitParser 1.0 SplitParser.qml\nSocket 1.0 Socket.qml\n')
(io/'SplitParser.qml').write_text('import QtQuick\nQtObject {property string splitMarker; signal read(string line)}')
(io/'Socket.qml').write_text('import QtQuick\nQtObject {property string path; property bool connected:false; property var parser; signal connectionStateChanged; signal error; function write(s){} function flush(){}}')
hy = imports / 'Quickshell/Hyprland'
hy.mkdir(parents=True, exist_ok=True)
(hy/'qmldir').write_text('module Quickshell.Hyprland\nsingleton Hyprland 1.0 Hyprland.qml\n')
(hy/'Hyprland.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {readonly property string requestSocketPath: ""}')
app = QGuiApplication([])
assert QFontDatabase.addApplicationFont(str(repo / 'quickshell/assets/fonts/Geist-Variable.ttf')) >= 0
view = QQuickView()
view.engine().addImportPath(str(imports))
view.setResizeMode(QQuickView.SizeRootObjectToView)
view.setSource(QUrl.fromLocalFile(str(repo / 'quickshell/tests/experimental-settings-proof.qml')))
assert view.status() == QQuickView.Ready, [err.toString() for err in view.errors()]
view.show()
root = view.rootObject()

def wait():
    QTest.qWait(170)

def walk(item):
    yield item
    for child in item.childItems():
        yield from walk(child)

def find(name):
    items = [item for item in walk(root) if item.objectName() == name and item.isVisible()]
    assert len(items) == 1, (name, len(items))
    return items[0]

def click(name, enabled=True):
    obj = find(name)
    assert obj.isEnabled() == enabled, (name, obj.isEnabled())
    point = obj.mapToScene(QPointF(obj.width()/2, obj.height()/2)).toPoint()
    assert 0 < point.x() < view.width() and 0 < point.y() < view.height(), (name, point)
    QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, point)
    wait()

def shot(name):
    assert view.grabWindow().save(str(out / f'{view.width()}-{root.property("appearance")}-{name}.png'))

for width in (320, 500, 900):
    for theme in ('dark', 'light'):
        view.resize(width, 1200)
        for key,value in {'appearance':theme,'phase':'failed','reason':'no-cmake','plan':{'packages':['cmake'],'canInstall':True,'reason':'missing-tools'},'resolving':False,'safeMode':False,'hasProfiles':False,'actions':0}.items():
            root.setProperty(key,value)
        wait()
        button = find('settings-drag-motion-retry')
        assert button.property('text') == 'Install & retry', (button.property('text'), root.property('plan'), find('settings-panel-drag-motion').property('plan'))
        assert button.isEnabled()
        assert root.property('actions') == 0
        shot('empty-dependency')
        click('settings-drag-motion-retry')
        assert root.property('actions') == 1
        assert button.property('pending') and not button.isEnabled()
        shot('installing')
        root.setProperty('resolving', False)
        root.setProperty('plan', {'packages':['cmake'],'canInstall':False,'reason':'no-pkexec'})
        wait()
        assert button.property('text') == 'Try again' and button.isEnabled()
        shot('unavailable')
        root.setProperty('safeMode', True)
        wait()
        click('settings-drag-motion-retry', False)
        assert root.property('actions') == 1
        root.setProperty('safeMode', False)
        wait()
        click('settings-drag-motion-retry')
        assert root.property('actions') == 2 and root.property('phase') == 'working'
        assert find('settings-drag-motion-progress').isVisible()
        shot('building')
        root.setProperty('phase','on')
        wait()
        assert not button.isVisible()
        root.setProperty('hasProfiles', True)
        wait()
        for name in ('proxy','vm'):
            row = find('launch-profile-row-' + name)
            assert row.width() > 0
            assert len([item for item in walk(row) if item.objectName() == 'launch-profile-edit-' + name and item.isVisible()]) == 1
        shot('populated')
        click('launch-profile-add')
        assert find('launch-profile-name').isVisible()
        assert not find('launch-profile-save').isEnabled()
        shot('editor')
        # cancel and ensure no unintended changes
        cancel = [item for item in walk(root) if item.property('text') == 'Cancel' and item.isVisible() and item.isEnabled() and item.property('controlHeight') is not None]
        assert len(cancel) == 1
        point = cancel[0].mapToScene(QPointF(cancel[0].width()/2, cancel[0].height()/2)).toPoint()
        QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, point)
        wait()
        assert root.property('actions') == 2
print('6 responsive theme combinations and install/error/editor transitions passed')
