import QtQuick
import qs.theme
import qs.services
import qs.features.sidebar
import "__THREADS_MODULE__" as Threads
import "__JOURNAL_MODULE__" as Journal
import "__I18N_MODULE__" as I18n

// Fixture data only; the rendered sidebar is the repository's SidebarView.
SidebarView {
    id: root
    outputId: "fixture-output"
    readonly property real epoch: Date.now()
    property var catalog: ({})
    property bool longNames: false
    property bool mixedReceipts: false
    function extraReceipts() {
        return !mixedReceipts ? [] : [
            {kind:'change',id:'bar-old-result',label:'Clock placement',state:'applied',before:'Bottom',after:'Top',entries:[]},
            {kind:'change',id:'bar-r1',label:'Revision A',state:'undone',entries:[]},
            {kind:'change',id:'bar-r2',label:'Revision B',state:'undone',entries:[]},
            {kind:'change',id:'bar-r3',label:'Revision C',state:'undone',entries:[]},
            {kind:'change',id:'bar-r4',label:'Revision D',state:'undone',entries:[]},
            {kind:'confirm',id:'bar-error',state:'failed', title:'Open recorder', action:{name:'tools.open',args:{secret:'hidden-secret'}}}
        ];
    }
    property int cancelled: 0
    property int reverted: 0
    property int previews: 0
    property int undoCalls: 0
    property int attachedFiles: 0
    property int linkCount: 0
    function minutes(n) { return epoch - n * 60000; }
    function day(n) { return epoch - n * 86400000; }
    function changeCard(id, label, before, after, ids) {
        return {id:id, kind:'change',state:'applied',label:label,before:before,after:after,entries:ids};
    }
    function receipt(id, n, key, before, after, session, conversation, card) {
        const e = {id:id,at:minutes(n),source:conversation?'assistant':'settings',document:'theme',changes:[{key:key,before:before,after:after}]};
        if(session){e.session=session;e.sessionLabel='Appearance';e.sessionOrdinal=id==='c1'?1:2;}
        if(conversation){e.conversation=conversation;e.card=card;}
        return e;
    }
    function t(source, args){ return I18n.translate(catalog,source,args); }
    services: QtObject {
        id: svc
        property bool safeMode:false
        property bool preview:false
        readonly property var i18n: I18n.translator(root.catalog)
        function text(s,args){return root.t(s,args);}
        function plural(n,one,many,args){return I18n.plural(root.catalog,n,one,many,args);}
        readonly property ToolWorkspace toolWorkspace: ToolWorkspace {}
        readonly property StashController stash: StashController { config: svc.config }
        readonly property QtObject config: QtObject {
            property bool preview:false
            property var documents: ({
                layout: {widgets:[],barTransparent:true,showSeconds:true}, interface:{stashWindow:'overlay'},
                theme: {appearance:'dark',accent:'#3c5d1d',motionStyle:'smooth'},
                changes:{schemaVersion:1,entries:[
                    Object.assign(root.receipt('assistant-2',1440,'showSeconds',false,true,'','desk','desk-2'),{document:'layout'}),
                    Object.assign(root.receipt('assistant-1',15,'barTransparent',false,true,'','bar','bar-2'),{document:'layout'}),
                    root.receipt('c1',10,'accent','#869677','#3c5d1d','s1','',''),
                    root.receipt('c2',9,'motionStyle','jelly','smooth','s1','','')
                ]}
            })
        }
        readonly property QtObject plugins: QtObject {
            property int revision:0
            property var controllers: ({})
            property var catalog: [
                {manifest:{id:'pentad.pdf',name:'PDF tools',allowedSlots:['sidebar-left'],tool:{category:'Documents',execution:'local',keywords:['pdf']}}},
                {manifest:{id:'pentad.json',name:'JSON formatter',allowedSlots:['sidebar-left'],tool:{category:'Data',execution:'local',keywords:['json']}}},
                {manifest:{id:'pentad.chat',name:'Chat',allowedSlots:['sidebar-left'],tool:{category:'AI',execution:'ai',keywords:['assistant']}}}
            ]
            function entryFor(id,slot){return null;}
        }
        readonly property QtObject filePicker: QtObject {
            property bool busy:false
            property var request:null
            function pick(options){request=options;options.done({ok:false});return true;}
        }
        readonly property QtObject shelf: QtObject {
            property bool ready:true
            property bool writable:true
            property var entries:[]
            property var files:({metadata:{}})
            property var downloads:({})
            signal commandFinished(string requestId,var result)
        }
        readonly property QtObject jobs: QtObject {
            property var progress:({running:0.42})
            property var jobs:[
                {id:'j1',state:'done',toolId:'pentad.media', actionId:'media.compress',label:'Compress video',inputs:[{name:'Clip.mp4',uri:'file:///fixture/Clip.mp4',kind:'file'}],outputs:[{name:'Clip.mp4',uri:'file:///fixture/output/Clip.mp4',kind:'file',mimeType:'video/mp4',sizeBytes:6400000}],summary:'6.4 MB',inputBytes:12345678,outputBytes:6400000,finishedAt:root.minutes(5)},
                {id:'running',state:'running',toolId:'pentad.pdf',actionId:'pdf.compress',label:'Compress PDF',inputs:[{name:'Large.pdf',uri:'file:///fixture/Large.pdf',kind:'file'}],outputs:[],summary:'',startedAt:root.minutes(1)}
            ]
            function markSeen(){}
            function cancel(id){if(id!=='running')return false;root.cancelled++;jobs=jobs.filter(j=>j.id!==id);return true;}
            function retry(id){}
            function remove(id){}
        }
        readonly property QtObject changeJournal: QtObject {
            property bool active:true
            property bool undoPending:false
            signal undoFinished(string token,var result)
            function undo(ids,token){root.undoCalls++;return true;}
            function sessionPreview(ids,sessionId){
                root.previews++;
                const plan=Journal.sessionPlan(svc.config.documents.changes,ids,sessionId,svc.config.documents);
                return {ok:plan.ok,reason:plan.reason,sessionId:sessionId,entries:plan.entries,ids:plan.ids,revisions:{theme:'fixture-revision'},generations:{theme:0}};
            }
            function undoSession(preview,token){
                root.reverted++;
                const d=svc.config.documents;
                const plan=Journal.sessionPlan(d.changes,preview.ids,preview.sessionId,d);
                const next=Object.assign({},d);
                for(const step of plan.steps)next[step.document]=step.after;
                next.changes=Journal.markUndone(d.changes,plan.ids,Date.now());
                svc.config.documents=next;
                Qt.callLater(()=>undoFinished(token,{ok:true,reason:'',undone:preview.ids}));
                return true;
            }
        }
        readonly property QtObject modelSettings: QtObject {
            readonly property var document: ({providers:[{id:'local',kind:'ollama',name:'Ollama',baseUrl:'http://127.0.0.1:11434'}],roles:{chat:'local/qwen3:8b'}})
            readonly property var lists: ({local:{models:[{name:'qwen3:8b',sizeBytes:5200000000}]}})
            property bool busy:false
        }
        readonly property QtObject assistant: QtObject {
            property bool active:true
            readonly property var threads:Threads.threadRows(conversations,busy,root.t)
            property var conversations:({
                bar:{id:'bar',tainted:false,started:root.minutes(15),updated:root.minutes(12),items:[{kind:'user',id:'bar-1',text:root.longNames?'Make the fully transparent system bar with an intentionally very long title for a narrow screen':'Make the bar transparent'},root.changeCard('bar-2','Bar background','Filled','Transparent',['assistant-1']),{kind:'assistant',id:'bar-3',text:'Done. Popovers are still opaque.'}].concat(root.extraReceipts())},
                clock:{id:'clock',tainted:false,parentId:'bar',parentCutoff:'bar-1',started:root.minutes(14),updated:root.minutes(13),items:[{kind:'user',id:'clock-1',text:'Keep popovers opaque'},{kind:'assistant',id:'clock-2',text:'Popovers are still opaque.'}]},
                desk:{id:'desk',tainted:false,started:root.day(1),updated:root.day(1),items:[{kind:'user',id:'desk-1',text:'Set up my workspace'},root.changeCard('desk-2','Seconds in clock',false,true,['assistant-2'])]}
            })
            property var replyDrafts:({})
            property var busy:({})
            function modelReady(){return true;}
            function canForget(){return false;}
            function canBranch(id){return Threads.canBranch(conversations[id],!!busy[id]);}
            function rememberReply(id,text,outside){replyDrafts=Object.assign({},replyDrafts,{[id]:{text,outside}});}
            readonly property QtObject toolRunner: QtObject {
                property bool available:true
                property var attachments:({})
                property var draftLinks:({})
                readonly property var filePicker:svc.filePicker
                function draftKey(id){return id||'draft';}
                function pickDraftFiles(id,out,done){root.attachedFiles++;done('cancelled');return true;}
                function addDraftLink(id,link){root.linkCount++;draftLinks=Object.assign({},draftLinks,{[draftKey(id)]:[link]});return 'added';}
            }
        }
    }
    property var tints: []
    Component {id:tintOverride; QtObject{
        required property var icon
        required property string raster
        property Binding plain: Binding {target:icon;property:'symbolic';value:false}
        property Binding image: Binding {target:icon;property:'source';value:raster}
    }}
    function tint(icon,raster){tints.push(tintOverride.createObject(root,{icon:icon,raster:raster}));}
    function clearTints(){for(const b of tints)b.destroy();tints=[];}
    Component.onCompleted: Theme.resolve({appearance:'dark',accent:'#869677',fontFamily:'Geist',reducedMotion:true})
}
