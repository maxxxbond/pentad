"""Isolated Qt interaction test for the production wallpaper gallery (no shell/IPC)."""
import argparse
import os
import tempfile
from pathlib import Path

from PIL import Image
from PySide6.QtCore import QPoint, QPointF, QUrl, Qt, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication, QWheelEvent
from PySide6.QtQuick import QQuickView
from PySide6.QtQml import QQmlExpression
from PySide6.QtTest import QTest


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument('--proof', type=Path)
    args = parser.parse_args()
    if args.proof:
        args.proof.mkdir(parents=True, exist_ok=True)
    repo = Path(__file__).resolve().parents[2]
    qs = repo / 'quickshell'
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        for name in ('HOME', 'XDG_RUNTIME_DIR', 'XDG_CONFIG_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME'):
            directory = root / name
            directory.mkdir(mode=0o700)
            os.environ[name] = str(directory)
        for name in ('DISPLAY', 'WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'DBUS_SESSION_BUS_ADDRESS'):
            os.environ.pop(name, None)
        os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
        imports = root / 'imports'
        imports.mkdir()
        (imports / 'qs').symlink_to(qs)
        # The real combo box imports pointer sampling; provide inert fixture-only sockets.
        io = imports / 'Quickshell/Io'; io.mkdir(parents=True)
        (io/'qmldir').write_text('module Quickshell.Io\nSplitParser 1.0 SplitParser.qml\nSocket 1.0 Socket.qml\n')
        (io/'SplitParser.qml').write_text('import QtQuick\nQtObject {property string splitMarker; signal read(string line)}')
        (io/'Socket.qml').write_text('import QtQuick\nQtObject {property string path; property bool connected:false; property var parser; signal connectionStateChanged; signal error; function write(s){} function flush(){}}')
        hy = imports / 'Quickshell/Hyprland'; hy.mkdir()
        (hy/'qmldir').write_text('module Quickshell.Hyprland\nsingleton Hyprland 1.0 Hyprland.qml\n')
        (hy/'Hyprland.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {readonly property string requestSocketPath: ""}')
        (root / 'features').symlink_to(qs / 'features')
        (root / 'assets').symlink_to(qs / 'assets')
        (root / "logic").symlink_to(qs / "logic")
        images = root / 'wallpapers'
        images.mkdir()
        # Distinct filenames exercise virtualization independently of the decoders' image cache.
        source = sorted((qs / 'assets/wallpapers').glob('*.jpg'))
        for i in range(80):
            img = Image.open(source[i % len(source)]).resize((640, 400))
            img.save(images / f'{i:03}.jpg')
        qml = root / 'GalleryFixture.qml'
        qml.write_text('''import QtQuick
import qs.theme
import "features/settings" as Settings
Rectangle {
    id: demo
    width: 820; height: gallery.implicitHeight + 92
    color: Theme.tokens.surface
    property var paths: []
    property string selected: paths.length ? paths[0] : ""
    property int chosenCount: 0
    property int chooseCount: 0
    property int randomCount: 0
    property string hoveredPath: ""
    property alias gallery: gallery
    Text { x: 24; y: 12; text: "Wallpaper"; color: Theme.tokens.text; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textTitle }
    Settings.SettingsWallpaperGallery {
        id: gallery
        objectName: "gallery"
        x: 24; y: 42; width: demo.width-48; height: implicitHeight
        current: demo.selected
        images: demo.paths
        screens: [{value:"DP-1",label:"H27E6"},{value:"HDMI-A-1",label:"HP E243"}]
        onChosen: function(path) { demo.selected = path; demo.chosenCount++ }
        onFileRequested: demo.chooseCount++
        onRandomRequested: demo.randomCount++
        onTargetSelected: function(output) { gallery.target = output }
        onPointed: function(path) { demo.hoveredPath = path }
    }
    Rectangle { x: 24; y: gallery.y+gallery.height+12; width: demo.width-48; height: 36; radius: Metrics.radiusCard; color: Theme.tokens.surfaceRaised
        Text { anchors.verticalCenter: parent.verticalCenter; x: 16; text: "Interface color"; color: Theme.tokens.text; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textBody } }
}''')
        messages = []
        qInstallMessageHandler(lambda kind, context, message: messages.append(message))
        app = QGuiApplication([])
        view = QQuickView()
        view.engine().addImportPath(str(imports))
        view.setResizeMode(QQuickView.ResizeMode.SizeViewToRootObject)
        view.setSource(QUrl.fromLocalFile(str(qml)))
        assert view.status() == QQuickView.Status.Ready, [error.toString() for error in view.errors()]
        obj = view.rootObject()
        paths = [str(x) for x in sorted(images.glob('*.jpg'))]
        obj.setProperty('paths', paths)
        # The QQuickItem wrapper's QObject base can find QML Controls of different classes.
        from PySide6.QtCore import QObject
        gallery = obj.findChild(QObject, 'gallery')
        view.show()
        QTest.qWait(220)
        def walk(item):
            yield item
            for child in item.childItems():
                yield from walk(child)
        def named(name):
            return next((item for item in walk(obj) if item.objectName() == name), None)
        def click(name):
            item = named(name)
            assert item is not None, name
            point = item.mapToScene(QPointF(item.width()/2, item.height()/2)).toPoint()
            QTest.mouseClick(view, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point)
            QTest.qWait(150)
        def previews():
            value = gallery.property('previewPaths')
            return value.toVariant() if hasattr(value, 'toVariant') else value
        def visible_sources():
            return [thumb.property('source').toString() for thumb in walk(obj) if thumb.objectName() == 'wallpaperThumb' and thumb.property('source').toString()]
        assert not gallery.property('expanded') and not previews() and not visible_sources()
        closed_height = gallery.property('implicitHeight')
        click('wallpaperRandom')
        click('wallpaperChoose')
        assert obj.property('randomCount') == 1 and obj.property('chooseCount') == 1
        if args.proof:
            view.grabWindow().save(str(args.proof/'wallpaper-collapsed.png'))
        click('wallpaper-gallery-toggle')
        QTest.qWait(450)
        assert gallery.property('expanded') and 0 < len(previews()) <= gallery.property('columns')*2
        assert gallery.property('implicitHeight') > closed_height
        assert 0 < len(visible_sources()) <= gallery.property('columns')*2, len(visible_sources())
        assert paths[-1] not in previews()
        for _ in range(10):
            thumbs = [thumb for thumb in walk(obj) if thumb.objectName() == 'wallpaperThumb' and thumb.property('source').toString()]
            if thumbs and all(QQmlExpression(view.engine().rootContext(), thumb, 'status === 1').evaluate()[0] is True for thumb in thumbs):
                break
            QTest.qWait(100)
        else:
            raise AssertionError('Visible thumbnails did not finish decoding')
        if args.proof:
            view.grabWindow().save(str(args.proof/'wallpaper-expanded.png'))
        grid = named('wallpaper-gallery-grid')
        # A wheel gesture must load the next viewport rather than the rest of the folder.
        p = grid.mapToScene(QPointF(grid.width()/2, grid.height()/2))
        for _ in range(6):
            event = QWheelEvent(p, p, QPoint(0,0), QPoint(0,-360), Qt.MouseButton.NoButton, Qt.KeyboardModifier.NoModifier, Qt.ScrollPhase.ScrollUpdate, False)
            QGuiApplication.sendEvent(view, event)
            QTest.qWait(120)
        QTest.qWait(400)
        assert grid.property('contentY') > 0 and paths[0] not in previews(), (grid.property('contentY'), previews())
        assert len(visible_sources()) <= gallery.property('columns')*3
        # Clicking an on-screen card applies exactly the path that now occupies it.
        index = paths.index(previews()[0]); card = named(f'wallpaperCard_{index}')
        if card is None or card.mapToScene(QPointF(0,0)).y() < p.y()-grid.height()/2:
            index += gallery.property('columns'); card = named(f'wallpaperCard_{index}')
        click(f'wallpaperCard_{index}')
        assert obj.property('selected') == paths[index] and obj.property('chosenCount') == 1
        # Keyboard navigation over the viewport boundary and Escape.
        QTest.keyClick(view, Qt.Key.Key_Down); QTest.qWait(120)
        QTest.keyClick(view, Qt.Key.Key_Return); QTest.qWait(120)
        assert obj.property('selected') == paths[index + gallery.property('columns')]
        QTest.keyClick(view, Qt.Key.Key_Escape); QTest.qWait(200)
        assert not gallery.property('expanded') and not previews() and not visible_sources()
        assert gallery.property('implicitHeight') == closed_height
        assert obj.property('hoveredPath') == ''
        chosen = obj.property('selected')
        click('wallpaper-gallery-toggle')
        QTest.qWait(200)
        assert chosen in previews(), (chosen, previews())
        click('wallpaper-gallery-toggle')
        assert not previews()
        # Narrow mode and an empty folder still expose the toggle and file button.
        obj.setProperty('width', 340); obj.setProperty('paths', []); obj.setProperty('selected', '')
        QTest.qWait(150)
        click('wallpaper-gallery-toggle')
        assert named('wallpaperEmpty').property('visible') and not previews()
        click('wallpaper-gallery-toggle')
        view.close()
        problems = [m for m in messages if any(w in m for w in ('ReferenceError', 'TypeError', 'Binding loop', 'Cannot assign', 'Unable to assign'))]
        assert not problems, problems
        print('Gallery: collapsed, opening, bounded loader, wheel, pick, keyboard, Escape, narrow/empty, actions — passed')
        print('QML warnings:', messages)


if __name__ == '__main__':
    run()
