"""Real Qt pointer/keyboard path through NotificationCard, Notifications, SelfCheck,
SettingsController, Hotkeys and SettingsHotkeys. The compositor, D-Bus and config
transport are deterministic stand-ins; no running system or personal config touched.
"""
import json, os, re, shutil, tempfile, sys
from pathlib import Path
from PySide6.QtCore import Qt, QObject, QPoint, QPointF, QUrl, Slot, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

base=Path(__file__).resolve().parents[2]; qs=base/'quickshell'
out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
mode=sys.argv[2] if len(sys.argv)>2 else 'alternate'
assert mode in ('alternate','takeover-lua','takeover-legacy')
class Bridge(QObject):
    def __init__(self):super().__init__();self.binds=[];self.commands=[];self.next_occupied=False;self.swap_next=False;self.original=None
    @Slot(result=bool)
    def usingLua(self):return mode!='takeover-legacy'
    @Slot(str)
    def seed(self,data):
        self.binds=json.loads(data)
        if mode=='takeover-legacy':self.binds[0]={'modmask':65,'key':'S','dispatcher':'exec','arg':'flameshot gui','description':'Flameshot','submap':'','keycode':0,'release':False}
        self.original=dict(self.binds[0]);self.untouched=[dict(b) for b in self.binds[1:]]
    @Slot()
    def changeBeforeConfirm(self):self.swap_next=True
    @Slot()
    def restoreOriginal(self):
        self.binds=[b for b in self.binds if not (b['modmask']==65 and b['key'].upper()=='S')]
        self.binds.append(dict(self.original))
    def target(self):return [b for b in self.binds if b['modmask']==65 and b['key'].upper()=='S']
    def mutations(self):return [c for c in self.commands if c[:2] in (['hyprctl','eval'],['hyprctl','keyword'],['hyprctl','reload'])]

    @Slot()
    def occupy(self):
        self.binds=[b for b in self.binds if b['arg']!='pentad:screenshot-edit']
        self.binds.append({'modmask':64,'key':'U','dispatcher':'exec','arg':'other','description':'Another app'})
    @Slot()
    def race(self):self.next_occupied=True
    @Slot(result=str)
    def log(self):return json.dumps(self.commands)
    @Slot(str,result=str)
    def execute(self,encoded):
        cmd=json.loads(encoded);self.commands.append(cmd)
        if cmd[:3]==['hyprctl','binds','-j']:
            if self.next_occupied:
                self.next_occupied=False
                self.binds.append({'modmask':64,'key':'Y','dispatcher':'exec','arg':'other-new','description':'Another new app'})
            if self.swap_next:
                self.swap_next=False
                self.binds=[b for b in self.binds if b not in self.target()]
                self.binds.append({'modmask':65,'key':'S','dispatcher':'exec','arg':'another-app','description':'Different application'})
            out=json.dumps(self.binds)
        elif cmd[:2]==['hyprctl','eval']:
            if mode=='alternate':
                assert cmd[2].startswith('hl.bind("SUPER + U", hl.dsp.global("pentad:screenshot-edit")') and 'unbind' not in cmd[2],cmd
                self.binds.append({'modmask':64,'key':'U','dispatcher':'global','arg':'pentad:screenshot-edit'})
            elif cmd[2]=='hl.unbind("SUPER + SHIFT + S")':
                assert len(self.target())==1,cmd
                self.binds=[b for b in self.binds if b not in self.target()]
            else:
                assert cmd[2]=='hl.bind("SUPER + SHIFT + S", hl.dsp.global("pentad:screenshot-edit"), { description = "Pentad: Region and editor" })' and not self.target(),cmd
                self.binds.append({'modmask':65,'key':'S','dispatcher':'global','arg':'pentad:screenshot-edit'})
            out='ok'
        elif cmd[:2]==['hyprctl','keyword']:
            assert mode=='takeover-legacy',cmd
            if cmd[2:] == ['unbind','SUPER SHIFT,S']:
                assert len(self.target())==1;self.binds=[b for b in self.binds if b not in self.target()]
            elif cmd[2:] == ['bindd','SUPER SHIFT,S,Pentad: Region and editor,global,pentad:screenshot-edit']:
                assert not self.target();self.binds.append({'modmask':65,'key':'S','dispatcher':'global','arg':'pentad:screenshot-edit'})
            else:
                assert cmd[2:] == ['bindd','SUPER SHIFT,S,Flameshot,exec,flameshot gui'] and not self.target(),cmd
                self.binds.append(dict(self.original))
            out='ok'
        elif cmd==['hyprctl','reload']:
            assert mode=='takeover-lua',cmd
            self.restoreOriginal();out='ok'
        elif cmd[:3]==['busctl','--user','call']:out='u 4242'
        else: raise AssertionError(cmd)
        return json.dumps({'code':0,'out':out})
with tempfile.TemporaryDirectory() as td:
    stage=Path(td); (stage/'imports').mkdir(); (stage/'imports'/'qs').symlink_to(qs); (stage/'features').mkdir();(stage/'services').mkdir()
    for key in ('assets','logic'): (stage/key).symlink_to(qs/key)
    for key in ('notifications','settings'): shutil.copytree(qs/'features'/key,stage/'features'/key)
    for file in ('Notifications.qml','SelfCheck.qml','Hotkeys.qml','SettingsController.qml','LayoutEditSession.qml'):
        shutil.copyfile(qs/'services'/file,stage/'services'/file)
    (stage/'services'/'Compositor.qml').write_text('import QtQml\nQtObject {property bool preview;property var capabilities:({runtimeConfig:true}) ;property bool usingLua:true;signal rawEvent(var event)}')
    recorder=stage/'features/settings/SettingsShortcutField.qml'
    recorder.write_text(recorder.read_text().replace('window: root.QsWindow.window','window: null'))
    modules={
        'Quickshell':{'singleton Quickshell':'pragma Singleton\nimport QtQml\nQtObject {property int processId:4242;function hasThemeIcon(x){return false} function iconPath(x,y){return ""} function env(x){return ""}}',
                      'singleton DesktopEntries':'pragma Singleton\nimport QtQml\nQtObject {function byId(x){return null}}'},
        'Quickshell.Wayland':{'ShortcutInhibitor':'import QtQml\nQtObject {property var window;property bool enabled}'},
        'Quickshell.Io':{'StdioCollector':'import QtQml\nQtObject {property string text:"";signal streamFinished()}',
            'SplitParser':'import QtQml\nQtObject {property string splitMarker:"";signal read(string chunk)}',
            'FileView':'import QtQml\nQtObject {property string path;property bool watchChanges;property bool printErrors;property bool blockLoading;function setText(x){}}',
            'Process':'''import QtQml
QtObject {id:p;property var command:[];property var stdout;property var stderr;property bool running:false; signal started();signal exited(int code,int exitStatus)
onRunningChanged: if(running) Qt.callLater(()=>{if(!running)return;started();const r=JSON.parse(bridge.execute(JSON.stringify(command)));if(stdout){if(stdout.text!==undefined)stdout.text=r.out;else if(typeof stdout.read==='function')stdout.read(r.out);}running=false;exited(r.code,0);})
}'''},
        'Quickshell.Services.Notifications':{'NotificationServer':'import QtQml\nQtObject {property bool actionsSupported;property bool inlineReplySupported;property bool imageSupported;property bool bodyMarkupSupported;property bool bodyImagesSupported;property var trackedNotifications:[];signal notification(var notification)}',
            'singleton NotificationUrgency':'pragma Singleton\nimport QtQml\nQtObject {enum Values { Low, Normal, Critical }}',
            'singleton NotificationCloseReason':'pragma Singleton\nimport QtQml\nQtObject {enum Values { Unknown, Expired, Dismissed, CloseRequested }}'}
    }
    for module, types in modules.items():
        folder=stage/'imports'/module.replace('.','/');folder.mkdir(parents=True,exist_ok=True);lines=['module '+module]
        for kind,body in types.items():
            name=kind.split()[-1]+'.qml';(folder/name).write_text(body);lines.append(kind+' 1.0 '+name)
        (folder/'qmldir').write_text('\n'.join(lines)+'\n')
    shutil.copyfile(Path(__file__).with_name('ShortcutConflictFixture.qml'),stage/'Fixture.qml')
    app=QGuiApplication([]); warnings=[];qInstallMessageHandler(lambda _,ctx,msg:warnings.append(msg) if msg != 'Failed to enable VK_KHR_display extension' else None)
    bridge=Bridge();view=QQuickView();view.engine().addImportPath(str(stage/'imports'));view.rootContext().setContextProperty('bridge',bridge);view.setSource(QUrl.fromLocalFile(str(stage/'Fixture.qml')))
    assert view.status()==QQuickView.Ready,([e.toString() for e in view.errors()],warnings)
    view.show();inputWindow=getattr(view,'w',view);root=view.rootObject();QTest.qWait(250);root.begin();QTest.qWait(150)
    def shot(name): assert view.grabWindow().save(str(out/(name+'.png')))
    def items(item):
        yield item
        for c in item.childItems():yield from items(c)
    def locate(name): return next(item for item in items(root) if item.objectName()==name and item.isVisible())
    def click(item):
        view.grabWindow()  # polish layout after confirmation collapsed/expanded
        pos=item.mapToScene(QPointF(item.width()/2,item.height()/2));QTest.mouseClick(inputWindow,Qt.MouseButton.LeftButton,Qt.KeyboardModifier.NoModifier,QPoint(round(pos.x()),round(pos.y())));QTest.qWait(150);view.grabWindow()
    shot('before');root.setProperty('after', True);root.begin();QTest.qWait(180);shot('after')
    assert root.activeNotice() and not root.persistedNotice(),warnings
    button=next(i for i in items(root) if i.isVisible() and i.metaObject().indexOfProperty('text')>=0 and i.property('text')=='Resolve shortcut' and 'ActionPill' in i.metaObject().className())
    click(button);assert root.property('settingsOpen') and root.property('target')=='screenshot-edit' and root.property('page')=='shortcuts' and root.property('saves')==0
    assert not root.activeNotice();QTest.qWait(200);shot('settings')
    if mode=='alternate':
        field=locate('settings-hotkey-field-screenshot-edit');caps=next(i for i in items(field) if i.objectName()=='shortcutCaps');click(caps)
        QTest.keyClick(inputWindow,Qt.Key.Key_K,Qt.KeyboardModifier.MetaModifier);QTest.qWait(100)
        assert field.property('recording') and field.property('errorText') and root.property('saves')==0
        shot('conflict-refused');bridge.race();QTest.keyClick(inputWindow,Qt.Key.Key_Y,Qt.KeyboardModifier.MetaModifier);QTest.qWait(200)
        assert root.property('saves')==0 and field.property('errorText') and not field.property('recording'),warnings
        click(caps);QTest.keyClick(inputWindow,Qt.Key.Key_U,Qt.KeyboardModifier.MetaModifier);QTest.qWait(400)
        assert root.property('saves')==1 and field.property('value')=='Super+U' and not field.property('recording') and root.readStatus()=='bound',(root.readStatus(),warnings,bridge.commands)
        shot('bound');root.syncCheck();assert not root.activeNotice();root.restoreConflict();QTest.qWait(380)
        assert root.readStatus()=='taken' and root.property('saves')==1 and len([c for c in bridge.commands if c[:2]==['hyprctl','eval']])==1,(root.readStatus(),bridge.commands)
        root.syncCheck();assert root.activeNotice();root.syncCheck();assert root.activeNotice() and not root.persistedNotice()
        assert not warnings,warnings
        print('Real notification button → SelfCheck/SettingsController → actual keyboard field and Hotkeys service: taken choice rejected; free key recorded, verified by fake Hyprland; later external conflict protected; 0 QML warnings')
        view.close()
    else:
        # Pressing Use this shortcut only reveals the confirmation; no mutation.
        click(locate('shortcut-use-exact'));shot('confirm');assert not bridge.mutations() and root.property('saves')==0
        click(locate('shortcut-cancel-exact'));assert not bridge.mutations()
        click(locate('shortcut-use-exact'));bridge.changeBeforeConfirm();click(locate('shortcut-confirm-exact'));QTest.qWait(250)
        assert root.overrideMessage()=='changed' and not bridge.mutations() and root.property('saves')==0,(root.overrideMessage(),bridge.commands,warnings)
        shot('changed-refused');root.refreshOriginal();QTest.qWait(160)
        click(locate('shortcut-use-exact'));click(locate('shortcut-confirm-exact'));QTest.qWait(500)
        assert root.overrideMessage()=='owned' and root.readStatus()=='bound' and root.hasRecovery() and root.savedRecovery(),(root.overrideMessage(),root.readStatus(),bridge.commands,warnings)
        assert bridge.target()[0]['arg']=='pentad:screenshot-edit' and len(bridge.mutations())==2 and all(b in bridge.binds for b in bridge.untouched)
        shot('same-key-owned');root.syncCheck();assert not root.activeNotice()
        click(locate('shortcut-undo-exact'));shot('undo-confirm');click(locate('shortcut-confirm-exact'));QTest.qWait(500)
        assert root.overrideMessage()==('restored' if mode=='takeover-legacy' else 'reloaded') and bridge.target()==[bridge.original] and not root.hasRecovery(),(root.overrideMessage(),bridge.commands,warnings)
        assert all(b in bridge.binds for b in bridge.untouched)
        shot('restored');root.syncCheck();assert root.activeNotice()
        # A later config reload must never silently remove the external registration again.
        click(locate('shortcut-use-exact'));click(locate('shortcut-confirm-exact'));QTest.qWait(500)
        assert root.readStatus()=='bound' and root.hasRecovery();writes=len(bridge.mutations());root.configReload();QTest.qWait(500)
        assert root.readStatus()=='taken' and bridge.target()==[bridge.original] and len(bridge.mutations())==writes,(root.readStatus(),bridge.commands,warnings)
        assert not warnings,warnings
        print(mode+': exact confirmation, stale-owner rejection, same key registered, verified readback, preserved recovery, Undo and reload verified; other binds unchanged; 0 QML warnings')
        view.close()
