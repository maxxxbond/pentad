"""Private Qt pixel test for the production wallpaper service, desktop contents and monitor hero.
Use PySide6 (Essentials) and Pillow; --baseline accepts a checkout of the original bug.
All OS integration is stubbed. Optional --proof writes real Qt frames.
"""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image, ImageStat
from PySide6.QtCore import QObject, QPointF, QUrl, Slot, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest


def run():
    cli = argparse.ArgumentParser()
    cli.add_argument('--baseline', type=Path)
    cli.add_argument('--proof', type=Path)
    cli.add_argument('--raster', action='store_true')
    cli.add_argument('--missing-tools', action='store_true')
    cli.add_argument('--media', action='store_true', help='also play an actual GIF and MP4 (Qt Multimedia)')
    args = cli.parse_args()
    base = args.baseline or Path(__file__).resolve().parents[2]
    qs = base / 'quickshell'
    tmp = tempfile.TemporaryDirectory()
    stage = Path(tmp.name)
    if args.proof: args.proof.mkdir(parents=True, exist_ok=True)
    for name in ('HOME','XDG_RUNTIME_DIR','XDG_CONFIG_HOME','XDG_STATE_HOME','XDG_CACHE_HOME','XDG_DATA_HOME'):
        p = stage/name; p.mkdir(mode=0o700); os.environ[name] = str(p)
    # No real display, DBus, compositor or Quickshell IPC is used. A virtual X server
    # (or QT_QPA_PLATFORM=offscreen) must have been supplied by the isolated launcher.
    os.environ.pop('WAYLAND_DISPLAY',None); os.environ.pop('HYPRLAND_INSTANCE_SIGNATURE',None)
    os.environ.pop('DBUS_SESSION_BUS_ADDRESS',None)
    for f in ('service','settings','shell','imports'): (stage/f).mkdir()
    (stage/'imports'/'qs').symlink_to(qs); (stage/'logic').symlink_to(qs/'logic'); (stage/'assets').symlink_to(qs/'assets')
    (stage/'service'/'Wallpaper.qml').write_text((qs/'services'/'Wallpaper.qml').read_text())
    # Canonical relative imports and local assets are unchanged.
    (stage/'features').mkdir(); (stage/'features'/'settings').mkdir()
    (stage/'settings').rmdir(); (stage/'settings').symlink_to(stage/'features'/'settings')
    hero=(qs/'features/settings/SettingsDesktopHero.qml').read_text()
    # Relative paths are resolved lexically by QML; the loader directory is features/settings.
    (stage/'features'/'settings'/'SettingsDesktopHero.qml').write_text(hero)
    source=(qs/'shell'/'WallpaperWindow.qml').read_text().replace('import Quickshell.Wayland','')
    # Like a native PanelWindow, park the visual content without a scene graph until
    # the window is shown; the attached GraphicsInfo then changes as it is exposed.
    source=source.replace('PanelWindow {', """Item {
    property var screen
    property color color
    property QtObject mask
    default property alias windowContentData: windowContent.data
    property bool nativeAttached: true
    property Item nativeContent: Item {
        id: windowContent
        parent: window.visible && window.nativeAttached ? window : null
        width: window.width
        height: window.height
    }""", 1)
    source='\n'.join(l for l in source.splitlines() if not l.strip().startswith(('WlrLayershell.', 'exclusionMode:', 'anchors { top: true;')))
    (stage/'shell'/'WallpaperWindow.qml').write_text(source)
    for name in ('WallpaperAnimated.qml','WallpaperVideo.qml'): (stage/'shell'/name).write_text((qs/'shell'/name).read_text())
    def module(where, types):
        folder=stage/'imports'/where.replace('.','/');folder.mkdir(parents=True,exist_ok=True)
        lines=['module '+where]
        for kind, body in types.items():
            f=kind.split()[-1]+'.qml'; lines.append(kind+' 1.0 '+f); (folder/f).write_text(body)
        (folder/'qmldir').write_text('\n'.join(lines)+'\n')
    module('Quickshell', {
        'singleton Quickshell': 'pragma Singleton\nimport QtQml\nQtObject {property var screens: [{name:"DP-1",width:1920,height:1080}, {name:"HDMI-A-1",width:1080,height:1920}]; function env(n) {return bridge.env(n)} }',
        'Region': 'import QtQml\nQtObject {}',
        'ColorQuantizer': 'import QtQml\nQtObject {property url source;property int depth;property int rescaleSize;property var colors: []}'
    })
    module('Quickshell.Io', {
        'StdioCollector':'import QtQml\nQtObject {property string text:""}',
        'Process':'''import QtQml
QtObject { property var command: []; property bool running: false
property QtObject stdout;property QtObject stderr; signal exited(int code,int status)
onRunningChanged: if (running) Qt.callLater(function() {
    const r=JSON.parse(bridge.exec(JSON.stringify(command)));
    if (stderr) stderr.text=r.err; running=false; exited(r.code,0);
}) }'''
    })
    fixture=(Path(__file__).with_name('WallpaperToneFixture.qml')).read_text().replace('import "settings"','import "features/settings"')
    (stage/'Fixture.qml').write_text(fixture)
    still=qs/'assets/wallpapers/emerald.jpg'; initial=hashlib.sha256(still.read_bytes()).digest()
    saved=None; calls=[]
    class Bridge(QObject):
        @Slot(str,result=str)
        def env(self,key): return os.environ.get(key,'')
        @Slot(result=str)
        def helper(self): return str(base/'tools'/'pentad_recolor_wallpaper.py')
        @Slot(str,result=str)
        def startingDocs(self,defaults):
            if saved: return saved
            doc=json.loads(defaults);doc['theme'].update(palette='own',accent='#1C2859',ownAccent='#1C2859',reducedMotion=True)
            doc['wallpaper'].update(tint='theme',path=str(still),transition='none')
            return json.dumps(doc)
        @Slot(str,result=str)
        def exec(self,encoded):
            cmd=json.loads(encoded);calls.append(cmd)
            assert cmd[0] in ('sh','find') and str(stage/'XDG_CACHE_HOME') in json.dumps(cmd),cmd
            if (args.baseline or args.missing_tools) and 'python3 -I' in json.dumps(cmd):
                return json.dumps({'code':127,'err':'missing image helper (fixture)'})
            result=subprocess.run(cmd,capture_output=True,timeout=20)
            return json.dumps({'code':result.returncode,'err':result.stderr.decode()})
    app=QGuiApplication([]);backend=Bridge()
    warnings=[]
    def handler(_,ctx,msg):
        if not (msg in ('Failed to enable VK_KHR_display extension', '"No HW decoder found"') or msg.startswith(('qt.multimedia.', 'Using FFmpeg', 'Using Qt multimedia', 'No HW', 'No device', 'PulseAudioService:', 'Failed to connect to the X11', 'No audio device', 'Cannot load libcuda')) or 'AVHW' in msg): warnings.append(msg)
    qInstallMessageHandler(handler)
    def create():
        view=QQuickView();view.engine().addImportPath(str(stage/'imports'));view.rootContext().setContextProperty('bridge',backend)
        view.setSource(QUrl.fromLocalFile(str(stage/'Fixture.qml')))
        assert view.status()==QQuickView.Ready, ([e.toString() for e in view.errors()],warnings)
        view.show();QTest.qWait(900);return view
    view=create();root=view.rootObject()
    def shot(name):
        img=view.grabWindow();out=stage/(name+'.png');assert img.save(str(out))
        if args.proof: shutil.copyfile(out,args.proof/(name+'.png'))
        return Image.open(out).convert('RGB')
    def avg(im,box): return tuple(round(v,1) for v in ImageStat.Stat(im.crop(box)).mean)
    # At common logical size: central portion of each monitor, and desktop wallpaper.
    # Derive the monitor geometry from actual Qt items rather than fixed screenshot pixels.
    def items(obj):
        yield obj
        for c in obj.childItems(): yield from items(c)
    def patches(im):
        boxes=[]
        for item in items(root):
            if item.objectName().startswith('desktop-hero-image-') or (args.baseline and 'QQuickImage' in item.metaObject().className() and item.width()>28 and 20<item.height()<140):
                pt=item.mapToScene(QPointF(0,0)); x,y=pt.x(),pt.y()
                boxes.append((int(x+item.width()*.22),int(y+item.height()*.22),int(x+item.width()*.67),int(y+item.height()*.62)))
        assert len(boxes)==2,boxes
        return [avg(im,b) for b in boxes]+[avg(im,(220,258,560,436))]
    def inspect(name,hue):
        limit=time.monotonic()+9
        while True:
            QTest.qWait(100)
            im=shot(name); vals=patches(im)
            # A flat blue bezel is not a tinted photograph.
            shows_image=all(max(ch)-min(ch)>7 for ch in vals)
            ok=all((g>r+2 and g>b+2) if hue=='green' else
                   (b>g+3 and b>r+3) if hue=='blue' else (r>g+3 and r>b+3) for r,g,b in vals)
            if ok and shows_image: break
            if time.monotonic()>limit:
                raise AssertionError((name,vals,root.frontPath(),warnings,calls[-4:]))
        print(name, vals,flush=True)
        return im
    if args.baseline:
        inspect('before','green'); print('Original implementation reproduced with unavailable helper; thumbnails always choose original.');return
    if args.missing_tools and args.raster:
        inspect('missing-tools','green');assert root.tintError() and not warnings, (root.tintError(),warnings);print('Reported software fallback failure.');return
    blue=inspect('after','blue')
    idle=json.loads(root.previewState())
    assert not idle['raised'] and not idle['mask']
    assert idle['native'] != args.raster,idle
    root.previewRaised(True)
    raised=inspect('held-static','blue')
    preview=json.loads(root.previewState())
    assert preview==dict(idle,raised=True,mask=True),(idle,preview)
    # The layer switch must not decode another picture or bypass the tone effect.
    assert patches(raised)==patches(blue),(patches(raised),patches(blue))
    root.previewRaised(False)
    assert json.loads(root.previewState())==idle
    # Native-content teardown/reattachment is independent of the requested window.
    # With a GPU the original source must remain selected even while GraphicsInfo
    # has no window to report; an old raster poster in the cache must not take over.
    desktop=next(item for item in items(root) if item.objectName()=='desktop')
    desktop.setProperty('nativeAttached',False)
    QTest.qWait(120)
    if not args.raster:
        cached=stage/'cached-poster.png'; Image.new('RGB',(90,90),(240,40,40)).save(cached)
        root.seedPoster(str(cached))
        QTest.qWait(120)
    assert desktop.property('visible') and desktop.property('source')==idle['image'], (desktop.property('source'),idle)
    if not args.raster:
        # A renderer notification may arrive while the native window itself is
        # being rebuilt. Reading source on that stack must not select a poster or
        # synchronously mutate the service that source depends on. The transient
        # shader error is a deterministic model of that notification path.
        transition=json.loads(root.pulseRendererFailure())
        assert transition==dict(source=idle['image'],raster=False,helperRequested=False),transition
        root.seedPoster('')
    desktop.setProperty('nativeAttached',True)
    reattached=inspect('reattached','blue')
    assert patches(reattached)==patches(blue),(patches(reattached),patches(blue))
    print('Native attachment lifecycle retained source and tint.',flush=True)
    root.mode('none');im=inspect('original','green')
    root.mode('theme');inspect('tinted-again','blue')
    root.palette('#AC291B');inspect('accent-change','red')
    saved=root.snapshot();view.close();del root,view
    view=create();root=view.rootObject();inspect('cold-restart','red')
    # Different paths keep their monitor identity, including a hover targeted only at HDMI-A-1.
    from PIL import ImageChops
    other=stage/'second output.png'; Image.new('RGB',(90,90),(120,224,45)).save(other)
    root.palette('#1C2859');before=inspect('blue-shared','blue')
    root.setOutput('HDMI-A-1',str(other))
    selected=inspect('two-sources','blue')
    def target_changed(a,b):
        # DP-1 and the desktop must not change; the portrait display must visibly change.
        for rect,change in [((307,138,370,158),False),((453,99,480,127),True),((200,265,580,447),False)]:
            delta=sum(ImageStat.Stat(ImageChops.difference(a.crop(rect),b.crop(rect))).mean)
            if (delta>12)!=change: return False
        return True
    for _ in range(35):
        if target_changed(before,selected): break
        QTest.qWait(100); selected=shot('two-sources')
    assert target_changed(before,selected)
    root.setOutput('', ''); inspect('shared-restored','blue')
    root.setHover(str(other),'HDMI-A-1')
    for _ in range(35):
        QTest.qWait(100); hovered=shot('hover-target')
        if target_changed(before,hovered): break
    assert target_changed(before,hovered)
    root.setHover('','')
    if args.media:
        gif=stage/'moving.gif'
        frames=[Image.new('RGB',(160,96),col) for col in [(12,85,40),(15,215,65)]]
        frames[0].save(gif,save_all=True,append_images=frames[1:],duration=190,loop=0)
        mov=stage/'moving.mp4'
        subprocess.run(['ffmpeg','-nostdin','-v','error','-y','-stream_loop','5','-i',str(gif),
                        '-t','2','-pix_fmt','yuv420p',str(mov)],check=True,timeout=12)
        for media in [gif,mov]:
            root.media(str(media))
            root.previewRaised(True)
            t0=time.monotonic(); positions=set(); levels=set(); ready=None
            while time.monotonic()-t0<9:
                QTest.qWait(70); im=shot('media-'+media.suffix[1:]); raw=root.mediaPosition()
                if raw < 0 or root.mediaFile() != str(media): continue
                r,g,b=avg(im,(220,258,560,436))
                assert b>g+3 and b>r+3,(media.suffix,raw,r,g,b)
                positions.add(int(raw)); levels.add(round(b/6))
                if len(levels)>1 and len(positions)>1: break
            assert len(levels)>1 and len(positions)>1,(media,positions,levels,root.liveInfo(),warnings)
            held=json.loads(root.previewState())
            assert held['raised'] and held['mask'] and held['native'],held
            root.previewRaised(False)
            assert json.loads(root.previewState())==dict(held,raised=False,mask=False)
            print(media.suffix,'moving tinted pixels while preview raised:',len(positions),levels)
    assert hashlib.sha256(still.read_bytes()).digest()==initial
    assert any('python3 -I' in json.dumps(cmd) for cmd in calls)==args.raster,calls
    assert not warnings,warnings
    print('OK — 2 preview outputs + production desktop; Original; live accent; cold load; source unchanged; 0 QML warnings.')
    view.close()

if __name__=='__main__': run()
