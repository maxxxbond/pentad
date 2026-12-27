pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "features/notifications"
import "features/settings"
import "services"
import "logic/config.mjs" as Config
import "logic/hotkeys.mjs" as Keys
import "logic/self-check.mjs" as Check

Rectangle {
    id: root
    width: 760; height: 610; color: Theme.tokens.surface
    property bool after: false
    property var record: ({key:'prior',wireId:null,app:'Pentad',title:'',body:'',actions:[],repeat:1,urgency:'normal',receivedAt:Date.now(),icon:'',image:'',reply:null,desktopEntry:'',category:''})
    readonly property bool settingsOpen: settings.open
    property int saves: 0
    readonly property string target: settings.shortcutRequest
    readonly property string page: settings.pageId
    readonly property var commandLog: bridge.log()
    function t(source, args) { return String(source).replace(/\{(\w+)\}/g, (_, key) => args ? String(args[key]) : ''); }
    function begin() {
        const issue = selfCheck.issues.find(issue => issue.action === 'screenshot-edit');
        const note = Check.notice([issue], t);
        if (!after) { record=Object.assign({},record,{title:'Super+Shift+S does not reach Pentad',body:note.body}); return; }
        selfCheck.announce();
        record=notifications.state.history.find(item=>item.localKey==='selfcheck:key:screenshot-edit');
    }
    function activeNotice() {return notifications.state.history.some(item=>item.localKey==='selfcheck:key:screenshot-edit');}
    function persistedNotice() {return notifications.controller.archive().records.some(item=>item.localKey || item.title==='Screenshot shortcut in use');}
    function readStatus() {return hotkeys.status['screenshot-edit'].state;}
    function overrideMessage() {return hotkeys.overrideMessages['screenshot-edit']||'';}
    function hasRecovery() {return !!hotkeys.recoveryFor('screenshot-edit');}
    function savedRecovery() {return !!(config.documents.hotkeys.takeoverRecovery||{})['screenshot-edit'];}
    function refreshOriginal() {bridge.restoreOriginal();hotkeys.read();}
    function configReload() {bridge.restoreOriginal();compositor.rawEvent({name:'configreloaded'});}

    function syncCheck() {selfCheck.announce();}
    function restoreConflict() {
        // A later compositor reload occupied the new key; the protected choice
        // must not remove it. Only the fake transport changes its response.
        bridge.occupy();hotkeys.read();
    }
    QtObject {
        id: config
        property bool settled:true
        property bool preview:false
        property string helperPath: ''
        property string configRoot:'/fixture'
        property var documents: Object.assign({},Config.defaults,{interface:Object.assign({},Config.defaults.interface,{welcomed:true}),notifications:{schemaVersion:1,dnd:false,records:[]}})
        property var documentStates: ({notifications:{kind:'ready'},theme:{kind:'ready'},layout:{kind:'ready'},interface:{kind:'ready'},hotkeys:{kind:'ready'}})
        property var revisions: ({interface:'fixture',theme:'fixture',layout:'fixture',hotkeys:'fixture'})
        property int serial:0
        signal commandFinished(string id,var result)
        signal documentChanged(string name)
        function save(name,value) {
            const id='save-'+(++serial);let docs=Object.assign({},documents);docs[name]=value;documents=docs;
            if(name==='hotkeys') root.saves++;
            documentChanged(name);Qt.callLater(()=>commandFinished(id,{ok:true}));return id;
        }
    }
    QtObject {
        id: compositor
        property var capabilities: ({runtimeConfig:true,desktop:true,globalShortcuts:true,windowCapture:false})
        property bool usingLua:bridge.usingLua()
        property string kind:'hyprland'
        signal rawEvent(var event)
    }
    Notifications {id: notifications;config:config}
    Hotkeys {id:hotkeys;config:config;compositor:compositor;settings:settings}
    SettingsController {id:settings;services:bundle}
    SelfCheck {id:selfCheck;services:bundle;reply:Check.parseReply({ok:true,missing:{},canInstall:false})}
    QtObject {
        id: bundle
        property bool preview:false
        property bool safeMode:false
        property var config:config
        property var settings:settings
        property var hotkeys:hotkeys
        property var notifications:notifications
        property var selfCheck:selfCheck
        property var compositor:compositor
        property var hyprland:null
        property var i18n:null
        property var inputSettings:null
        property var gameMode:null
        function text(s,args) {return root.t(s,args);}
        function plural(count,one,other,args){return root.t(count===1?one:other,Object.assign({count:count},args||{}));}
    }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y:36; width:360; spacing:12; visible: !root.settingsOpen
        PentadText {text:'Notifications';role:'title';color:Theme.tokens.text}
        NotificationCard {id:card;objectName:'fixture-notice';width:parent.width;services:bundle;record:root.record}
    }
    Item {
        anchors.fill:parent; anchors.margins:36;visible:root.settingsOpen
        Column {
            anchors.fill:parent;spacing:16
            PentadText { text:'Shortcuts';role:'title';color:Theme.tokens.text }
            PentadText { text:'Capture';role:'section';color:Theme.tokens.text }
            Flickable {width:parent.width;height:480;clip:true;contentHeight:fields.height
                function reveal(item) {contentY=Math.max(0, Math.min(item.y,contentHeight-height));}
                SettingsHotkeys {id:fields;width:parent.width;height:implicitHeight;services:bundle;group:'capture'}
            }
        }
    }
    Component.onCompleted: {
        Theme.resolve(Object.assign({}, Theme.config, {accent:'#67894E',reducedMotion:true}));
        const binds=[{modmask:65,key:'S',dispatcher:'HL.Dispatcher(exec_cmd)',arg:'12'},
            {modmask:64,key:'K',dispatcher:'exec',arg:'kitty',description:'Terminal'}];
        for (const action of hotkeys.actions) {
            const key=hotkeys.keyFor(action.id);
            if (!key || action.id==='screenshot-edit') continue;
            const encoded=Keys.hyprKeys(key); if (!encoded) continue;
            const bits={SUPER:64,CTRL:4,ALT:8,SHIFT:1};
            binds.push({modmask:encoded.mods.reduce((n,m)=>n|bits[m],0),key:encoded.key,dispatcher:'global',arg:'pentad:'+action.id});
        }
        bridge.seed(JSON.stringify(binds));
    }
}
