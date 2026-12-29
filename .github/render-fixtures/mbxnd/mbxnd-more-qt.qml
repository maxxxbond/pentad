import QtQuick
import qs.theme
import qs.components
import qs.features.ring
import qs.features.system
import qs.features.gamecapture
import '../logic/ring.mjs' as Ring
import '../logic/hotkeys.mjs' as Hotkeys
import '../logic/i18n.mjs' as I18n

// A render-only fixture: actual released components, packaged wallpaper, synthetic public-safe data.
Rectangle {
 id: root
 property int step: 0
 property var checks: []
 property bool waiting: false
 Component.onCompleted: Theme.config = ({appearance:'dark',accent:'#869677',fontFamily:'Geist',reducedMotion:true})
 property QtObject fixtureServices: QtObject {
   function text(source,args) { return I18n.english.text(source,args) }
   function plural(count,one,other,args) { return I18n.english.plural(count,one,other,args) }
   property var hotkeys: ({ keyFor: function(id) { return Hotkeys.ACTIONS.find(a => a.id === id)?.defaultKeys || '' } })
   property QtObject network: QtObject {
     property bool active: true
     property bool safeMode: false
     property bool preview: false
     property bool rescanning: false
     property var operation: null
     property var state: ({kind:'ready',value:{label:'Studio Wi-Fi',primary:'wifi',connected:true,connectivity:'full',wifiEnabled:true,wifiHardwareEnabled:true,wifiScanEnabled:false,
        devices:[{name:'wlan0',type:'wifi',connected:true}], accessPoints:[
        {name:'Studio Wi-Fi',connected:true,security:'wpa2',signal:82,bars:4,device:'wlan0',known:true},
        {name:'Studio Guest',connected:false,security:'wpa2',signal:70,bars:3,device:'wlan0',known:true},
        {name:'Workshop',connected:false,security:'wpa2',signal:51,bars:2,device:'wlan0',known:false},
        {name:'Cafe Wi-Fi',connected:false,security:'open',signal:30,bars:1,device:'wlan0',known:false}]}})
     signal commandFinished(string id,var result)
     function setScanOwner(owner,on) {}
   }
   property QtObject networkSettings: QtObject {
     property var status: ({devices:[{id:'wlan0',kind:'wifi',state:'connected',ipv4:['192.0.2.42/24'],ipv6:['2001:db8::42/64'],gateway4:'192.0.2.1',dns:['192.0.2.1'],hwaddr:'02:00:00:00:00:42'}]})
     function acquire() {}
     function release() {}
     signal commandFinished(string id,var result)
   }
   property QtObject privateNetworks: QtObject {
     property bool preview: false
     property bool safeMode: false
     property bool reading: false
     property bool checking: false
     property var failure: null
     property string busy: ''
     property var status: ({tailscale:{state:'running',active:true,tailnet:'example.net',name:'studio',ip:'100.64.1.12',exitNode:'100.64.1.20',peerCount:4,online:3,
       peers:[{name:'home-nas',ip:'100.64.1.20',online:true,direct:true,relay:'',exitNode:true,exitOption:true,os:'linux'},
         {name:'phone',ip:'100.64.1.21',online:true,direct:true,relay:'',exitNode:false,exitOption:false,os:'android'},
         {name:'laptop',ip:'100.64.1.22',online:true,direct:false,relay:'fra',exitNode:false,exitOption:false,os:'windows'},
         {name:'workstation',ip:'100.64.1.23',online:false,lastSeen:'',exitNode:false,exitOption:false,os:'linux'}]},mullvad:{state:'off',active:false}})
     property var checkResult: ({steps:[{id:'link',kind:'wifi',state:'ok',rate:866,signal:82},{id:'router',state:'ok',ms:2.4},{id:'dns',state:'ok',ms:14},{id:'internet',state:'ok',connectivity:'full'},{id:'tailscale',state:'warn',direct:0,relayed:2}]})
     function acquire(owner) {}
     function release(owner) {}
     function check() {}
     function copyText(value,done) { if (done) done(false) }
   }
   property QtObject quickSettings: QtObject {
     property bool safeMode: false
     property string errorSetting: ''
     property string error: ''
     property var state: ({kind:'ready',value:{busy:false,vpns:[{uuid:'office',name:'Office (WireGuard)',kind:'nm',active:false,detail:'WireGuard'}]}})
   }
   property var desktop: null
   property var audio: null
   property QtObject gameMode: QtObject {
     property var pickedGame: ({title:'Sample game'})
     property bool playing: true
     property bool pickedOnScreen: true
     property int pickedElapsed: 2760
     property var audioGames: []
   }
   property QtObject gameHub: QtObject {
     property var downloadActivity: null
     property string reelState: 'idle'
     property var lastDeath: null
   }
   property QtObject instantReplay: QtObject {
     property var settings: ({seconds:120})
     property bool enabled:true
     property bool gameOpen:true
     property bool available:true
     property bool active:true
     property bool failed:false
     property bool recording:false
     property bool saving:false
     property double recordingSince:0
     property double overlayOpenedAt:Date.now()
     property double startedAt:overlayOpenedAt-135000
     property int bufferBytes:36700160
     property string bufferStorage:'ram'
     property bool gameSkipped:false
     property string frameDirectory:''
     property var bufferMarks: []
     function refreshMoments() {}
   }
 }
  Item {
   id: frame
   anchors.fill: parent
   Image { anchors.fill:parent;source:Qt.resolvedUrl('../assets/wallpapers/emerald.jpg');fillMode:Image.PreserveAspectCrop }
   Rectangle { anchors.fill:parent;color:'#66000000' }
   Loader {
    anchors.fill:parent;active:root.step===0
    sourceComponent: RingView {
     services:root.fixtureServices;slots:Ring.DEFAULT_SLOTS;actions:Hotkeys.ACTIONS;choice:({slot:1,sub:2,group:1})
     centre:Qt.point(width*.44,height*.52);scale:1.55;shown:true
    }
   }
   Loader {
    anchors.fill:parent;active:root.step===1
    sourceComponent: Item {
     Row {
      anchors.centerIn:parent;spacing:16
      component Card: Rectangle {
       property string title:''
       width:385;height:640;radius:Metrics.radiusLarge;color:Theme.tokens.surface
       default property alias body:content.data
       Column { anchors.fill:parent;anchors.margins:16;spacing:12
         PentadText {text:parent.parent.title;role:'section';color:Theme.tokens.textStrong}
         Column {id:content;width:parent.width;spacing:8}
       }
      }
      Card {title:'Wi-Fi';NetworkControls { width:parent.width;services:root.fixtureServices;selectorMode:true;instrument:true;autoScanOnOpen:false } }
      Card {title:'Network details';NetworkDetailsPage {width:parent.width;services:root.fixtureServices} }
      Card {title:'VPN';PrivateNetworkPage {width:parent.width;services:root.fixtureServices} }
     }
    }
   }
   Loader {
    anchors.fill:parent;anchors.margins:42;active:root.step===2
    sourceComponent: GameHubNow {objectName:'actual-game-replay';services:root.fixtureServices;presented:false;compact:false;now:root.fixtureServices.instantReplay.overlayOpenedAt}
   }
  }
}
