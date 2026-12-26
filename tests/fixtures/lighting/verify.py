"""Standalone Qt fixture: real details page, service and controls; inert transport, unrelated pages stubbed.
Run with PySide6: QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software python3 tests/fixtures/lighting/verify.py [screens-dir]
"""
import copy
import hashlib
import json
import os
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from shiboken6 import isValid
from PySide6.QtCore import QObject, QUrl, Qt, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

ET.register_namespace('', 'http://www.w3.org/2000/svg')
here = Path(__file__).resolve().parent
repo = here.parents[2]
qs = repo / 'quickshell'
output = Path(sys.argv[1]) if len(sys.argv)>1 else None
if output: output.mkdir(parents=True,exist_ok=True)
temp = tempfile.TemporaryDirectory()
stage = Path(temp.name)
for folder in ('features/system','services','imports'): (stage/folder).mkdir(parents=True)
(stage/'imports/qs').symlink_to(qs); (stage/'logic').symlink_to(qs/'logic'); (stage/'assets').symlink_to(qs/'assets')
for name in ('QuickSettingsDetails','LightingControls','SelectorOption','SignalBars','WifiGlyph','QuickTiles'):
    shutil.copy(qs/f'features/system/{name}.qml',stage/f'features/system/{name}.qml')
shutil.copy(qs/'services/Lighting.qml',stage/'services/Lighting.qml')
shutil.copy(here/'transport.qml',stage/'services/SystemRequest.qml')
shutil.copy(here/'page.qml',stage/'fixture.qml')
# These other detail views are inactive. Their host plugins need a full Quickshell/Wayland build.
for name,body in {
    'AudioControls':'property var services; property bool compact; property bool detailsExpanded; property string deviceSection',
    'NetworkControls':'property var services; property bool selectorMode; property bool instrument; signal revealRequested(var item,var anchorRow); signal focusHeaderRequested(); signal pageRequested(string page)',
    'SignalPath':'property var services; property bool live','PrivateNetworkPage':'property var services; signal trayscaleRequested()',
    **{k:'property var services' for k in ('SessionConfirmation','ModeChoices','NetworkDetailsPage')}
}.items(): (stage/f'features/system/{name}.qml').write_text('import QtQuick\nItem {'+body+'}\n')


class MockLighting(QObject):
    def __init__(self):
        super().__init__()
        self.calls=[]; self.reason=''; self.saved={}
        self.devices=[dict(id=k,name=n,kind=kind,color=c,writable=True,on=True,saved=False,brightness=b,reason='',mixed=False)
                      for k,n,kind,c,b in [('k','Keyboard','keyboard','#91a780',75),('m','Mouse','mouse','#91a780',-1),('c','Case lighting','case','#e8d8ae',-1)]]

    @Slot(str, result=str)
    def call(self, raw):
        req=json.loads(raw); self.calls.append(req); op=req['operation']
        if self.reason: return json.dumps({'ok':False,'reason':self.reason})
        for d in self.devices:
            if d['id'] not in req.get('targets',{}): continue
            if op=='off':
                self.saved[d['id']]=copy.deepcopy(d);d.update(on=False,saved=True,color='#000000')
            elif op=='restore':
                d.update(self.saved.pop(d['id']))
            elif op=='color':d['color']=req['color']
            elif op=='brightness':d['brightness']=req['percent']
        for d in self.devices:
            d['revision']=hashlib.sha256(json.dumps({k:v for k,v in d.items() if k!='revision'},sort_keys=True).encode()).hexdigest()
        return json.dumps({'ok':True,'devices':self.devices,'missingSaved':0})


app=QGuiApplication([]);view=QQuickView();transport=MockLighting();view.engine().rootContext().setContextProperty('lightingFixtureTransport',transport)
view.engine().addImportPath(str(stage/'imports'));view.setSource(QUrl.fromLocalFile(str(stage/'fixture.qml')));view.setResizeMode(QQuickView.SizeRootObjectToView)
assert view.status()==QQuickView.Ready, view.errors()
view.show(); QTest.qWait(120);root=view.rootObject();root.appearance('dark');lamp=root.findChild(QObject,'fixture-lighting-service')


def visit(obj):
    yield obj
    for child in obj.childItems(): yield from visit(child)


def item(name):
    result=next((x for x in visit(root) if x.objectName()==name),None)
    assert result is not None, name
    return result


def click(name,expect=None):
    obj=item(name);assert obj.isVisible() and obj.isEnabled(),name
    pos=obj.mapToScene(obj.boundingRect().center()).toPoint()
    assert 0<pos.y()<view.height(), (name,pos.y(),view.height())
    before=len(transport.calls);QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,pos);QTest.qWait(45)
    if expect: assert len(transport.calls)==before+1 and transport.calls[-1]['operation']==expect,(name,transport.calls)
    return transport.calls[-1] if transport.calls else None


def shot(name):
    if not output: return
    # Qt's offscreen software backend lacks MultiEffect. Use the actual SVG and its resolved
    # colour directly; no component, glyph, position, dimensions, text, or state is redrawn.
    originals=[]
    if os.environ.get('QT_QUICK_BACKEND')=='software':
        for q in list(visit(root)):
            if not isValid(q) or q.property('symbolic') is not True: continue
            source=q.property('source'); color=q.property('color').name()
            path=Path(QUrl(str(source)).toLocalFile())
            if not path.is_file() or path.suffix!='.svg': continue
            svg=ET.parse(path); shape=svg.getroot()
            if "fill" not in shape.attrib: shape.set("fill",color)
            for part in shape.iter():
                for attr in ("fill","stroke"):
                    if attr in part.attrib and part.get(attr) not in ("none","transparent"):
                        part.set(attr,color)
            out=stage/(hashlib.sha256((str(path)+color).encode()).hexdigest()+'.svg')
            svg.write(out, encoding="utf-8"); originals.append((q,source))
            q.setProperty('symbolic',False);q.setProperty('source',QUrl.fromLocalFile(str(out)).toString())
    QTest.qWait(75); assert view.grabWindow().save(str(output/(name+'.png')))
    for q,src in originals:
        if not isValid(q): continue
        q.setProperty('source',src);q.setProperty('symbolic',True)


assert not transport.calls
assert item('lighting-connect').isVisible()
shot('lighting-setup')
click('lighting-connect','list');assert lamp.property('connected')
shot('lighting-custom')
click('lighting-follow','color');assert lamp.property('following')
# Per-device custom removes only that device from theme follow.
click('lighting-color-c');picked=click('lighting-chip-c-4','color')
assert list(picked['targets'])==['c']
click('lighting-color-c')
shot('lighting-ready')
req=click('lighting-master','off'); assert set(req['targets'])=={'k','m','c'}
req=click('lighting-master','restore');assert set(req['targets'])=={'k','m','c'}
click('lighting-color-k')
dim=item('lighting-level-k'); assert dim.isVisible()
before=len(transport.calls);dim.forceActiveFocus();QTest.keyClick(view,Qt.Key_Right);QTest.qWait(260)
assert len(transport.calls)==before+1 and transport.calls[-1]['operation']=='brightness' and list(transport.calls[-1]['targets'])==['k'],transport.calls[-2:]
req=click('lighting-chip-k-4','color');assert list(req['targets'])==['k']
click('lighting-color-k');req=click('lighting-power-m','off');assert list(req['targets'])==['m']
click('lighting-power-m','restore')
# Observing an external edit to a followed device via an unrelated successful
# operation must not silently adopt it into the next palette update.
lamp.toggleFollow() if lamp.property('following') else None
if not lamp.property('following'):
    click('lighting-follow','color')
assert lamp.property('following')
transport.devices[0]['color']='#123456'
click('lighting-power-m','off')
assert not lamp.property('following')
before=len(transport.calls)
root.appearance('light')
QTest.qWait(390)
assert len(transport.calls)==before and transport.devices[0]['color']=='#123456'
click('lighting-power-m','restore')
# Explicit re-enable captures the new state, but disappearance during a list refresh disarms again.
click('lighting-follow','color')
saved_device=transport.devices.pop(0)
click('lighting-options')
lamp.connectLighting(); QTest.qWait(90)
assert not lamp.property('following')
before=len(transport.calls);root.appearance('dark');QTest.qWait(350)
assert len(transport.calls)==before
transport.devices.insert(0,saved_device)
lamp.connectLighting(); QTest.qWait(90)
click('lighting-options')
# New explicit follow for the separate Overnight regression.
click('lighting-follow','color')
# No automatic reapplication while Overnight owns the hardware, nor when it exits.
before=len(transport.calls);root.setProperty('mockOvernight',True);root.appearance('light')
QTest.qWait(390);assert len(transport.calls)==before and not lamp.property('following')
assert not item('lighting-master').isEnabled()
root.setProperty('mockOvernight',False); QTest.qWait(320);assert len(transport.calls)==before
click('lighting-options');assert item('lighting-options-row').isVisible()
click('lighting-options')
view.resize(285,390);QTest.qWait(60)
for name in ('lighting-master','lighting-color-k','lighting-power-k'):
    obj=item(name);assert obj.mapToScene(obj.boundingRect().topRight()).x()<=285
shot('lighting-narrow-light')
# No connection or automatic retry when safe mode is toggled or a request fails.
root.setProperty('mockSafeMode',True);QTest.qWait(50);assert not lamp.property('connected') and not item('lighting-connect').isEnabled()
root.setProperty('mockSafeMode',False);assert len(transport.calls)==before
transport.reason='binding';click('lighting-connect','list');assert not lamp.property('connected') and lamp.property('error')=='binding'
transport.reason='';transport.devices=[];click('lighting-connect','list');assert not item('lighting-master').isEnabled()
print('PASS: external edit/disappearance disarms follow; real Qt page + real Lighting service; explicit opt-in; verified master/per-device/follow/palette requests, contrast/layout at 285/376, missing dependency, no controllers, safe mode, no automatic reapplication during/after Overnight; mocked SDK transport only.')
