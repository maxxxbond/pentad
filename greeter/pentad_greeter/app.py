"""Standalone Wayland Qt greeter. Production never uses a mock socket or PAM substitute."""
from __future__ import annotations

import os
import socket
import struct
import sys
from pathlib import Path

from PySide6.QtCore import QObject, QCoreApplication, QEvent, Property, QTimer, QUrl, Signal, Slot, Qt, QRectF, QSize
from PySide6.QtGui import QGuiApplication, QFontDatabase, QImageReader, QImage, QPainter, QPainterPath, QColor
from PySide6.QtNetwork import QLocalSocket
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickImageProvider
from PySide6.QtSvg import QSvgRenderer
import re

from . import policy
from .ipc import Login, Frames, ProtocolError, encode


class GreetdTransport(QObject):
    ready = Signal()
    reply = Signal(object)
    fault = Signal()

    def __init__(self, path, timeout, *, peer_uid=0):
        super().__init__()
        self.path, self.timeout, self.peer_uid = path, timeout, peer_uid
        self.sock = QLocalSocket(self)
        self.sock.connected.connect(self.connected)
        self.sock.readyRead.connect(self.read)
        self.sock.errorOccurred.connect(self.fail)
        self.sock.disconnected.connect(self.fail)
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(self.fail)
        self.decoder = Frames()
        self.pending = False
        self.failed = False
        self.verified = False

    def open(self):
        if not isinstance(self.path,str) or not self.path.startswith("/") or "\0" in self.path or len(os.fsencode(self.path))>107:
            self.fail()
            return
        self.timer.start(10000)
        self.sock.connectToServer(self.path)

    def connected(self):
        try:
            # The socket is supplied by greetd. Linux credentials authenticate the daemon
            # even if a path in the environment was redirected to a different process.
            with socket.fromfd(int(self.sock.socketDescriptor()), socket.AF_UNIX, socket.SOCK_STREAM) as peer:
                pid, uid, _gid = struct.unpack("=3i", peer.getsockopt(socket.SOL_SOCKET,socket.SO_PEERCRED,12))
            if pid <= 0 or uid != self.peer_uid:
                raise ProtocolError("Unexpected greetd peer")
        except (OSError,ValueError,TypeError):
            self.fail()
            return
        self.verified = True
        self.timer.stop()
        self.ready.emit()

    def send(self, message):
        if self.failed or self.pending or not self.verified:
            self.fail()
            return
        try:
            frame = encode(message)
        except ProtocolError:
            self.fail()
            return
        self.pending = True
        self.timer.start(self.timeout*1000)
        if self.sock.write(frame) != len(frame):
            self.fail()

    def read(self):
        if self.failed:
            return
        try:
            if not self.pending or not self.verified:
                raise ProtocolError("Unsolicited greetd reply")
            frames = self.decoder.feed(bytes(self.sock.readAll()))
            if len(frames) > 1 or (frames and self.decoder.buffer):
                raise ProtocolError("Unexpected additional greetd reply")
            if not frames:
                return
            self.timer.stop()
            self.pending = False
            self.reply.emit(frames[0])
        except ProtocolError:
            self.fail()

    def fail(self,*_):
        if self.failed:
            return
        self.failed = True
        self.pending = self.verified = False
        self.timer.stop()
        self.decoder.buffer.clear()
        self.sock.abort()
        self.fault.emit()

class AdminAvatars(QQuickImageProvider):
    """Render bounded admin-owned images as in-memory circular thumbnails."""
    def __init__(self, paths):
        super().__init__(QQuickImageProvider.ImageType.Image)
        self.images={}
        for user,path in paths.items():
            reader=QImageReader(path)
            geometry=reader.size()
            if (not reader.canRead() or not geometry.isValid()
                    or max(geometry.width(),geometry.height())>512
                    or geometry.width()*geometry.height()>262144):
                continue
            image=reader.read()
            if image.isNull():continue
            scaled=image.scaled(QSize(96,96),Qt.AspectRatioMode.KeepAspectRatioByExpanding,Qt.TransformationMode.SmoothTransformation)
            icon=QImage(96,96,QImage.Format.Format_ARGB32_Premultiplied)
            icon.fill(Qt.GlobalColor.transparent)
            painter=QPainter(icon)
            painter.setRenderHint(QPainter.RenderHint.Antialiasing)
            mask=QPainterPath();mask.addEllipse(QRectF(0,0,96,96))
            painter.setClipPath(mask)
            painter.drawImage((96-scaled.width())//2,(96-scaled.height())//2,scaled)
            painter.end()
            self.images[user]=icon

    def requestImage(self,identifier,size,requestedSize):
        image=self.images.get(identifier,QImage())
        if size is not None:
            size.setWidth(image.width());size.setHeight(image.height())
        return image


class LockIcons(QQuickImageProvider):
    """Fixed package icons rendered in the same symbolic ink as Pentad Lock."""
    sources={
        "logo":"brand/logo-symbolic.svg","logo-dark":"brand/logo-symbolic-dark-ink.svg",
        "submit":"material/chevron-right-symbolic.svg","keyboard":"material/window/keyboard-symbolic.svg",
        "theme":"material/controls/contrast-symbolic.svg","sleep":"material/controls/bedtime-symbolic.svg",
        "restart":"material/controls/restart-alt-symbolic.svg","power":"material/controls/power-settings-new-symbolic.svg",
    }
    def __init__(self,assets):
        super().__init__(QQuickImageProvider.ImageType.Image)
        self.assets=assets
    def requestImage(self,identifier,size,requestedSize):
        parts=identifier.split("/")
        if len(parts)!=2 or parts[0] not in self.sources or not re.fullmatch(r"[a-fA-F0-9]{6}",parts[1]):
            return QImage()
        path=self.assets/self.sources[parts[0]]
        renderer=QSvgRenderer(str(path))
        if not renderer.isValid(): return QImage()
        image=QImage(64,64,QImage.Format.Format_ARGB32_Premultiplied)
        image.fill(Qt.GlobalColor.transparent)
        painter=QPainter(image);renderer.render(painter)
        painter.setCompositionMode(QPainter.CompositionMode.CompositionMode_SourceIn)
        painter.fillRect(image.rect(),QColor("#"+parts[1]));painter.end()
        if size is not None:size.setWidth(64);size.setHeight(64)
        return image



class GreeterController(QObject):
    changed = Signal()
    keyStatusChanged = Signal()

    def __init__(self, config, users, sessions, remember, transport, revalidate,
                 *, preview=False, parent=None):
        super().__init__(parent)
        self.config, self.users, self.sessions = config, users, sessions
        self.remember, self.transport, self.is_preview = remember, transport, preview
        self.available = bool(users and sessions)
        previous = remember.read()
        self._user = policy.choose(users, config.default_user, previous.get("user"), lambda x:x.name)
        self._session = policy.choose(sessions,config.default_session,previous.get("session"),lambda x:x.id)
        choices = ["dark","light"] + (["synced"] if config.palette else [])
        self._scheme = policy.choose(choices,config.scheme,previous.get("scheme"),lambda x:x)
        self._caps = self._num = "unknown"
        self._power_notice = ""
        self._wallpaper = self.validated_wallpaper(config.wallpaper)
        self.avatars_provider=AdminAvatars({x.name:config.avatars[x.name] for x in users if x.name in config.avatars})
        self.login = Login(transport.send,self.changed.emit,revalidate,self.started,config.allow_empty)
        transport.ready.connect(self.connected)
        transport.reply.connect(self.received)
        transport.fault.connect(self.failed)

    @staticmethod
    def validated_wallpaper(path):
        if not path:
            return ""
        reader = QImageReader(path)
        dimensions = reader.size()
        if (not reader.canRead() or not dimensions.isValid() or
            dimensions.width()>8192 or dimensions.height()>8192 or dimensions.width()*dimensions.height()>32000000):
            return ""
        return QUrl.fromLocalFile(path).toString()

    def connected(self):
        self.login.connected()
        if not self.available:
            self.login.notice="No supported local user or desktop session is available."
            self.changed.emit()
        # Explicit administrator opt-in only; otherwise the user capsule starts
        # authentication directly. Physical input is not conditional on a layout test.
        if self.available and self.config.auto_start:
            QTimer.singleShot(0,self.begin)

    def received(self,message):
        try:
            self.login.receive(message)
        except (ProtocolError,ValueError,UnicodeError):
            self.transport.fail()

    def failed(self):
        if self.login.state != "started":
            self.login.fail()

    def started(self,user,session):
        self.remember.save(user,session.id,self._scheme)
        if not self.is_preview:
            # greetd launches the authenticated session after the kiosk process exits.
            QTimer.singleShot(0,QCoreApplication.instance().quit)

    @Property(str, notify=changed)
    def state(self): return self.login.state

    @Property(str, notify=changed)
    def question(self): return self.login.question

    @Property(str, notify=changed)
    def notice(self): return self.login.notice or self._power_notice

    @Property(int, notify=changed)
    def serial(self): return self.login.prompt_serial

    @Property(bool, constant=True)
    def preview(self): return self.is_preview

    @Property(bool, constant=True)
    def usable(self): return self.available

    @Property(bool, constant=True)
    def allowEmpty(self): return self.config.allow_empty

    @Property("QVariantList", constant=True)
    def userChoices(self): return [{"id":x.name,"label":x.label,"sub":x.name} for x in self.users]

    @Property("QVariantList", constant=True)
    def sessionChoices(self): return [{"id":x.id,"label":x.label,"sub":"Wayland" if x.id.startswith("wayland:") else "X11"} for x in self.sessions]

    @Property(str, notify=changed)
    def userId(self): return self._user

    @Property(str, notify=changed)
    def sessionId(self): return self._session

    @Property(str, notify=changed)
    def userLabel(self): return next((x.label for x in self.users if x.name==self._user),"")

    @Property(str, notify=changed)
    def sessionLabel(self): return next((x.label for x in self.sessions if x.id==self._session),"")

    @Property(str, notify=changed)
    def scheme(self): return self._scheme

    @Property("QStringList",constant=True)
    def schemes(self): return ["dark","light"]+(["synced"] if self.config.palette else [])

    @Property("QVariantMap",notify=changed)
    def palette(self):
        return dict(self.config.palette if self._scheme=="synced" else policy.LIGHT if self._scheme=="light" else policy.DARK)

    @Property(str, constant=True)
    def wallpaper(self): return self._wallpaper

    @Property(str, constant=True)
    def wallpaperFill(self): return self.config.fill

    @Property(float, constant=True)
    def tint(self): return self.config.tint

    @Property(float, constant=True)
    def blur(self): return self.config.blur

    @Property(str, constant=True)
    def physicalLayout(self): return self.config.physical_layout.upper()+(" · "+self.config.variant if self.config.variant else "")

    @Property(str, constant=True)
    def physicalCode(self): return self.config.physical_layout

    @Property(str,notify=changed)
    def avatar(self):
        return "image://admin-avatar/"+self._user if self._user in self.avatars_provider.images else ""

    @Property(int,constant=True)
    def clockSize(self): return self.config.clock_size

    @Property(bool,constant=True)
    def showDate(self): return self.config.show_date

    @Property(int,constant=True)
    def cardRadius(self): return self.config.card_radius

    @Property(str, constant=True)
    def localeName(self): return self.config.locale_name

    @Property(bool, constant=True)
    def clock24h(self): return self.config.clock_24h

    @Property(str, notify=keyStatusChanged)
    def caps(self): return self._caps

    @Property(str, notify=keyStatusChanged)
    def num(self): return self._num

    @Property("QStringList", constant=True)
    def powerActions(self): return list(self.config.power)

    @Slot(str)
    def selectUser(self, value):
        if self.login.state=="idle" and any(x.name==value for x in self.users):
            self._user=value;self._power_notice="";self.changed.emit()

    @Slot(str)
    def selectSession(self, value):
        if self.login.state=="idle" and any(x.id==value for x in self.sessions):
            self._session=value;self._power_notice="";self.changed.emit()

    @Slot(str)
    def selectScheme(self,value):
        if self.login.state=="idle" and value in self.schemes:
            self._scheme=value;self.changed.emit()

    @Slot()
    def begin(self):
        if not self.available:
            return
        session=next((x for x in self.sessions if x.id==self._session),None)
        self._power_notice=""
        try:
            self.login.begin(self._user,session)
        except ProtocolError:
            self.transport.fail()

    @Slot(str,int)
    def answer(self,value,serial):
        try:
            self.login.answer(value,serial)
        except ProtocolError:
            self.transport.fail()
        finally:
            value=None

    @Slot(int)
    def acknowledge(self,serial):
        try:
            self.login.answer(None,serial)
        except ProtocolError:
            self.transport.fail()

    @Slot()
    def cancel(self):
        try:
            self.login.cancel()
        except ProtocolError:
            self.transport.fail()

    def eventFilter(self,obj,event):
        if (event.type() in (QEvent.Type.KeyPress,QEvent.Type.KeyRelease)
                and QGuiApplication.platformName().startswith("wayland")
                and event.nativeScanCode()>0 and self.config.physical_layout in ("us","de")
                and not self.config.options):
            # Qt Wayland exposes the XKB effective native modifier mask. Standard
            # evdev US/DE Lock and Mod2 are real modifier bits, not an inferred toggle.
            mask=event.nativeModifiers()
            caps="on" if mask & 2 else "off"
            num="on" if mask & 16 else "off"
            if (caps,num)!=(self._caps,self._num):
                self._caps,self._num=caps,num;self.keyStatusChanged.emit()
        return False

    @Slot(str)
    def power(self,action):
        if self.login.state!="idle" or action not in self.config.power:
            return
        if self.is_preview:
            self._power_notice="Preview: no power action was executed.";self.changed.emit();return
        methods={"suspend":"Suspend","reboot":"Reboot","poweroff":"PowerOff"}
        method=methods.get(action)
        if not method:
            return
        try:
            from PySide6.QtDBus import QDBusConnection, QDBusInterface, QDBusMessage
            interface=QDBusInterface("org.freedesktop.login1","/org/freedesktop/login1",
                                      "org.freedesktop.login1.Manager",QDBusConnection.systemBus())
            interface.setTimeout(3000)
            allowed=interface.call("Can"+method)
            if allowed.type()!=QDBusMessage.MessageType.ReplyMessage or allowed.arguments()!=["yes"]:
                self._power_notice="This power action is not permitted at the login screen."
            else:
                reply=interface.call(method,False)
                self._power_notice="" if reply.type()==QDBusMessage.MessageType.ReplyMessage else "The power action was refused."
        except (ImportError,RuntimeError,AttributeError):
            self._power_notice="Power control unavailable."
        self.changed.emit()


def load_ui(app, controller, assets: Path, *, preview=False):
    font=assets/"Geist-Variable.ttf"
    font_id=QFontDatabase.addApplicationFont(str(font))
    families=QFontDatabase.applicationFontFamilies(font_id)
    if families:
        f=app.font();f.setFamily(families[0]);app.setFont(f)
    engine=QQmlApplicationEngine()
    engine.addImageProvider("admin-avatar",controller.avatars_provider)
    icons=assets/"icons"
    if preview and not icons.exists():icons=assets.parent/"icons"
    engine.addImageProvider("lock-icon",LockIcons(icons))
    engine.setInitialProperties({"controller":controller,"fontFamilyName":families[0] if families else "Sans Serif","previewMode":preview})
    engine.load(QUrl.fromLocalFile(str(Path(__file__).parent/"ui"/"Main.qml")))
    if not engine.rootObjects():
        raise RuntimeError("Greeter interface could not be loaded")
    app.installEventFilter(controller)
    return engine


def production():
    """Only invoked by the installed Cage session. No arbitrary socket/config/mock flags."""
    if len(sys.argv)!=1 or os.geteuid()==0 or not os.environ.get("GREETD_SOCK"):
        print("Pentad Greeter must run as the dedicated greetd session account.",file=sys.stderr)
        return 2
    try:
        config=policy.read_config()
        policy.validate_keymap(config)
        policy.Remember().safe_directory()
        # Match the compositor launch environment exactly, not a local UI selection.
        if (os.environ.get("XKB_DEFAULT_RULES")!="evdev" or os.environ.get("XKB_DEFAULT_MODEL")!="pc105"
                or os.environ.get("XKB_DEFAULT_LAYOUT")!=config.physical_layout
                or os.environ.get("XKB_DEFAULT_VARIANT","")!=config.variant
                or os.environ.get("XKB_DEFAULT_OPTIONS","")!=config.options
                or os.environ.get("QT_QPA_PLATFORM")!="wayland"):
            raise policy.PolicyError("Configured physical keyboard was not applied by the kiosk launcher")
        # No core dumps of a process handling authentication responses.
        import resource
        resource.setrlimit(resource.RLIMIT_CORE,(0,0))
        users=policy.users(uid_min=config.uid_min,uid_max=config.uid_max)
        sessions=policy.sessions()
        def revalidate(username,session):
            return (any(x.name==username and x.uid==next((u.uid for u in users if u.name==username),-1)
                        for x in policy.users(uid_min=config.uid_min,uid_max=config.uid_max))
                    and session in policy.sessions())
        app=QGuiApplication(sys.argv)
        if not QGuiApplication.platformName().startswith("wayland"):
            raise policy.PolicyError("Expected an actual Wayland login window")
        app.setQuitOnLastWindowClosed(False)
        transport=GreetdTransport(os.environ["GREETD_SOCK"],config.timeout)
        controller=GreeterController(config,users,sessions,policy.Remember(enabled=config.remember),transport,revalidate)
        engine=load_ui(app,controller,policy.ASSETS)
        transport.open()
        return app.exec()
    except (OSError,policy.PolicyError,ValueError,RuntimeError):
        print("Pentad Greeter could not start safely. Use the recovery console and check administrator configuration.",file=sys.stderr)
        return 2
