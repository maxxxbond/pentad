pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "features/system" as System
import "services" as Local
Rectangle {
 id: root
 width: 376; height: 525
 color: Theme.tokens.surface
 property string view: "lighting"
 property alias lighting: lamp
 property bool mockOvernight: false
 property bool mockSafeMode: false
 property bool mockPreview: false
 property int calls: 0
 property string last: ""
 property string picked: ""
 function mark(k){calls++;last=k}
 function appearance(theme) { Theme.resolve({appearance:theme,accent:'#91a780',fontFamily:'Geist',reducedMotion:true}) }
 QtObject {id:common; property var state:({kind:"unavailable"}); property var profileState:({kind:"unavailable"});property bool active:false; property bool safeMode:false;property bool pending:false;property var operation:null
 signal commandFinished(string id,var result); signal profileFinished(string id,var result)
 }
 QtObject {
  id:svc; property var lighting: lamp;
  property bool safeMode:root.mockSafeMode
  property bool preview:root.mockPreview
  property QtObject config: QtObject { property string helperPath: "/fixture/pentad-files.py" }
  property QtObject overnight: QtObject { property bool active:root.mockOvernight; property bool pending:false }
  property var power:common;property var network:common;property var quickSettings:common;property var audio:common;property var session:common
  function text(s,args) { for(const key in (args||{})) s=s.replace("{"+key+"}",args[key]); return s }
 }
 Local.Lighting {id:lamp; objectName:"fixture-lighting-service"; services:svc}
 System.QuickSettingsDetails { id: page; anchors.fill: parent; anchors.margins:12; services:svc; section:root.view; onBackRequested:root.mark("back") }
}
