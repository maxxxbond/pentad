"""Actual Qt UI + AF_UNIX protocol fixture. No real greeter; no PAM or real password.
Run in a private offscreen environment, never on a production greeter.
"""
import os
import socket
import tempfile
import threading
import time
from pathlib import Path
from PySide6.QtCore import QCoreApplication,QEvent,QObject,QPoint,Qt,qInstallMessageHandler
from PySide6.QtGui import QGuiApplication,QKeyEvent
from PySide6.QtTest import QTest
from PySide6.QtQuick import QQuickWindow
from pentad_greeter.app import GreetdTransport,GreeterController,load_ui
from pentad_greeter import ipc,policy

GREETER=Path(__file__).resolve().parents[1]
ASSETS=GREETER/"assets" if (GREETER/"assets").is_dir() else GREETER.parent/"quickshell/assets"
S=ipc.Session("wayland:hyprland.desktop","Hyprland",("/usr/bin/Hyprland",),("XDG_SESSION_TYPE=wayland",))
S2=ipc.Session("wayland:niri.desktop","Niri",("/usr/bin/niri",),())
SUCCESS={"type":"success"}
AUTH_ERR={"type":"error","error_type":"auth_error","description":"sensitive test detail"}
def auth(style,message):
    return {"type":"auth_message","auth_message_type":style,"auth_message":message}
def wait(predicate,description):
    for _ in range(250):
        QTest.qWait(20)
        if predicate(): return
    raise AssertionError(description)
def item(win,name):
    child=win.findChild(QObject,name)
    if child is None:
        def recurse(el):
            if el.objectName()==name:return el
            for sub in el.childItems():
                hit=recurse(sub)
                if hit is not None:return hit
        child=recurse(win.contentItem())
    assert child is not None, name
    return child
def click(win,name):
    control=item(win,name)
    point=control.mapToScene(control.boundingRect().center())
    QTest.mouseClick(win,Qt.MouseButton.LeftButton,Qt.KeyboardModifier.NoModifier,QPoint(round(point.x()),round(point.y())))
    QTest.qWait(40)
def native_key(win,key,scan,text):
    event=QKeyEvent(QEvent.Type.KeyPress,key,Qt.KeyboardModifier.NoModifier,scan,0,0,text)
    QCoreApplication.sendEvent(win,event)
    QTest.qWait(35)

def server(conn,script,received,errors,hold):
    try:
        with conn:
            conn.settimeout(8); decoder=ipc.Frames()
            for expected,response in script:
                frames=[]
                while not frames:
                    chunk=conn.recv(4096)
                    if not chunk: raise AssertionError("early EOF")
                    frames=decoder.feed(chunk)
                if len(frames)!=1 or frames[0]!=expected:
                    raise AssertionError("unexpected frame type or payload: "+str(frames[0].get("type")))
                received.append(frames[0]["type"])
                if response is not None:
                    data=ipc.encode(response)
                    conn.sendall(data[:2]);conn.sendall(data[2:])
            hold.wait(6)
    except BaseException as e:
        errors.append(str(e))


def run(proof):
    warnings=[]
    qInstallMessageHandler(lambda category,context,message: warnings.append(message) if "file:" in message or "qml" in message.lower() else None)
    app=QGuiApplication(["pentad-greeter-preview"])
    assert QGuiApplication.platformName()=="offscreen"
    app.setQuitOnLastWindowClosed(False)
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td).resolve();state=tmp/"state";state.mkdir(mode=0o700)
        store=policy.Remember(state,os.getuid(),trusted_root=tmp,trusted_owner=os.getuid())
        path=tmp/"fake.sock"
        script=[
           ({"type":"create_session","username":"demo"},auth("visible","Account response")),
           ({"type":"post_auth_message_response","response":"a"},auth("secret","Password")),
           ({"type":"post_auth_message_response","response":"Жä密碼"},auth("info","One more step")),
           ({"type":"post_auth_message_response"},SUCCESS),
           ({"type":"start_session","cmd":list(S.command),"env":list(S.environment)},SUCCESS),
        ]
        received=[];errors=[];hold=threading.Event()
        # AF_UNIX socketpair is real transport; the sandbox blocks pathname socket creation.
        # Fixture directly adopts a connected descriptor, never production configuration.
        client,peer=socket.socketpair()
        th=threading.Thread(target=server,args=(peer,script,received,errors,hold),daemon=True);th.start()
        cfg=policy.Config(physical_layout="ua",wallpaper=str(ASSETS/"wallpapers/emerald.jpg"),tint=.45,
                          power=("reboot","poweroff"),palette=policy.DARK)
        transport=GreetdTransport(str(path),5,peer_uid=os.getuid())
        ctl=GreeterController(cfg,[policy.User("demo","Demo user",1001),policy.User("guest","Guest",1002)],
               [S,S2],store,transport,lambda u,s:u=="demo" and s==S,preview=True)
        engine=load_ui(app,ctl,ASSETS/"fonts",preview=True)
        win=engine.rootObjects()[0];win.resize(1280,800)
        assert transport.sock.setSocketDescriptor(client.detach())
        if not transport.verified: transport.connected()
        wait(lambda:ctl.state=="idle","connect state="+ctl.state+" error="+transport.sock.errorString()+" warnings="+str(warnings))
        QTest.qWait(250)
        assert ctl.physicalCode=="ua" and ctl.physicalLayout=="UA"
        assert not win.property("keyboardPreferred") and not received
        assert win.grabWindow().save(str(proof/"01-idle.png"))
        win.resize(720,480);QTest.qWait(120)
        assert win.grabWindow().save(str(proof/"01b-idle-small.png"))
        win.resize(1280,800);QTest.qWait(120)
        # Select a different identity and desktop via actual Qt popup keyboard navigation,
        # then restore the expected fixture identity/session before authentication.
        click(win,"account-select")
        QTest.keyClick(win,Qt.Key.Key_Down);QTest.keyClick(win,Qt.Key.Key_Return)
        wait(lambda:ctl.userId=="guest","account selector changed")
        click(win,"account-select")
        QTest.keyClick(win,Qt.Key.Key_Up);QTest.keyClick(win,Qt.Key.Key_Return)
        wait(lambda:ctl.userId=="demo","account selector restored")
        click(win,"session-select")
        QTest.keyClick(win,Qt.Key.Key_Down);QTest.keyClick(win,Qt.Key.Key_Return)
        wait(lambda:ctl.sessionId==S2.id,"session selector changed")
        click(win,"session-select")
        QTest.keyClick(win,Qt.Key.Key_Up);QTest.keyClick(win,Qt.Key.Key_Return)
        wait(lambda:ctl.sessionId==S.id,"session selector restored")
        assert not received
        # Arbitrary configured physical layout: no US/DE check or interstitial.
        # The single action requests the real protocol immediately.
        click(win,"greeter-main-action")
        wait(lambda:ctl.state=="visible","direct sign-in on non-US/DE layout")
        assert received==["create_session"]
        credential=item(win,"greeter-credential")
        QTest.keyClick(win,Qt.Key.Key_A)
        wait(lambda:credential.property("text")=="a","visible response typed")
        click(win,"greeter-main-action");wait(lambda:ctl.state=="secret","secret prompt")
        assert credential.property("text")==""
        # Synthetic native-shaped events demonstrate Unicode input is not filtered
        # by a hardcoded keyboard layout and stays masked through the real Qt field.
        for value in ("Ж","ä","密","碼"):
            native_key(win,0,0,value)
        wait(lambda:credential.property("text")=="Жä密碼","Unicode secret response typed")
        assert credential.property("displayText")!="Жä密碼"
        assert win.grabWindow().save(str(proof/"02-password-masked.png"))
        win.resize(720,480);QTest.qWait(120)
        assert win.grabWindow().save(str(proof/"02b-password-masked-small.png"))
        win.resize(1280,800);QTest.qWait(120)
        click(win,"greeter-main-action");wait(lambda:ctl.state=="info","information prompt")
        click(win,"greeter-main-action");wait(lambda:ctl.state=="started","authenticated launch")
        assert received==[x[0]["type"] for x in script]
        assert store.read()=={"user":"demo","session":S.id,"scheme":"dark"}
        hold.set();th.join(2);assert not errors,errors
        win.close();engine.deleteLater();QTest.qWait(50)

    # Second independent real transport; the optional US/DE keyboard never disables physical input.
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td).resolve();state=tmp/"state";state.mkdir(mode=0o700)
        store=policy.Remember(state,os.getuid(),trusted_root=tmp,trusted_owner=os.getuid())
        client,peer=socket.socketpair();received=[];errors=[];hold=threading.Event()
        script=[({"type":"create_session","username":"demo"},auth("secret","Password")),
                ({"type":"post_auth_message_response","response":"z"},AUTH_ERR),
                ({"type":"cancel_session"},SUCCESS),
                ({"type":"create_session","username":"demo"},auth("secret","Password")),
                ({"type":"cancel_session"},SUCCESS)]
        th=threading.Thread(target=server,args=(peer,script,received,errors,hold),daemon=True);th.start()
        cfg=policy.Config(physical_layout="de",wallpaper=str(ASSETS/"wallpapers/emerald.jpg"),tint=.45)
        transport=GreetdTransport(str(tmp/"not-used.sock"),5,peer_uid=os.getuid())
        ctl=GreeterController(cfg,[policy.User("demo","Demo user",1001)],[S],store,transport,lambda u,s:True,preview=True)
        engine=load_ui(app,ctl,ASSETS/"fonts",preview=True)
        win=engine.rootObjects()[0];win.resize(1280,800)
        assert transport.sock.setSocketDescriptor(client.detach())
        if not transport.verified: transport.connected()
        wait(lambda:ctl.state=="idle","virtual fixture connected")
        click(win,"toggle-screen-keyboard")
        assert win.property("keyboardPreferred") and not received
        def login_geometry():
            button=item(win,"greeter-main-action")
            point=button.mapToScene(button.boundingRect().topLeft())
            return (round(point.x()),round(point.y()),round(button.width()),round(button.height()))
        before_geometry=login_geometry()
        click(win,"greeter-main-action")
        wait(lambda:ctl.state=="secret","direct password prompt with optional US/DE keyboard")
        credential=item(win,"greeter-credential")
        QTest.keyClick(win,Qt.Key.Key_A)
        wait(lambda:credential.property("text")=="a","physical input remains enabled")
        QTest.keyClick(win,Qt.Key.Key_Backspace)
        assert credential.property("text")==""
        QTest.qWait(250)
        assert win.grabWindow().save(str(proof/"04-on-screen-keyboard.png"))
        win.resize(720,480);QTest.qWait(120)
        assert win.grabWindow().save(str(proof/"04b-on-screen-keyboard-small.png"))
        click(win,"virtual-key-z")
        assert credential.property("text")=="z" and credential.property("displayText")!="z"
        win.resize(1280,800);QTest.qWait(120)
        click(win,"greeter-main-action");wait(lambda:ctl.state=="idle" and "Sign-in failed" in ctl.notice,"auth failure cleanup")
        assert store.read()=={}
        assert ctl.notice=="Sign-in failed. Try again."
        assert item(win,"greeter-notice").property("text")=="Sign-in failed. Try again."
        assert "sensitive" not in ctl.notice and "keyboard" not in ctl.notice.lower()
        assert login_geometry()==before_geometry,(before_geometry,login_geometry())
        assert win.grabWindow().save(str(proof/"05-auth-retry.png"))
        win.resize(720,480);QTest.qWait(250)
        assert win.grabWindow().save(str(proof/"06-small-screen.png"))
        click(win,"greeter-main-action");wait(lambda:ctl.state=="secret","direct retry after generic error")
        click(win,"greeter-cancel");wait(lambda:ctl.state=="idle","cancel real protocol")
        assert received==[x[0]["type"] for x in script]
        transport.fail();wait(lambda:ctl.state=="fatal","service unavailable after disconnect")
        assert item(win,"greeter-notice").property("text")=="Login service unavailable."
        win.resize(1280,800);QTest.qWait(120)
        assert win.grabWindow().save(str(proof/"05b-login-unavailable.png"))
        hold.set();th.join(2);assert not errors,errors
        win.close();engine.deleteLater();QTest.qWait(50)

    # Publish a genuine Qt-decoded wallpaper into an isolated root-like store and
    # consume the exact immutable generation in the real QML interface.
    from pentad_greeter import appearance as A, appearance_client as C
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td).resolve();folder=tmp/"var/lib/pentad-greeter";folder.mkdir(parents=True)
        admin=tmp/"etc/pentad-greeter";admin.mkdir(parents=True)
        avatar=admin/"demo.png"
        avatar.write_bytes(A.canonical_png(48,48,bytes([180,105,73,255])*48*48))
        bad=admin/"oversized.png"
        bad.write_bytes(A.canonical_png(8193,1,bytes([0,0,0,255])*8193))
        try:
            C.decode_wallpaper(str(bad))
            raise AssertionError("oversized wallpaper accepted")
        except policy.PolicyError: pass
        geometry,pixels=C.decode_wallpaper(str(ASSETS/"wallpapers/emerald.jpg"))
        meta={"version":1,"palette":policy.LIGHT,"wallpaper":geometry,"fill":"crop","tint":.56,
              "clock_size":84,"clock_24h":False,"show_date":True,"card_radius":20}
        assert len(pixels)==A.pixel_size(meta)
        store=A.SnapshotStore(folder/"appearance",root=tmp,owner=os.getuid())
        assert store.publish(meta,pixels)
        config_file=admin/"greeter.toml"
        config_file.write_text(f'[appearance.avatars]\ndemo="{avatar}"\n[keyboard]\nlayout="us"\n')
        cfg=policy.read_config(config_file,tmp,os.getuid())
        assert cfg.scheme=="synced" and cfg.palette==policy.LIGHT and cfg.clock_size==84 and not cfg.clock_24h
        assert cfg.wallpaper==store.read()[1]
        remember_dir=folder/"state";remember_dir.mkdir(mode=0o700)
        remember=policy.Remember(remember_dir,os.getuid(),trusted_root=tmp,trusted_owner=os.getuid())
        client,peer=socket.socketpair();hold=threading.Event()
        th=threading.Thread(target=server,args=(peer,[],[],[],hold),daemon=True);th.start()
        transport=GreetdTransport(str(tmp/"not-used.sock"),5,peer_uid=os.getuid())
        ctl=GreeterController(cfg,[policy.User("demo","Demo user",1001)],[S],remember,transport,lambda u,s:True,preview=True)
        engine=load_ui(app,ctl,ASSETS/"fonts",preview=True)
        win=engine.rootObjects()[0];win.resize(1280,800)
        assert transport.sock.setSocketDescriptor(client.detach())
        if not transport.verified: transport.connected()
        wait(lambda:ctl.state=="idle","published appearance fixture connected")
        assert ctl.avatar=="image://admin-avatar/demo"
        assert not ctl.avatars_provider.images["demo"].isNull()
        QTest.qWait(250)
        assert win.grabWindow().save(str(proof/"07-synced-appearance.png"))
        hold.set();th.join(2)
        win.close();engine.deleteLater();QTest.qWait(50)

    if warnings:
        raise AssertionError("Qt diagnostics:\n"+"\n".join(warnings))
    print("Qt direct sign-in on non-US/DE layout, arbitrary Unicode masked input, exact PAM multi-prompt/start; optional US/DE keyboard with unrestricted physical typing, generic auth failure/retry/cancel; published snapshot and admin avatar consumed; no QML diagnostics")

if __name__=="__main__":
    proof=Path(os.environ["GREETER_PROOF"]);proof.mkdir(parents=True,exist_ok=True)
    run(proof)
