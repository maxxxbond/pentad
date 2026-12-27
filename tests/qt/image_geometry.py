"""Interactive test of the real FileToolView using QTest + the real local file-operation handler.
Run: QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software python3 tests/qt/image_geometry.py
Optional screenshot output: --proof DIR; --before REPOSITORY runs only the previous Resize page.
"""
import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault('QT_QPA_PLATFORM','offscreen')
from PIL import Image, ImageDraw
from PySide6.QtCore import QObject, QPointF, QUrl, Qt, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickItem, QQuickView
from PySide6.QtTest import QTest

SRC=Path(__file__).resolve().parents[2]
sys.path.append(str(SRC/'tools'))
from pentad_file_tool import execute
from pentad_tool_core import ToolError

class Backend(QObject):
    def __init__(self):
        super().__init__(); self.calls=[]
    @Slot(str,result=str)
    def execute(self,payload):
        request=json.loads(payload); self.calls.append(request)
        try: return json.dumps(execute(request))
        except ToolError as exc: return json.dumps({'ok':False,'reason':str(exc)})

def picture(path):
    # A geometric courtyard, drawn specifically for the test. Includes asymmetric landmarks.
    im=Image.new('RGB',(960,640)); draw=ImageDraw.Draw(im)
    for y in range(640):
        t=y/640; draw.line((0,y,960,y),fill=(int(118+82*t),int(177+32*t),int(185+20*t)))
    draw.ellipse((628,54,784,210),fill='#f8d7a2')
    draw.polygon([(0,392),(343,233),(588,428),(960,272),(960,640),(0,640)],fill='#709895')
    draw.polygon([(0,480),(396,316),(768,485),(960,406),(960,640),(0,640)],fill='#496e70')
    draw.polygon([(0,0),(118,0),(344,488),(0,629)],fill='#c77952')
    draw.polygon([(0,0),(68,0),(259,488),(0,581)],fill='#da9669')
    draw.polygon([(0,586),(384,398),(677,640),(0,640)],fill='#e8bd80')
    draw.polygon([(419,640),(617,358),(766,401),(592,640)],fill='#f4d5a1')
    for i in range(6):
        x=689+i*35; draw.polygon([(x,640),(x+50,460),(x+70,462),(x+27,640)],fill='#38575b')
    im.save(path)

def test(args,folder):
    repo=(args.before or SRC).resolve(); qml=repo/'quickshell'; imports=folder/'imports'; imports.mkdir(); (imports/'qs').symlink_to(qml)
    # No desktop state: the unrelated combo hover tracker sees no Hyprland cursor socket.
    # This fixture never overrides a UI component or its input/rendering implementation.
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
    src=folder/'Courtyard.png'; picture(src); original=src.read_bytes()
    app=QGuiApplication([]); backend=Backend(); view=QQuickView(); view.engine().addImportPath(str(imports))
    view.rootContext().setContextProperty('backend',backend)
    view.setSource(QUrl.fromLocalFile(str(Path(__file__).with_name('ImageGeometryFixture.qml'))))
    assert view.status()==QQuickView.Ready, [err.toString() for err in view.errors()]
    view.setResizeMode(QQuickView.SizeRootObjectToView); view.show()
    root=view.rootObject()
    # Find visual delegates too (ListView/Repeater owns them under a non-visual object).
    def get(name):
        def walk(it):
            if it.objectName()==name and it.isVisible(): return it
            for child in it.childItems():
                found=walk(child)
                if found is not None: return found
        item=walk(root); assert item is not None,name; return item
    def click(item,x=.5,y=.5):
        QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,item.mapToScene(QPointF(item.width()*x,item.height()*y)).toPoint()); QTest.qWait(40)
    def typein(name,digits):
        item=get(name); click(item); QTest.keyClick(view,Qt.Key_A,Qt.ControlModifier); QTest.keyClick(view,Qt.Key_Backspace)
        for digit in digits: QTest.keyClick(view,getattr(Qt,'Key_'+digit))
        QTest.qWait(30)
    def wait(n=120): QTest.qWait(n); app.processEvents()
    def opt(): return json.loads(root.optionsJSON())
    def shot(name):
        if not args.proof: return
        args.proof.mkdir(parents=True,exist_ok=True)
        assert view.grabWindow().save(str(args.proof/(name+'.png')))
    def exported():
        result=json.loads(root.resultJSON()); assert result.get('ok'),result
        return folder/result['outputs'][0]['name']
    root.add(src.as_uri(),src.name,len(original)); root.select('image.resize'); wait(300)
    if args.before:
        assert get('pentad.images-option-size').isVisible(); shot('before'); return
    typein('image-longest-side','713'); assert opt()['size']=='713' and get('pentad.images-run').isEnabled()
    shot('after-resize'); click(get('pentad.images-run')); wait(); assert Image.open(exported()).size==(713,475)
    click(get('image-resize-mode'),5/6); typein('image-resize-width','320'); typein('image-resize-height','240')
    assert opt()['mode']=='fill'; click(get('pentad.images-run')); wait(); assert Image.open(exported()).size==(320,240)
    click(get('image-resize-mode'),.5); click(get('image-resize-link')); typein('image-resize-width','300')
    assert opt()['height']=='200',opt()
    root.select('image.crop'); wait(250); ratios=get('image-crop-ratios')
    click(ratios,1.5/6); wait(); assert opt()['cropWidth']==opt()['cropHeight'],opt()
    area=get('image-crop-drag'); current=opt()
    pt=area.mapToScene(QPointF(area.width()/2,area.height()/2)).toPoint()
    QTest.mousePress(view,Qt.LeftButton,Qt.NoModifier,pt)
    target=pt+QPointF(15,0).toPoint(); QTest.mouseMove(view,target,30); QTest.mouseRelease(view,Qt.LeftButton,Qt.NoModifier,target); wait()
    assert int(opt()['x'])>int(current['x']), (current,opt())
    start=opt(); QTest.keyClick(view,Qt.Key_Left); assert int(opt()['x'])==int(start['x'])-1,opt()
    start=opt(); QTest.keyClick(view,Qt.Key_Left,Qt.ShiftModifier); assert int(opt()['cropWidth'])<int(start['cropWidth'])
    click(ratios,5.5/6); typein('image-ratio-width','5'); typein('image-ratio-height','4')
    assert abs(int(opt()['cropWidth'])/int(opt()['cropHeight'])-1.25)<.01,opt()
    click(ratios,4.5/6); typein('image-crop-output-edge','231'); wait(); shot('after-crop')
    click(get('pentad.images-run')); wait(); assert Image.open(exported()).size==(130,231)
    # Reset is non-destructive; with a free crop resize the bottom-right handle.
    click(get('image-crop-reset')); wait(); assert (opt()['cropWidth'],opt()['cropHeight'])==('960','640')
    area=get('image-crop-drag')
    start=area.mapToScene(QPointF(area.width()-2,area.height()-2)).toPoint()
    end=area.mapToScene(QPointF(area.width()*.6,area.height()*.7)).toPoint()
    QTest.mousePress(view,Qt.LeftButton,Qt.NoModifier,start); QTest.mouseMove(view,end,30); QTest.mouseRelease(view,Qt.LeftButton,Qt.NoModifier,end); wait()
    assert 540<int(opt()['cropWidth'])<610 and 420<int(opt()['cropHeight'])<470,opt()
    # A second drop/reused draft must clear a previous Fill mode for the quick 1920 action.
    root.select('image.resize'); wait(); click(get('image-resize-mode'),5/6); assert opt()['mode']=='fill'
    root.presetSize(src.as_uri(),len(original)); wait(); assert opt()['mode']=='side' and opt()['size']=='1920'
    view.resize(250,690); wait(); assert get('image-resize-presets-narrow').width() < 250
    root.select('image.crop'); wait(); assert get('image-crop-ratios-narrow').width() < 250
    assert get('pentad.images-run').isEnabled()
    assert src.read_bytes()==original
    assert len([r for r in backend.calls if r['operation']!='image.frame'])==3,backend.calls
    print('Qt FileToolView: custom edge 713 → 713×475, Fill 320×240, Fit linking, draggable/movable crop, keyboard, custom 5:4, 9:16 → 130×231, reset + handle resize, no edit-only writes. Original unchanged.')
    view.close()

if __name__=='__main__':
    args=argparse.ArgumentParser()
    args.add_argument('--proof',type=Path); args.add_argument('--before',type=Path)
    with tempfile.TemporaryDirectory() as d: test(args.parse_args(),Path(d))
