"""Pointer/receipt integration with real Spotlight controls and an inert extension service.
Run with PySide6: timeout 30 python tests/qt/spotlight_contributions.py [snapshot-directory].
No compositor, user D-Bus, processes, installed extensions or search index are involved.
"""
import os
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
# A physical desktop is never a fallback for this fixture.
for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'SWAYSOCK', 'I3SOCK'):
    os.environ.pop(key, None)


def run(stage):
    home = stage / 'home'
    home.mkdir(mode=0o700)
    for key in ('HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_RUNTIME_DIR'):
        os.environ[key] = str(home)
    os.environ.update(QT_QPA_PLATFORM='offscreen', QSG_RHI_BACKEND='software', QT_QUICK_BACKEND='software',
                      QML_DISABLE_DISK_CACHE='1', DBUS_SESSION_BUS_ADDRESS='unix:path='+str(stage/'inert-bus'))
    imports = stage / 'imports'
    imports.mkdir()
    (imports/'qs').symlink_to(REPO/'quickshell')
    # The design tokens depend on the Quickshell compositor socket type; the fixture has no socket.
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

    from PySide6.QtCore import QPoint, Qt, QUrl
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQuick import QQuickView
    from PySide6.QtTest import QTest

    app = QGuiApplication([])
    view = QQuickView()
    view.engine().addImportPath(str(imports))
    view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(str(HERE/'SpotlightContributionsFixture.qml')))
    assert view.status() == QQuickView.Ready, [err.toString() for err in view.errors()]
    view.show()
    root = view.rootObject()

    def find(name, it=None):
        it = root if it is None else it
        if it.objectName() == name and it.isVisible():
            return it
        for child in it.childItems():
            found = find(name, child)
            if found:
                return found
        return None

    def point(name):
        it = find(name)
        assert it is not None, name
        p = it.mapToScene(it.boundingRect().center())
        return QPoint(round(p.x()), round(p.y()))

    def click(name):
        QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, point(name))
        QTest.qWait(20)

    def set_(key, value):
        assert root.setProperty(key, value), key
        QTest.qWait(25)

    def snap(name):
        if len(sys.argv)>1:
            out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
            assert view.grabWindow().save(str(out/(name+'.png')))

    native = 'spotlight-contribution-launch-profiles-0'
    addon = 'spotlight-contribution-extension:example.inspector/describe-0'
    other = 'spotlight-menu-action-extension:example.notebook/note'
    for width in (720, 374):
        view.resize(width,348);QTest.qWait(80)
        assert root.property('attempts') == 0 and not find(addon) and find(native)
        set_('granted', True)
        assert bool(find(addon)) == (width==720) and find(native)
        snap(f'row-{width}')
        click('more');assert find(other)
        snap(f'menu-{width}')
        click(other)
        assert root.property('attempts')==1 and root.property('details')=='{"kind":"app"}', (root.property('attempts'),root.property('details'),root.property('menuOpen'))
        root.finish('example.notebook','note',True)
        assert root.property('status')=='Completed: Notebook' and not root.property('error')
        root.resetPage()
        click(native)
        assert root.property('profiles')==1 and root.property('attempts')==1 and root.property('launches')==0
        root.resetPage()
        if width==720:
            click(addon);assert root.property('attempts')==2 and root.property('details')=='{"kind":"app","desktopId":"org.example.Notes.desktop"}'
            for cause in ('selected','revision','safe','preview','granted'):
                pos=point(addon)
                QTest.mousePress(view,Qt.LeftButton,Qt.NoModifier,pos)
                if cause=='selected': set_(cause,1);set_(cause,0)
                elif cause=='revision': set_(cause,root.property('revision')+1)
                elif cause=='granted': set_(cause,False);set_(cause,True)
                else: set_(cause,True);assert not find(addon) and not find(native);set_(cause,False)
                QTest.mouseRelease(view,Qt.LeftButton,Qt.NoModifier,pos)
                QTest.qWait(10)
                assert root.property('attempts')==2, cause
        set_('fileMode',True)
        assert not find(native) and find(addon)
        prior=root.property('attempts')
        click(addon)
        assert root.property('attempts')==prior+1 and root.property('details')=='{"kind":"file","path":"/demo/drawing.svg"}'
        assert root.property('launches')==0
        root.finish('example.inspector','describe',False)
        assert root.property('error')=='Action failed: App Inspector' and not root.property('status')
        set_('fileMode',False);root.resetPage();root.forceActiveFocus()
        base_calls=root.property('attempts')
        QTest.keyClick(view,Qt.Key_Tab);QTest.qWait(20)
        assert root.property('menuOpen')
        QTest.keyClick(view, Qt.Key_Down)
        QTest.keyClick(view, Qt.Key_Return, Qt.ShiftModifier | Qt.ControlModifier)
        assert root.property('menuOpen') and root.property('attempts')==base_calls, 'modified Enter is not a menu confirmation'
        QTest.keyClick(view,Qt.Key_Return)
        assert root.property('attempts')==base_calls+1 and not root.property('menuOpen')
        QTest.keyClick(view,Qt.Key_Return,Qt.ControlModifier|Qt.ShiftModifier)
        assert root.property('profiles')==2 and root.property('launches')==0
        root.resetPage();set_('safe',True)
        QTest.keyClick(view,Qt.Key_Return,Qt.ControlModifier|Qt.ShiftModifier)
        assert root.property('launches')==0 and root.property('profiles')==2
        set_('safe',False)
        QTest.keyClick(view,Qt.Key_Return)
        assert root.property('launches')==1, 'ordinary Enter stays ordinary'
        set_('granted',False);set_('launches',0);set_('attempts',0);set_('profiles',0)
    view.close()
    print('PASS 720px + 374px: real pointer/buttons/overflow, explicit inputs, no default launch; stale selection, revision, safe-mode, preview, revoke/re-enable blocked.')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as temp:
        run(Path(temp))
