"""Actual production LockSurface reference, isolated Qt fixture; no real lock or PAM."""
import os,tempfile
from pathlib import Path
from PySide6.QtCore import QUrl,qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
from chat_v4_qt import shims,rasterize
ROOT=Path(__file__).resolve().parents[2]
def main():
    app=QGuiApplication([]);warn=[]
    qInstallMessageHandler(lambda level,context,text:warn.append(text) if "file:" in text else None)
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td);imports=tmp/"imports";imports.mkdir()
        (imports/"qs").symlink_to(ROOT/"quickshell",target_is_directory=True)
        shims(imports)
        qs=imports/"Quickshell"
        with (qs/"qmldir").open("a") as out:out.write("SystemClock 1.0 SystemClock.qml\n")
        (qs/"SystemClock.qml").write_text('''import QtQuick
QtObject { enum Precision { Minutes } property int precision; property date date: new Date() }
''')
        fixture=tmp/"fixture.qml"
        fixture.write_text('''import QtQuick
import QtQuick.Shapes
import qs.theme
import qs.features.lock
Rectangle {
    width:1280;height:800;color:Theme.tokens.surface
    Component.onCompleted: Theme.resolve({appearance:"dark",accent:"#869677",fontFamily:"Geist",reducedMotion:true})
    QtObject {
        id:ctx
        property string userName:"Demo user"
        property var locale:Qt.locale("C.UTF-8")
        property string layout:"DE"
        property bool capsLock:false
        property bool hasFace:false
        property string facePath:""
        property var power:({suspend:false,reboot:true,poweroff:true})
        function wallpaperFor(output){return "WALLPAPER"}
        function text(source,args){return source}
        function plural(count,singular,plural){return count===1?singular:plural}
        function refreshLayout(){}
        function runPower(action){throw Error("fixture must not run power")}
    }
    QtObject {
        id:auth
        property var state:({notice:"",prompt:"",pamError:false,promptVisible:false})
        property bool banned:false
        property real banUntil:0
        property real banLeft:0
        property int triesLeft:-1
        property int attempts:0
        property bool unlockedState:false
        property bool busy:false
        property bool asking:false
        property string draft:""
        signal unlocked()
        function submit(s){throw Error("fixture cannot authenticate")}
        function cancel(){}
        function noticeText(){return ""}
    }
    LockSurface {id:surface;anchors.fill:parent;context:ctx;auth:auth}
    // Offscreen software cannot render the shell's shader masks or blur. Keep the
    // real component geometry, text, controls and palette; use the underlying
    // wallpaper, and Qt's geometry renderer instead of the GPU curve/mask path.
    function softwareCompatibility(item) {
        if(item.clipContent!==undefined && item.contour!==undefined){
            item.clipContent=false;item.castsShadow=false;
        }
        if(item.preferredRendererType!==undefined)item.preferredRendererType=Shape.GeometryRenderer;
        if(item.blurEnabled===true)item.visible=false;
        if(item.source!==undefined && String(item.source).indexOf("emerald.jpg")>=0)item.visible=true;
        if(item.children!==undefined)for(let child of item.children)softwareCompatibility(child);
    }
    function tint(icon,uri){icon.source=uri;icon.symbolic=false}
    Timer {interval:1300;running:true;onTriggered:softwareCompatibility(surface)}
    Text {anchors.left:parent.left;anchors.leftMargin:16;anchors.bottom:parent.bottom;anchors.bottomMargin:12;text:"REFERENCE · actual LockSurface / shader effects disabled";font.family:"Geist";font.pixelSize:12;color:Theme.tokens.textMuted}
}
'''.replace("WALLPAPER",str(ROOT/"quickshell/assets/wallpapers/emerald.jpg")))
        view=QQuickView();view.engine().addImportPath(str(imports));view.setSource(QUrl.fromLocalFile(str(fixture)))
        assert view.status()==QQuickView.Status.Ready,[e.toString() for e in view.errors()]
        view.show();QTest.qWait(1700)
        rasterize(view.rootObject(),view.contentItem());QTest.qWait(100)
        proof=Path(os.environ["GREETER_PROOF"])
        assert view.grabWindow().save(str(proof/"09-pentad-lock-reference.png"))
        view.close();QTest.qWait(30)
    assert not warn,warn
    print("Actual Pentad LockSurface rendered isolated in Qt; SystemClock/PAM/power simulated, GPU shader effects disabled")
if __name__=="__main__":main()
