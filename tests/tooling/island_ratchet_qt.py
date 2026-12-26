#!/usr/bin/env python3
"""Exercise the actual island control with pointer/keyboard events. No shell, sound or hardware.
PYTHONPATH=<PySide6> python3 tests/tooling/island_ratchet_qt.py [--screenshots /path]
Screenshots: native Qt Quick scene with real Pentad tabs/controls. The outer host and session data
are fixtures; they never play audio. Use a graphical Qt backend for full theme effects.
"""
import argparse
import os
import tempfile
from pathlib import Path
os.environ.setdefault("QT_QPA_PLATFORM","offscreen")
os.environ.setdefault("QT_QUICK_BACKEND","software")
from PySide6.QtCore import QEvent, QObject, QPoint, Qt, QUrl, QtMsgType, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickItem, QQuickView
from PySide6.QtTest import QTest

ROOT = Path(__file__).resolve().parents[2]
FIX = ROOT / "tests/fixtures/island-ratchet/island.qml"
LEFT, NONE = Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier

def run(import_dir, photos=None):
    v=QQuickView()
    v.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
    v.engine().addImportPath(str(import_dir))
    v.setSource(QUrl.fromLocalFile(str(FIX)))
    assert not v.errors(), [e.toString() for e in v.errors()]
    v.show(); QTest.qWait(120)
    scene=v.rootObject()
    tile=scene.findChild(QQuickItem,"center-process-band")
    band=tile.findChild(QQuickItem,"center-focus-band")
    knob=band.findChild(QQuickItem,"center-focus-knob")
    sheet=scene.findChild(QQuickItem,"sheet-fixture")
    calls=[]
    band.teethCrossed.connect(calls.append)
    def prop(obj,key): return obj.property(key)
    def val(key): return prop(scene,key)
    def dial(key): return prop(band,key)
    def time(): return tile.property("shownTime")
    def point(item,x,y): return item.mapToScene(QPoint(round(x),round(y))).toPoint()
    def knob_pos(): return point(band, dial('center'),band.height()/2)
    def click(item): QTest.mouseClick(v,LEFT,NONE,point(item,item.width()/2,item.height()/2)); QTest.qWait(12)
    def shot(name):
        if photos:
            im=v.grabWindow(); assert not im.isNull() and im.save(str(photos/(name+'.png')))
    def press():
        pt=knob_pos(); QTest.mousePress(v,LEFT,NONE,pt); assert dial('held'); return pt
    def move(pt,tooth,delay=0):
        dest=pt+QPoint(round(tooth*dial("travel")/18),0)
        QTest.mouseMove(v,dest)
        if delay: QTest.qWait(delay)
        return dest
    def key(k): QTest.keyClick(v,k); QTest.qWait(8)
    def reset():
        scene.clear(); QTest.qWait(15); band.land()
    def edit(key,value):
        assert scene.setProperty(key,value); QTest.qWait(10)
    def release(pt):
        QTest.mouseRelease(v,LEFT,NONE,pt); QTest.qWait(10)
    assert dial('interactive') and not dial('moving') and time()=='25 min'
    shot('01-focus-rest')
    pt=press()
    # Rest, then eleven distinct 5-minute teeth including the first; no duplicates at rest.
    for i in range(1,12):
        dst=move(pt,i,55)
        assert dial('chosen')==i*5 and val('clicks')==i,(i,dial('chosen'),val('clicks'))
    QTest.qWait(210); shot('02-focus-55-pulled')
    assert time()=='55 min' and dial('direction')==1 and dial('tension')>0.56
    assert sum(calls)==11 and all(c==1 for c in calls)
    move(pt,11,65); assert val('clicks')==11
    release(dst); QTest.qWait(500)
    assert val('focusInitial')==55 and val('focusStarts')==1 and not val('timerStarts')
    assert time()=='55:00' and abs(dial('tension'))<0.003
    scene.setFocusLeft(2436); QTest.qWait(600)
    assert time()=='40:36' and abs(dial('position')-2436/5400)<0.001 and val('clicks')==11
    shot('03-focus-countdown')
    scene.setFocusLeft(2435); before=dial('position'); QTest.qWait(85)
    assert dial('targetShare')<dial('position')<before
    click(knob); assert val('focusStops')==1 and time()=='25 min'
    reset()
    # Reverse, cross the same teeth again, then retreat to rest and release: do not start a default.
    n=sum(calls); pt=press(); move(pt,6,55); move(pt,2,65)
    assert dial('direction')==-1 and dial('chosen')==10
    move(pt,0); assert dial('chosen')==0
    release(pt); assert val('focusStarts')==1 and sum(calls)-n==12
    reset()
    # Fast input: all logical detents counted at once but at most one audible beat now + two
    # pending. Key and cancel are silent, and queued beats never outlive a gesture.
    a=val('clicks'); n=sum(calls); pt=press(); dst=move(pt,18)
    assert sum(calls)-n==18 and val('clicks')-a==1 and dial('pendingClicks')<=2
    key(Qt.Key.Key_Escape); release(dst); QTest.qWait(150)
    assert val('focusStarts')==1 and val('clicks')-a==1
    # Press on the bare teeth is not a start; ordinary small tap on the thumb uses the configured default.
    reset(); QTest.mouseClick(v,LEFT,NONE,point(band,band.width()-24,band.height()/2))
    assert val('focusStarts')==1
    click(knob); assert val('focusInitial')==25 and val('focusStarts')==2
    reset()
    # An external scene or phase change while grabbed must not start/stop either new owner.
    pt=press(); dst=move(pt,8); edit('mode','timer'); release(dst)
    assert val('focusStarts')==2 and val('timerStarts')==0 and time()=='01:15'
    edit('mode','focus'); reset()
    pt=press(); dst=move(pt,7); edit('focusDefault',50); release(dst)
    assert val('focusStarts')==2 and time()=='50 min'
    reset(); pt=press(); dst=move(pt,8); v.hide(); QTest.qWait(20)
    assert not dial('held') and not dial('moving') and not dial('pendingClicks')
    release(dst); v.show(); QTest.qWait(50); assert val('focusStarts')==2
    # Actual timer proxy never rounds 75 s to "1 min", and owns its distinct pause, resume & stop.
    edit('mode','timer'); reset(); click(knob); assert val('timerInitial')==75 and time()=='01:15'
    click(knob); assert val('timerPauses')==1 and val('timerStatus')=='paused' and not dial('moving')
    a=val('clicks'); click(knob); assert val('timerResumes')==1 and val('timerStatus')=='running'
    click(tile.findChild(QQuickItem,'center-focus-stop')); assert val('timerResets')==1 and val('timerStatus')=='idle'
    assert val('clicks')==a and val('focusStarts')==2
    reset(); band.forceActiveFocus(); key(Qt.Key.Key_Right); assert time()=='5 min'
    key(Qt.Key.Key_End); assert time()=='90 min'; key(Qt.Key.Key_Left); assert time()=='85 min'
    key(Qt.Key.Key_Return); assert val('timerInitial')==85*60 and val('timerStarts')==2
    QTest.qWait(450); shot('04-timer-running'); band.forceActiveFocus(); key(Qt.Key.Key_Space); assert val('timerStatus')=='paused'
    shot('05-timer-paused'); assert val('clicks')==a
    reset(); band.forceActiveFocus(); key(Qt.Key.Key_Home); key(Qt.Key.Key_Escape); assert time()=='01:15'
    # Sound veto and reduced motion are substantive: all values still change, no queued/player activity.
    edit('allowSound',False); pt=press(); dst=move(pt,9,65); release(dst)
    assert val('timerInitial')==45*60 and val('clicks')==a
    reset(); edit('allowSound',True); scene.setTheme(True); QTest.qWait(50)
    pt=press(); dst=move(pt,5,55)
    assert dial('reduced') and not dial('moving') and dial('tension')==0 and dial('position')==5/18
    release(dst); assert val('timerInitial')==1500 and val('clicks')==a
    # Running seconds below five minutes and >90-minute defaults both move (no pinned first/last tooth).
    reset(); edit('timerDefault',7200); click(knob); edit('timerLeft',7199)
    assert abs(dial('position')-7199/7200)<1e-8
    edit('timerLeft',59); assert time()=='00:59' and 0<dial('position')<0.01
    reset(); edit('mode','focus'); scene.setTheme(False)
    edit('safe',True); assert not dial('interactive')
    click(knob); b=val('focusStarts'); assert b==2
    edit('safe',False)
    # The sheet still activates from the card or thumb once only, never twice via a parent TapHandler.
    edit('sheet',True); QTest.qWait(80)
    sk=sheet.findChild(QQuickItem,'center-focus-knob')
    click(sk); assert val('focusStarts')==b+1 and val('focusStops')==1
    click(sk); assert val('focusStops')==2
    QTest.mouseClick(v,LEFT,NONE,point(sheet,52,21)); QTest.qWait(20); assert val('focusStarts')==b+2
    edit('sheet',False); reset()
    v.resize(230,194); QTest.qWait(40)
    assert knob.x()>=0 and knob.x()+knob.width()<=band.width()
    shot('06-narrow')
    # Width includes the same outer margins and card padding as the island. Exercise every
    # detent by integer-position mouse events, then repeat every value through keyboard.
    # No default start on a scroll-like or withdrawn drag, but retain tap with 1 px of jitter.
    scene.setTheme(True); edit('allowSound',False)
    quiet=val('clicks')
    for width in (200,230,250,420):
        v.resize(width,194); QTest.qWait(20)
        for mode,starts,initial,default in (('focus','focusStarts','focusInitial',50),
                                            ('timer','timerStarts','timerInitial',7200)):
            edit('mode',mode); reset()
            scale=60 if mode=='timer' else 1
            base=val(starts); pt=press()
            dst=pt+QPoint(1,0); QTest.mouseMove(v,dst); release(dst)
            assert val(starts)==base+1 and val(initial)==default,(width,mode,'tap',val(initial))
            for i in range(1,19):
                reset(); base=val(starts); pt=press(); dst=move(pt,i)
                assert dial('chosen')==i*5 and dial('dragging'),(width,mode,dial('travel'),i,dial('chosen'))
                release(dst)
                assert val(starts)==base+1 and val(initial)==i*5*scale,(width,mode,i,val(initial))
            reset(); base=val(starts); pt=press(); move(pt,2); move(pt,0); release(pt)
            assert val(starts)==base,(width,mode,'retreat')
            pt=press(); dst=pt+QPoint(1,12); QTest.mouseMove(v,dst); release(dst)
            assert val(starts)==base,(width,mode,'vertical')
            for i in range(1,19):
                reset(); band.forceActiveFocus(); key(Qt.Key.Key_Home)
                for _ in range(i-1): key(Qt.Key.Key_Right)
                assert dial('chosen')==i*5,(width,mode,'keyboard',i,dial('chosen'))
                base=val(starts); key(Qt.Key.Key_Return)
                assert val(starts)==base+1 and val(initial)==i*5*scale,(width,mode,'keyboard',i,val(initial))
    assert val('clicks')==quiet
    print('PASS: all eighteen pointer and keyboard detents at 200/230/250/420 px for both modes; tap and cancel remain distinct.')
    v.close()
    print('PASS: pointer detents (forward/reverse/fast/cancel), original 55-min focus, exact 75-s clock, keyboard, stop/pause/resume, safe/hidden and reduced-motion states; no audio played.')

def sound_policy_stub(d):
    # Exercise production Sounds.qml; the *only* Process type available is an inert test object.
    # Neither this double nor the Quickshell singleton can call an external program.
    q=d/'Quickshell'; io=q/'Io'; io.mkdir(parents=True)
    (q/'qmldir').write_text('module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\n')
    (q/'Quickshell.qml').write_text('pragma Singleton\nimport QtQml\nQtObject { function execDetached(cmd) { throw new Error("unexpected detached command"); } }')
    (io/'qmldir').write_text('module Quickshell.Io\nProcess 1.0 Process.qml\n')
    (io/'Process.qml').write_text('import QtQml\nQtObject { property bool running: false; property var command: [] }')
    v=QQuickView();v.engine().addImportPath(str(d));v.setSource(QUrl.fromLocalFile(str(FIX.with_name('sounds.qml'))))
    assert not v.errors(),[e.toString() for e in v.errors()]
    root=v.rootObject()
    assert root.property('allowed') and root.request() is True and root.property('busy') and root.request() is False
    root.setProperty('muted',True);assert not root.property('busy') and root.request() is False
    root.setProperty('muted',False);assert root.request() is True
    root.setProperty('safe',True);assert not root.property('busy') and root.request() is False
    root.setProperty('safe',False);root.setProperty('master',False);assert root.request() is False
    # Setting groups must not really play a sample: keep the global switch off while applying all.
    root.setProperty('ratchet',False);root.setProperty('master',True);assert root.request() is False
    root.setProperty('ratchet',True);assert not root.property('busy')
    root.reduce(True);assert root.request() is False
    root.reduce(False);assert root.request() is True;root.finish()
    v.close()
    print('PASS: actual Sounds service routes at most one simulated virtual player; mute, safe, disabled and reduced states stay silent.')

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--screenshots',type=Path);args=parser.parse_args()
    app=QGuiApplication([]);warn=[]
    def message(level,context,txt):
        if level in (QtMsgType.QtWarningMsg,QtMsgType.QtCriticalMsg,QtMsgType.QtFatalMsg): warn.append(txt)
    qInstallMessageHandler(message)
    try:
        if args.screenshots:args.screenshots.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory() as tmp:
            imports=Path(tmp);(imports/'qs').symlink_to(ROOT/'quickshell',target_is_directory=True)
            run(imports,args.screenshots)
            sound_policy_stub(imports)
        assert not warn,warn
    finally:
        qInstallMessageHandler(None)
        if warn: print('Qt warnings:',*warn,sep='\n')
if __name__=='__main__':main()
