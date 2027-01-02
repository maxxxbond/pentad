"""Actual Qt ActionPane component, not a Quickshell compositor or service.
Run with PySide6: QT_SCALE_FACTOR=1.25 python tests/qt/spotlight_action_pane.py [artifact-directory].
"""
import os
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'SWAYSOCK', 'I3SOCK'):
    os.environ.pop(key, None)

def run(stage):
    home = stage / 'home'
    home.mkdir(mode=0o700)
    for key in ('HOME','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME','XDG_RUNTIME_DIR'):
        os.environ[key] = str(home)
    os.environ.update(QT_QPA_PLATFORM='offscreen', QSG_RHI_BACKEND='software', QT_QUICK_BACKEND='software',
                      QML_DISABLE_DISK_CACHE='1', DBUS_SESSION_BUS_ADDRESS='unix:path='+str(stage/'inert-bus'))
    imports = stage / 'imports'
    imports.mkdir()
    (imports/'qs').symlink_to(REPO/'quickshell')
    # Identical socket-only stubs to the existing spotlight_contributions component fixture.
    types = {'Quickshell/Hyprland': {
        'singleton Hyprland': 'pragma Singleton\nimport QtQml\nQtObject { property string requestSocketPath: "" }'},
        'Quickshell/Io': {
            'Socket':'import QtQml\nQtObject { property string path; property bool connected; property var parser; signal connectionStateChanged(); signal error(); function write(x) {} function flush() {} }',
            'SplitParser':'import QtQml\nQtObject { property string splitMarker; signal read(string data) }'}}
    for module, entries in types.items():
        directory = imports/module
        directory.mkdir(parents=True)
        index = ['module '+module.replace('/','.')]
        for name, body in entries.items():
            filename = name.split()[-1]+'.qml'
            (directory/filename).write_text(body)
            index.append(f'{name} 1.0 {filename}')
        (directory/'qmldir').write_text('\n'.join(index)+'\n')

    from PySide6.QtCore import QPoint, Qt, QUrl, qInstallMessageHandler
    from PySide6.QtGui import QGuiApplication, QImage, QColor, QPainter, QPolygonF
    from PySide6.QtCore import QPointF
    from PySide6.QtQuick import QQuickView
    from PySide6.QtTest import QTest
    app = QGuiApplication([])
    messages=[]
    qInstallMessageHandler(lambda level, context, message: messages.append(message))
    view=QQuickView()
    view.engine().addImportPath(str(imports))
    view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(str(HERE/'SpotlightActionPaneFixture.qml')))
    assert view.status() == QQuickView.Ready, [err.toString() for err in view.errors()]
    view.resize(288,330)
    view.show()
    QTest.qWait(150)
    root=view.rootObject()
    # Actual image bytes are supplied by this fixture, not a local user's file.
    im=QImage(160,100,QImage.Format_RGB32);im.fill(QColor('#b9ac8e'))
    painter=QPainter(im)
    for yy,colour in ((25,'#8e9a80'),(42,'#607c72'),(64,'#3f5e56')):
        painter.setBrush(QColor(colour));painter.setPen(Qt.NoPen)
        painter.drawPolygon(QPolygonF([QPointF(0,100),QPointF(0,yy+18),QPointF(60,yy-2),QPointF(110,yy+15),QPointF(160,yy+3),QPointF(160,100)]))
    painter.end();sample=stage/'sample.jpg';assert im.save(str(sample))
    assert root.setProperty('fixtureImage',QUrl.fromLocalFile(str(sample)));QTest.qWait(120)
    def find(name,item=None):
        item=root if item is None else item
        if item.objectName()==name and item.isVisible(): return item
        for child in item.childItems():
            found=find(name,child)
            if found is not None: return found
        return None
    def point(name):
        item=find(name)
        assert item is not None,name
        pt=item.mapToScene(item.boundingRect().center())
        return QPoint(round(pt.x()),round(pt.y()))
    def key(k,mod=Qt.NoModifier):
        QTest.keyClick(view,k,mod)
        QTest.qWait(15)
    def set_(key,value):
        assert root.setProperty(key,value),key
        QTest.qWait(25)
    def snap(name):
        if len(sys.argv)>1:
            out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
            assert view.grabWindow().save(str(out/(name+'.png')))
    scale=round(view.devicePixelRatio()*100)
    for appearance in ('dark','light'):
        set_('appearance',appearance)
        for width in (288,224):
            view.resize(width,330);QTest.qWait(50)
            field=find('spotlight-action-search')
            assert field and field.property('activeFocus') and field.width()<=width, messages
            root.forceActiveFocus();field.forceActiveFocus(Qt.ShortcutFocusReason);QTest.qWait(20)
            assert field.property('visualFocus') and find('spotlight-action-focus'), 'visible keyboard focus cue'
            assert find('spotlight-action-target-image'), 'real fixture thumbnail'
            keycaps=find('spotlight-action-keycaps-copy-path');label=find('spotlight-action-label-copy-path')
            assert keycaps and label
            for direction in (Qt.LeftToRight,Qt.RightToLeft):
                app.setLayoutDirection(direction);QTest.qWait(35)
                a=keycaps.mapToScene(keycaps.boundingRect().center())
                q=label.mapToScene(label.boundingRect().center())
                assert (a.x()>q.x()) if direction==Qt.LeftToRight else (a.x()<q.x()), (direction,a,q)
            app.setLayoutDirection(Qt.LeftToRight);QTest.qWait(35)
            snap(f'ActionPane-{appearance}-{width}-{scale}')
            for k in (Qt.Key_P,Qt.Key_A,Qt.Key_T,Qt.Key_H): key(k)
            assert root.property('query')=='path'
            assert find('spotlight-menu-action-copy-path') and not find('spotlight-menu-action-primary')
            key(Qt.Key_Return);assert root.property('invoked')=='copy-path'
            set_('invoked','')
            key(Qt.Key_A,Qt.ControlModifier);key(Qt.Key_Backspace)
            assert root.property('query')==''
            key(Qt.Key_Tab);assert root.property('current')==1
            key(Qt.Key_Backtab);assert root.property('current')==0
            pos=point('spotlight-menu-action-copy-path')
            QTest.mousePress(view,Qt.LeftButton,Qt.NoModifier,pos)
            set_('epoch',root.property('epoch')+1)
            QTest.mouseRelease(view,Qt.LeftButton,Qt.NoModifier,pos);QTest.qWait(20)
            assert root.property('invoked')=='', 'stale held pointer'
            QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,pos);QTest.qWait(20)
            assert root.property('invoked')=='copy-path'
            set_('invoked','');set_('allowed',False)
            QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,pos);QTest.qWait(20)
            assert root.property('invoked')=='', 'blocked by fixture policy'
            set_('allowed',True)
            QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,point('spotlight-action-search'));QTest.qWait(20)
            for k in (Qt.Key_Z,Qt.Key_Z,Qt.Key_Z): key(k)
            assert find('spotlight-action-empty')
            key(Qt.Key_Return);assert root.property('invoked')==''
            key(Qt.Key_A,Qt.ControlModifier);key(Qt.Key_Backspace)
    fatal=[m for m in messages if any(x in m for x in ('TypeError:','ReferenceError:','Binding loop','Unable to assign','Cannot assign','non-existent property','Cannot read property'))]
    assert not fatal, fatal
    view.close()
    print(f'PASS Qt ActionPane component at DPR {scale}%: dark/light, 288/224dp, RTL/LTR keycap geometry, actual fixture image, real focus, text, Tab/Backtab, filtered Enter, pointer release/receipt, empty results; no binding errors')
    for m in messages: print('Qt log:',m)

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as temp: run(Path(temp))
