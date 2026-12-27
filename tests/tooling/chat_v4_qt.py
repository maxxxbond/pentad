#!/usr/bin/env python3
"""Real SidebarView Qt offscreen screenshot + interaction fixture; no real user data.
No Quickshell binary in the host: only the native popup/region/process boundary is
shimmed. QML component rendering and application UI state use production source.
"""
import argparse, os, tempfile, json, base64, sys
from pathlib import Path
os.environ.setdefault('QT_QPA_PLATFORM','offscreen')
os.environ.setdefault('QT_QUICK_BACKEND','software')
from PySide6.QtCore import QUrl, Qt, QBuffer, QByteArray, QIODevice, qInstallMessageHandler, QObject, QPoint
from PySide6.QtGui import QGuiApplication, QImage, QPainter
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
from PySide6.QtSvg import QSvgRenderer
from PySide6.QtCore import QLibraryInfo
ROOT = Path(__file__).resolve().parents[2]
FIX = ROOT/'tests/fixtures/chat-v4/sidebar.qml'
def shims(path):
    qs=path/'Quickshell'; io=qs/'Io';io.mkdir(parents=True)
    (qs/'qmldir').write_text('module Quickshell\nPopupWindow 1.0 PopupWindow.qml\nRegion 1.0 Region.qml\nsingleton Quickshell 1.0 Host.qml\nsingleton Edges 1.0 Edges.qml\nsingleton PopupAdjustment 1.0 PopupAdjustment.qml\n')
    (qs/'PopupWindow.qml').write_text("""import QtQuick
import QtQuick.Window
Window {
  property bool grabFocus:false
  property var mask
  property real implicitWidth:0
  property real implicitHeight:0
  width:Math.max(1,implicitWidth)
  height:Math.max(1,implicitHeight)
  property Anchor anchor: Anchor {}
  flags: Qt.ToolTip
}
""")
    (qs/'Anchor.qml').write_text('import QtQuick\nQtObject {property Item item;property Rect rect:Rect {};property int edges;property int gravity;property int adjustment}')
    (qs/'Rect.qml').write_text('import QtQuick\nQtObject { property real x;property real y;property real width;property real height }')
    (qs/'Region.qml').write_text('import QtQuick\nQtObject {}')
    (qs/'Host.qml').write_text("pragma Singleton\nimport QtQuick\nQtObject { function env(k){return '';} function execDetached(a){throw Error('fixture forbids external apps');} }")
    (qs/'Edges.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { enum Edge { Top=1, Bottom=2, Left=4, Right=8 } }')
    (qs/'PopupAdjustment.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {enum Adjustment {SlideX=1, SlideY=2}}')
    (io/'qmldir').write_text('module Quickshell.Io\nProcess 1.0 Process.qml\nSplitParser 1.0 SplitParser.qml\nSocket 1.0 Socket.qml\n')
    (io/'Process.qml').write_text('import QtQuick\nQtObject { property var command; property bool running:false; property bool stdinEnabled; property var stdout; signal started; signal exited(int code); function write(s){} function signal(n){running=false;}  onRunningChanged: if(running) Qt.callLater(()=>{running=false;exited(1)}) }')
    (io/'SplitParser.qml').write_text('import QtQuick\nQtObject {property string splitMarker;signal read(string line)}')
    (io/'Socket.qml').write_text('import QtQuick\nQtObject {property string path; property bool connected:false; property var parser; signal connectionStateChanged; signal error; function write(s){} function flush(){}}')
    hy=qs/'Hyprland';hy.mkdir();(hy/'qmldir').write_text('module Quickshell.Hyprland\nsingleton Hyprland 1.0 Hyprland.qml\n');(hy/'Hyprland.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {readonly property string requestSocketPath: ""}')
def walk(it):
    yield it
    for ch in it.childItems():
        yield from walk(ch)
def named(root,name):
    return next((i for i in walk(root) if i.objectName()==name and i.isVisible()),None)
def find(root,name):
    it=named(root,name)
    assert it is not None, (name,[i.objectName() for i in walk(root) if i.isVisible() and i.objectName()])
    return it
def click(v,it,key=None):
    if key:
        it.forceActiveFocus(Qt.FocusReason.TabFocusReason)
        QTest.keyClick(v,key)
    else:
        pos=it.mapToScene(it.boundingRect().center()).toPoint()
        assert 0<=pos.x()<v.width() and 0<=pos.y()<v.height(),(it.objectName(),pos)
        QTest.mouseClick(v,Qt.MouseButton.LeftButton,Qt.KeyboardModifier.NoModifier,pos)
    QTest.qWait(120)
def rasterize(root, scene):
    for icon in walk(scene):
        if not icon.isVisible() or icon.property('symbolic') is not True:continue
        src=QUrl(str(icon.property('source'))).toLocalFile()
        if not src or not src.endswith('.svg'):continue
        svg=QSvgRenderer(src)
        if not svg.isValid():continue
        s=max(1,int(icon.property('pixelSize'))*2)
        buf=QImage(s,s,QImage.Format.Format_ARGB32_Premultiplied);buf.fill(Qt.GlobalColor.transparent)
        qp=QPainter(buf);svg.render(qp);qp.setCompositionMode(QPainter.CompositionMode.CompositionMode_SourceIn);qp.fillRect(buf.rect(),icon.property('color'));qp.end()
        raw=QByteArray();stream=QBuffer(raw);stream.open(QIODevice.OpenModeFlag.WriteOnly);assert buf.save(stream,'PNG')
        root.tint(icon,'data:image/png;base64,'+base64.b64encode(bytes(raw)).decode())
def shot(v,r,out,name):
    QTest.qWait(100)
    if os.environ.get('QT_QUICK_BACKEND')=='software':rasterize(r,v.contentItem())
    QTest.qWait(120)
    assert v.grabWindow().save(str(out/(name+'.png')))
    r.clearTints();QTest.qWait(80)
def main():
    p=argparse.ArgumentParser()
    p.add_argument('--source',type=Path,default=ROOT)
    p.add_argument('--screenshots',type=Path,required=True)
    p.add_argument('--candidate',action='store_true')
    args=p.parse_args()
    args.screenshots.mkdir(parents=True,exist_ok=True)
    app=QGuiApplication([]);warn=[]
    def message(level,context,txt):
        if 'file:' in txt or 'TypeError' in txt or 'ReferenceError' in txt or 'Cannot' in txt:
            warn.append(txt);print(txt,file=sys.stderr)
    qInstallMessageHandler(message)
    try:
        with tempfile.TemporaryDirectory() as d:
            imports=Path(d)/'imports';imports.mkdir();(imports/'qs').symlink_to(args.source.resolve()/'quickshell',target_is_directory=True)
            shims(imports)
            v=QQuickView();v.engine().addImportPath(str(imports));v.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
            fixture=Path(d)/'sidebar.qml'
            fixture.write_text(FIX.read_text().replace('__THREADS_MODULE__',(args.source.resolve()/'quickshell/logic/assistant-threads.mjs').as_uri()).replace('__JOURNAL_MODULE__',(args.source.resolve()/'quickshell/logic/change-journal.mjs').as_uri()).replace('__I18N_MODULE__',(args.source.resolve()/'quickshell/logic/i18n.mjs').as_uri()))
            v.setSource(QUrl.fromLocalFile(str(fixture)))
            assert v.status()==QQuickView.Status.Ready,[e.toString() for e in v.errors()]
            v.resize(374,630);v.show();QTest.qWait(600)
            r=v.rootObject()
            print('objects:',[i.objectName() for i in walk(r) if i.isVisible() and i.objectName()])
            QTest.mouseMove(v,QPoint(1,1));r.forceActiveFocus();QTest.qWait(120)
            shot(v,r,args.screenshots,'01-mixed')
            click(v,find(r,'activity-cancel'))
            assert r.property('cancelled')==1
            QTest.mouseMove(v,QPoint(1,1));r.forceActiveFocus();QTest.qWait(120)
            shot(v,r,args.screenshots,'02-after-cancel')
            # Matched narrow before/after: identical fixture state, language and viewport.
            catalog=json.loads((args.source/'quickshell/catalogs/uk.json').read_text())
            r.setProperty('catalog',catalog);r.setProperty('longNames',True)
            v.resize(250,630);QTest.qWait(120)
            shot(v,r,args.screenshots,'03-narrow')
            if args.candidate:
                job=find(r,'activity-file-job:j1')
                assert job.height() <= 80, ('narrow tool receipt wraps into too many lines',job.height())
            v.resize(374,630);r.setProperty('catalog',{});r.setProperty('longNames',False);QTest.qWait(120)
            if args.candidate:
                activity=find(r,'sidebar-activity')
                # Every category is applied to the same timeline; keyboard and pointer both work.
                click(v,find(r,'chat-filter-chat'))
                assert activity.property('category')=='chat'
                assert named(r,'activity-file-job:j1') is None
                assert named(r,'chat-session-s1') is None
                click(v,find(r,'chat-filter-settings'),Qt.Key.Key_Space)
                assert activity.property('category')=='settings'
                assert named(r,'chat-session-s1') is not None
                assert not named(r,'activity-file-job:j1')
                click(v,find(r,'chat-filter-tools'))
                assert activity.property('category')=='tools'
                assert named(r,'activity-file-job:j1') is not None
                assert named(r,'chat-session-s1') is None
                click(v,find(r,'chat-filter-all'),Qt.Key.Key_Return)
                assert activity.property('category')=='all'
                # Query uses separate field and keeps composer draft untouched.
                composer=find(r,'sidebar-tool-search')
                click(v,find(r,'chat-find'),Qt.Key.Key_Return)
                field=find(r,'chat-find-field')
                assert field.hasActiveFocus()
                for ch in 'opaque': QTest.keyClick(v,getattr(Qt.Key,'Key_'+ch.upper()))
                QTest.qWait(100)
                assert activity.property('query')=='opaque'
                assert named(r,'chat-session-s1') is None
                assert named(r,'activity-thread-bar') is not None
                QTest.keyClick(v,Qt.Key.Key_Escape);QTest.qWait(100)
                assert activity.property('query')==''
                assert not composer.property('text')
                assert named(r,'chat-session-s1')
                # A successful setting buried among >4 newer receipts and a failed tool
                # in that same real thread must not share category/status/search eligibility.
                r.setProperty('mixedReceipts',True);QTest.qWait(120)
                click(v,find(r,'chat-filter-settings'))
                click(v,find(r,'chat-find'))
                field=find(r,'chat-find-field')
                def set_status(label, key):
                    click(v,find(r,'sidebar-journal-filter'))
                    item=next((it for it in walk(v.contentItem()) if it.isVisible()
                               and it.property('checkable') is True
                               and str(it.property('text')).startswith(label)),None)
                    assert item is not None, ('missing real status menu row',label)
                    click(v,item)
                    assert activity.property('filter')==key
                def visible_cards():
                    th=named(r,'activity-thread-bar')
                    return [] if th is None else [it.property('cardId') for it in walk(th)
                        if it.isVisible() and it.objectName()=='activity-thread-action']
                def query(words):
                    find(r,'chat-find-field').forceActiveFocus()
                    QTest.keyClick(v,Qt.Key.Key_A,Qt.KeyboardModifier.ControlModifier)
                    QTest.keyClick(v,Qt.Key.Key_Backspace)
                    for char in words.lower():
                        key=Qt.Key.Key_Space if char==' ' else Qt.Key.Key_Minus if char=='-' else getattr(Qt.Key,'Key_'+char.upper())
                        QTest.keyClick(v,key,Qt.KeyboardModifier.ShiftModifier if char.isupper() else Qt.KeyboardModifier.NoModifier)
                    QTest.qWait(150)
                    assert activity.property('query').lower()==words.lower(), (activity.property('query'),words)
                set_status('Ready','results')
                assert 'bar-old-result' in visible_cards() and 'bar-error' not in visible_cards()
                query('Clock placement')
                assert visible_cards()==['bar-old-result']
                shot(v,r,args.screenshots,'13-find-exact-setting')
                set_status('Stopped','errors')
                assert named(r,'activity-thread-bar') is None
                assert int(activity.property('counts').toVariant()['errors'])==0
                query('Open recorder')
                assert named(r,'activity-thread-bar') is None
                click(v,find(r,'chat-filter-tools'))
                assert visible_cards()==['bar-error']
                shot(v,r,args.screenshots,'14-find-failed-tool')
                set_status('Ready','results')
                assert named(r,'activity-thread-bar') is None
                query('hidden-secret')
                assert not named(r,'activity-thread-bar')
                find(r,'chat-find-field').forceActiveFocus()
                QTest.keyClick(v,Qt.Key.Key_Escape);QTest.qWait(120)
                click(v,find(r,'chat-filter-all'))
                r.setProperty('mixedReceipts',False);QTest.qWait(120)
                assert activity.property('filter')=='all' and activity.property('query')==''
                # Group preview is read-only, cancel does not invoke undo, keyboard confirm calls exact receipt.
                group=find(r,'chat-session-s1')
                click(v,group)
                assert group.property('expanded')
                shot(v,r,args.screenshots,'04-settings-session')
                # Narrow expanded table must retain values; return to the same group before confirming.
                v.resize(250,630);QTest.qWait(120)
                shot(v,r,args.screenshots,'11-narrow-session')
                v.resize(374,630);QTest.qWait(120)
                click(v,find(r,'chat-session-preview'),Qt.Key.Key_Return)
                assert r.property('reverted')==0 and r.property('previews')==1
                shot(v,r,args.screenshots,'05-review-exact-values')
                click(v,find(r,'chat-session-cancel'))
                assert r.property('reverted')==0 and named(r,'chat-session-confirm') is None
                click(v,find(r,'chat-session-preview'))
                click(v,find(r,'chat-session-confirm'),Qt.Key.Key_Space)
                assert r.property('reverted')==1 and r.property('undoCalls')==0
                shot(v,r,args.screenshots,'06-restored')
                click(v,find(r,'chat-session-s1'),Qt.Key.Key_Return)
                collapsed=find(r,'chat-session-s1')
                assert not collapsed.property('expanded')
                assert collapsed.parentItem().height() <= collapsed.height()+6, ('session collapse left reserved blank region',collapsed.parentItem().height(),collapsed.height())
                # Branch disclosure is separate from transcript navigation.
                thread=find(r,'activity-thread-bar')
                header=find(thread,'activity-open-thread')
                if not header.property('expanded'):click(v,header)
                assert named(thread,'chat-branch-clock') is not None
                shot(v,r,args.screenshots,'07-thread-branches')
                click(v,find(thread,'activity-open-thread'),Qt.Key.Key_Return)
                assert named(thread,'chat-branch-clock') is None
                assert thread.height() <= find(thread,'activity-open-thread').height()+6, ('blank thread after collapse',thread.height())
                click(v,find(thread,'activity-open-thread'))
                assert named(thread,'chat-branch-clock') is not None
                # The icon is a separate target, with no redundant caption, at both widths.
                catalogView=next(it for it in walk(r) if it.objectName()=='sidebar-catalog' and it.property('page')=='feed')
                for width,key in [(374,None),(250,Qt.Key.Key_Return)]:
                    v.resize(width,630);QTest.qWait(120)
                    header=find(find(r,'activity-thread-bar'),'activity-open-thread')
                    icon=find(r,'chat-transcript-bar')
                    assert icon.property('accessibleName')=='Open chat'
                    assert icon.property('text')=='' and 'open-in-new' in str(icon.property('iconSource').toString())
                    assert icon.width()<=header.width()*0.2
                    shot(v,r,args.screenshots,'15-transcript-icon-'+str(width))
                    # Hovering the nested control should show its label, not a second row tooltip.
                    pos=icon.mapToScene(icon.boundingRect().center()).toPoint()
                    QTest.mouseMove(v,pos);QTest.qWait(820)
                    tips=[it.property('text') for it in walk(header) if it.property('requested') is True and it.metaObject().indexOfProperty('anchorItem') >= 0]
                    assert tips==['Open chat'],('overlapping or missing tooltip',width,tips)
                    if key is not None:
                        # The control must actually be reachable by Tab, not only forceActiveFocus().
                        QTest.mouseMove(v,QPoint(1,1))
                        header.forceActiveFocus(Qt.FocusReason.TabFocusReason)
                        QTest.keyClick(v,Qt.Key.Key_Tab);QTest.qWait(60)
                        assert v.activeFocusItem()==icon,('transcript Tab order',width,v.activeFocusItem())
                        QTest.keyClick(v,key);QTest.qWait(120)
                    else:click(v,icon)
                    assert catalogView.property('page')=='thread' and catalogView.property('threadId')=='bar'
                    assert named(r,'thread-messages') is not None
                    click(v,find(r,'thread-back'))
                    assert catalogView.property('page')=='feed'
                    assert find(find(r,'activity-thread-bar'),'activity-open-thread').property('expanded'), 'icon toggled its parent disclosure'
                v.resize(374,630);QTest.qWait(120)
                # Attachment menu should not contain tools; tools launch their own palette.
                click(v,find(r,'sidebar-start-attach'))
                QTest.qWait(120)
                palette=r.findChild(QObject,'sidebar-feed-tools-menu')
                menu=r.findChild(QObject,'sidebar-start-attachments-menu')
                assert menu is not None and menu.property('opened')
                assert palette is not None and not palette.property('opened')
                # Only files and links; no tool choice in the attach popup.
                entries=menu.property('entries');entries=entries.toVariant() if hasattr(entries,'toVariant') else entries
                assert [e['action'] for e in entries]==['files','link']
                shot(v,r,args.screenshots,'08-attachments')
                QTest.keyClick(v,Qt.Key.Key_Escape);QTest.qWait(120)
                click(v,find(r,'sidebar-feed-tool-all'),Qt.Key.Key_Return)
                shot(v,r,args.screenshots,'09-tools')
                palette=r.findChild(QObject,'sidebar-feed-tools-menu')
                assert palette is not None and palette.property('opened')
                QTest.keyClick(v,Qt.Key.Key_Escape);QTest.qWait(120)
                assert not palette.property('opened')
                # Translate with candidate's actual catalog data.
                catalog=json.loads((args.source/'quickshell/catalogs/uk.json').read_text())
                r.setProperty('catalog',catalog);QTest.qWait(120)
                shot(v,r,args.screenshots,'10-uk')
            if args.candidate:
                v.resize(250,630);QTest.qWait(120);r.setProperty('longNames',True)
                QTest.mouseMove(v,QPoint(1,1));r.forceActiveFocus();QTest.qWait(120)
                click(v,find(r,'chat-session-s1'),Qt.Key.Key_Space)
                shot(v,r,args.screenshots,'12-narrow-restored-uk')
            if args.candidate:
                print('PASS: all/chat/settings/tools pointer+keyboard, same-card scoped lookup/status/counts, separate transcript icon mouse and keyboard, Find isolates composer, session preview/cancel/confirm, child expand/collapse, independent attach/tools, localized narrow fixture')
            v.close();QTest.qWait(60);v.deleteLater();QTest.qWait(100)
    finally:qInstallMessageHandler(None)
    print('WARNINGS:',len(warn))
    assert not warn,warn
    print('PASS: actual SidebarView mixed timeline, 374 and 250 width, cancel routed to same job')
if __name__=='__main__':main()
