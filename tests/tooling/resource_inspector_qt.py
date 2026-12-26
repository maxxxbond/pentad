#!/usr/bin/env python3
"""Exercise the actual TelemetryDetails, ResourceInspector and feed QML offscreen.

Usage: python3 tests/tooling/resource_inspector_qt.py [--screenshots /path/to/dir].
Requires PySide6 (QtQuick); fixtures replace system readings, not production widgets.
Native layer popup, real Wayland and DRM attribution require separate hardware testing.
"""
import argparse
import base64
import json
import math
import os
import tempfile
import time
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")
from PySide6.QtCore import QUrl, Qt, QDateTime, QByteArray, QBuffer, QIODevice, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication, QImage, QPainter
from PySide6.QtQuick import QQuickItem, QQuickView
from PySide6.QtTest import QTest
from PySide6.QtSvg import QSvgRenderer

ROOT = Path(__file__).resolve().parents[2]
FIX = ROOT / "tests/fixtures/resource-inspector"
BASE = 1766786400000
GIB = 1024**3


def sample(i):
    # Deterministic fixture, NOT a measurement on the user's machine.
    gain = (1 - i/60) * (4*math.sin(i*1.35) + 2*math.sin(i*0.39))
    vals = [round(10 + 38.2*(i/60) + gain, 3), round(5 + 3.1*(i/60), 3),
            round(1.7 + i/60, 3), round(.4 + .4*i/60, 3)]
    apps = [('shotcut', 'Shotcut', [('melt',18432),('shotcut',18216)]),
            ('firefox', 'Firefox', [('firefox',14390)]),('qs', 'Quickshell', [('qs',2080)]),
            ('pipewire','PipeWire',[('pipewire',1213)])]
    groups, ram = [], []
    for ix,(appid,name,ps) in enumerate(apps):
        rows=[]
        for j,(exe,pid) in enumerate(ps):
            share = vals[ix] if len(ps)==1 else vals[ix]*(45.7 if j==0 else 2.5)/48.2
            row = dict(id=f'{pid}:2411',pid=pid,name=exe,cpu=share,rssBytes=int((1.2/(ix+j+1))*GIB))
            rows.append(row); ram.append(dict(row,groupId=appid,groupName=name))
        groups.append(dict(id=appid,name=name,cpu=vals[ix],processes=rows,count=len(rows),kind='scope'))
    used = sum(vals)+4
    return dict(version=1,time=BASE+1000*i,cpu=dict(status='ready',used=used,idle=100-used,unattributed=4,
                  groups=groups,attributionStatus='partial'),ram=dict(status='ready',totalBytes=32*GIB,
                  availableBytes=19*GIB,processes=ram,truncated=False),network=dict(status='ready',
                  interfaces=[dict(id='enp3s0',name='enp3s0',rxBytesPerSecond=2744,txBytesPerSecond=922)]))


def walk(it):
    yield it
    for ch in it.childItems():
        yield from walk(ch)


def find(root, name):
    return next(i for i in walk(root) if i.objectName()==name and i.isVisible())


def click(view, item, keys=False):
    if keys:
        item.forceActiveFocus(Qt.FocusReason.TabFocusReason)
        QTest.keyClick(view,Qt.Key.Key_Return if keys is True else Qt.Key.Key_Space)
    else:
        pos=item.mapToScene(item.boundingRect().center()).toPoint()
        assert 0<=pos.x()<view.width() and 0<=pos.y()<view.height(), (item.objectName(),pos)
        QTest.mouseClick(view,Qt.MouseButton.LeftButton,Qt.KeyboardModifier.NoModifier,pos)
    QTest.qWait(20)


def load(path, imports, initial=None):
    v=QQuickView()
    v.engine().addImportPath(str(imports))
    v.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
    if initial: v.setInitialProperties(initial)
    v.setSource(QUrl.fromLocalFile(str(path)))
    assert v.status()==QQuickView.Status.Ready, [err.toString() for err in v.errors()]
    return v


def feed_test(imports):
    v=load(FIX/'feed.qml',imports,dict(feedPath=(ROOT/'quickshell/shell/ResourceInspectorFeed.qml').as_uri()))
    v.resize(1000,650);v.show()
    root=v.rootObject()
    QTest.qWait(30)
    def state():
        return find(root,'resource-sampling-state').property('text')
    def assert_state(expected):
        QTest.qWait(10)
        assert state()==expected,(expected,state())
    def packet(i, delta=0):
        report=sample(i);report['time']=int(time.time()*1000)+delta
        return report
    def report(sample):
        root.report(json.dumps(sample))
    assert root.property('starts')==0
    root.setShown(True)
    assert root.property('starts')==1
    assert_state('Waiting')
    first=packet(60)
    report(first)
    assert root.count()==1
    assert_state('Live')
    assert find(root,'resource-trace-end').property('text')=='Now'
    assert find(root,'resource-cpu-total').property('text')=='63.8%'
    stamp=QDateTime.fromMSecsSinceEpoch(first['time']).toLocalTime().toString('yyyy-MM-dd hh:mm:ss')
    assert find(root,'resource-sample-time').property('text')=='Sample at '+stamp
    root.finish(1)
    assert_state('Stale')
    assert find(root,'resource-trace-end').property('text')!='Now'
    assert find(root,'resource-cpu-total').property('text')=='63.8%'
    assert find(root,'resource-sample-time').property('text')=='Sample at '+stamp
    # Late lines from a failed stream are ignored; RAM and Network cannot make
    # its retained system report appear Live by switching to another page.
    report(packet(59))
    assert root.count()==1
    root.setRoute('ram');assert_state('Stale')
    root.setRoute('network');assert_state('Stale')
    assert root.property('starts')==1
    root.setPaused(True); assert root.property('stops')==1
    assert_state('Paused')
    root.setPaused(False); assert root.property('starts')==2
    assert_state('Waiting')
    root.setRoute('cpu')
    assert find(root,'resource-trace-end').property('text')!='Now'
    report(first);assert_state('Waiting') # Duplicate / retained timestamp is not fresh.
    report(packet(58, -9000));assert_state('Stale')
    assert find(root,'resource-trace-end').property('text')!='Now'
    new=packet(59);report(new);assert_state('Live')
    # A rejected line marks prior numbers stale; a subsequent valid one recovers.
    root.report('{}');assert_state('Stale')
    report(new);assert_state('Stale')
    QTest.qWait(25);new=packet(60);report(new);assert_state('Live')
    # A duplicate packet does not renew the full eight-second watchdog.
    QTest.qWait(4100);report(new);assert_state('Live')
    QTest.qWait(4250);assert_state('Stale')
    assert 'not responding' in root.errorMessage()
    assert find(root,'resource-trace-end').property('text')!='Now'
    root.setRoute('gpu:card3')
    assert root.property('starts')==3
    assert_state('Waiting')
    gpu=dict(version=1,time=int(time.time()*1000),deviceId='card3',status='unavailable',rows=[])
    report(gpu);assert root.card()=='card3'
    assert_state('Unavailable')
    root.finish(0);assert root.errorMessage()==''
    assert_state('Unavailable')
    root.staleLineAfterSwitch('gpu:card8',json.dumps(gpu));assert root.card()==''
    other=dict(gpu,deviceId='card8',time=int(time.time()*1000))
    report(other);assert root.card()=='card8'
    assert_state('Unavailable')
    root.setPaused(True); assert root.card()=='card8'
    assert_state('Paused')
    root.setRoute('gpu:card3');assert root.card()==''
    root.setPaused(False); root.setAllowed(False)
    starts=root.property('starts')
    root.setShown(False); root.setShown(True); assert root.property('starts')==starts
    assert_state('Unavailable')
    root.setAllowed(True)
    root.setShown(False); root.setShown(True)
    assert_state('Waiting')
    root.unload();QTest.qWait(20)
    assert root.property('starts')==root.property('stops')
    v.close()


def rasterize_symbolic(root):
    # The Qt Quick software backend cannot run the production MultiEffect shader.
    # For screenshot capture only, apply its same single-color tint with QPainter
    # to the actual in-repo SVG, before capturing the window. No mock icons or
    # postprocessing of the screenshot. Pointer/keyboard tests also run without it.
    for icon in walk(root):
        if not icon.isVisible() or icon.property('symbolic') is not True: continue
        src=QUrl(str(icon.property('source'))).toLocalFile()
        if not src or not src.endswith('.svg'): continue
        svg=QSvgRenderer(src)
        if not svg.isValid(): continue
        size=max(1,int(icon.property('pixelSize'))*2)
        buf=QImage(size,size,QImage.Format.Format_ARGB32_Premultiplied);buf.fill(Qt.GlobalColor.transparent)
        qp=QPainter(buf);svg.render(qp)
        qp.setCompositionMode(QPainter.CompositionMode.CompositionMode_SourceIn)
        qp.fillRect(buf.rect(),icon.property('color'))
        qp.end()
        raw=QByteArray();stream=QBuffer(raw);stream.open(QIODevice.OpenModeFlag.WriteOnly)
        assert buf.save(stream,'PNG')
        root.tint(icon,'data:image/png;base64,'+base64.b64encode(bytes(raw)).decode())


def visual_test(imports, out):
    v=load(FIX/'inspector.qml',imports)
    v.resize(1000,650);v.show()
    r=v.rootObject(); r.theme(False)
    r.setProperty('cards',[dict(id='card3',load=.11,memory=dict(used=GIB,total=8*GIB)),
                           dict(id='card8',load=.34,memory=dict(used=3*GIB,total=12*GIB))])
    r.setProperty('reportRows',[sample(i) for i in range(61)])
    QTest.qWait(150)
    def shot(name):
        if out:
            QTest.qWait(40)
            if os.environ.get("QT_QUICK_BACKEND")=="software": rasterize_symbolic(r)
            QTest.qWait(100)
            assert v.grabWindow().save(str(out/(name+'.png')))
            r.clearTints();QTest.qWait(20)
    for name in ['cpu','gpu:card3','gpu:card8','ram','network']:
        for keys in [False,True]:
            r.showGauges();QTest.qWait(20)
            click(v,find(r,'telemetry-network-cell' if name=='network' else 'telemetry-gauge-'+name),keys)
            assert r.property('route')==name,(name,r.property('route'))
    r.showInspector('cpu');QTest.qWait(35)
    monitor=find(r,'resource-inspector');monitor.chooseGroup('shotcut')
    shot('01-process-trace-fixture')
    r.setProperty('deliveryState','failed');r.setProperty('problem','Resource sampling stopped')
    QTest.qWait(20)
    assert find(r,'resource-sampling-state').property('text')=='Stale'
    assert find(r,'resource-trace-end').property('text')!='Now'
    assert find(r,'resource-sample-time').property('text').startswith('Sample at ')
    shot('07-stale-sample-fixture')
    r.setProperty('deliveryState','sampling');r.setProperty('problem','')
    # Tab fallback keeps the same underlying delegate when a new CPU sample reorders it.
    row=find(r,'resource-legend-firefox');click(v,row,True)
    assert monitor.property('selectedGroupId')=='firefox'
    frames=[sample(i) for i in range(61)]; nxt=sample(60);nxt['time']+=1000
    nxt['cpu']['groups'][0]['cpu']-=30;nxt['cpu']['groups'][1]['cpu']+=30
    r.setProperty('reportRows',frames+[nxt]);QTest.qWait(30)
    assert row.hasActiveFocus() and row==find(r,'resource-legend-firefox')
    chart=find(r,'resource-trace');chart.forceActiveFocus(Qt.FocusReason.TabFocusReason)
    QTest.keyClick(v,Qt.Key.Key_Left);assert monitor.property('selectedTime')==BASE+60000
    QTest.keyClick(v,Qt.Key.Key_End);assert monitor.property('selectedTime')<0
    r.setProperty('reportRows',frames);monitor.chooseGroup('shotcut')
    click(v,find(r,'resource-toggle-mode'),True)
    assert monitor.property('mapMode')
    shot('02-capacity-map-fixture')
    click(v,find(r,'resource-legend-pipewire'),'space')
    assert monitor.property('selectedGroupId')=='pipewire'
    click(v,find(r,'resource-process-1213:2411'),True)
    assert monitor.property('selectedProcessId')=='1213:2411'
    click(v,find(r,'resource-toggle-pause'),'space')
    assert r.property('stopped') is True
    click(v,find(r,'resource-tab-ram')); assert r.property('route')=='ram'
    shot('03-memory-fixture')
    click(v,find(r,'resource-toggle-pause'),'space')
    click(v,find(r,'resource-tab-network'));assert r.property('route')=='network'
    shot('04-network-fixture')
    click(v,find(r,'resource-tab-gpu:card8'));assert r.property('route')=='gpu:card8'
    shot('05-gpu-fixture')
    v.resize(420,420);r.showInspector('cpu');QTest.qWait(100);shot('06-narrow-fixture')
    v.close()


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--screenshots',type=Path)
    parser.add_argument('--feed-only',action='store_true')
    args=parser.parse_args()
    if args.screenshots: args.screenshots.mkdir(parents=True,exist_ok=True)
    app=QGuiApplication([]);warnings=[]
    def on_message(level, ctx, text):
        if 'file:' in text or 'qrc:' in text or 'TypeError' in text or 'ReferenceError' in text or 'Cannot' in text:
            warnings.append(text)
    qInstallMessageHandler(on_message)
    try:
        with tempfile.TemporaryDirectory() as d:
            imports=Path(d)/'imports';imports.mkdir();(imports/'qs').symlink_to(ROOT/'quickshell',target_is_directory=True)
            feed_test(imports)
            if not args.feed_only: visual_test(imports,args.screenshots)
            assert not warnings,warnings
    finally:
        qInstallMessageHandler(None)
    print("Qt feed/UI: failures, duplicate/late packets, eight-second timeout, pause, minimize, resume, close, safe-mode and stale-device delivery passed.")
    if not args.feed_only: print("Qt UI: real five-gauge pointer/keyboard routes, trace/map, pause and resource tabs passed.")


if __name__=='__main__': main()
