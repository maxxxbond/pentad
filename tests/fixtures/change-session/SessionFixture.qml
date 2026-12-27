import QtQuick
import "../../../quickshell/logic/change-journal.mjs" as Journal
import "../../../quickshell/logic/config.mjs" as Rules
import "../../../quickshell/logic/settings-catalog.mjs" as Catalog
import "../../../quickshell/services" as Services

QtObject {
    id: root
    property int phase: 0
    property var ids: []
    property string failure: ''
    property int failures: 0
    property var initial: JSON.parse(JSON.stringify(Rules.defaults.theme))
    property var config: QtObject {
        property var documents: ({})
        property var revisions: ({ changes: 'j0', theme: 't0' })
        property var generations: ({ changes: 1, theme: 1 })
        property var documentStates: ({ changes: {kind:'ready'}, theme:{kind:'ready'} })
        property var writing: ({})
        property int serial: 0
        property int themeWrites: 0
        property var writes: []
        property var metas: []
        signal documentSaved(string name, var before, var after, var meta)
        signal commandFinished(string requestId, var result)
        function save(name, value, revision, meta) {
            const id = 'save-' + ++serial;
            const old = documents[name];
            writes = writes.concat([name]);
            if (name === 'theme') { ++themeWrites; metas = metas.concat([meta]); }
            Qt.callLater(() => {
                if (revision !== undefined && revisions[name] !== revision ||
                    name === 'theme' && root.failure === 'second-write' && themeWrites === 2) {
                    commandFinished(id,{ok:false,reason:'conflict'}); return;
                }
                documents = Object.assign({},documents,{[name]:value});
                revisions = Object.assign({},revisions,{[name]:id});
                generations = Object.assign({},generations,{[name]:(generations[name]||0)+1});
                documentSaved(name,old,value,meta);
                commandFinished(id,{ok:true,revision:id});
            });
            return id;
        }
        function reload(name) {
            const id = 'reload-' + ++serial;
            generations = Object.assign({},generations,{[name]:(generations[name]||0)+1});
            Qt.callLater(() => commandFinished(id,{ok:true}));
            return id;
        }
    }
    property Services.ChangeJournal journal: Services.ChangeJournal {
        config: root.config
        preview: false
        safeMode: false
        onUndoFinished: (token,result) => root.finished(token,result)
    }
    property Services.SettingsController controller: Services.SettingsController {
        services: ({config: root.config})
    }
    property Connections controllerTest: Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (root.phase >= 3 && root.phase <= 6 && id === root.controllerRequest)
                Qt.callLater(root.controllerStep);
        }
    }
    property string controllerRequest: ''
    property var accentItem: Catalog.pages.find(page=>page.id==='appearance').sections.find(section=>section.id==='colors').items.find(item=>item.key==='accent')
    function controllerStep() {
        if (phase===3) {
            check(config.metas[0]===null || config.metas[0]===undefined,'closed settings created a visit');
            controller.openPage('appearance');
            phase=4;
            controllerRequest = controller.commit(accentItem,'#112233');
        } else if (phase===4) {
            check(config.metas[1].sessionOrdinal===1 && !!config.metas[1].session, 'first explicit visit not recorded');
            phase=5;
            controllerRequest = controller.commit(accentItem,'#223344');
        } else if (phase===5) {
            check(config.metas[1].session===config.metas[2].session && config.metas[2].sessionOrdinal===2,'second explicit save not grouped');
            controller.close();
            controller.openPage('appearance');
            phase=6;
            controllerRequest = controller.commit(accentItem,'#334455');
        } else {
            check(config.metas[3].session!==config.metas[2].session && config.metas[3].sessionOrdinal===1,'new Settings visit did not rotate');
            console.log('SESSION_FIXTURE '+(failures?'FAIL':'PASS'));
            Qt.exit(failures?1:0);
        }
        check(!!controllerRequest,'controller refused commit');
    }
    function check(condition, message) {
        if (condition) return true;
        ++failures;
        console.error(message);
        return false;
    }
    function prepare() {
        const a = Object.assign({},initial,{accent:'#112233'});
        const b = Object.assign({},a,{accent:'#223344'});
        const first = Journal.recordSave(null,'theme',initial,a,{source:'settings',session:'visit-1',sessionOrdinal:1},1000);
        const second = Journal.recordSave(first.journal,'theme',a,b,{source:'settings',session:'visit-1',sessionOrdinal:2},1001);
        config.documents = {theme:b, changes:second.journal};
        config.revisions = {theme:'t0',changes:'j0'};
        config.generations = {theme:1,changes:1};
        config.themeWrites = 0;
        config.writes = [];
        ids = [first.entry.id,second.entry.id];
    }
    function begin() {
        prepare();
        const receipt = journal.sessionPreview(ids,'visit-1');
        check(receipt.ok, 'preview refused:'+JSON.stringify(receipt));
        check(config.themeWrites===0, 'preview wrote');
        if (phase===0) {
            config.revisions = {theme:'other',changes:'j0'};
            check(!journal.undoSession(receipt,'stale'), 'stale preview accepted');
        } else {
            failure = phase===2?'second-write':'';
            check(journal.undoSession(receipt,'run'), 'valid preview rejected');
        }
    }
    function finished(token,result) {
        if (phase===0) {
            check(!result.ok && config.themeWrites===0,'stale preview changed disk');
        } else if (phase===1) {
            check(result.ok && result.undone.length===2, 'successful result:'+JSON.stringify(result));
            check(config.themeWrites===2 && config.documents.theme.accent===initial.accent,'wrong write order');
            check(config.documents.changes.entries.filter(e=>!!e.undone).length===2,'missing persistent undo marks');
        } else {
            check(!result.ok && result.undone.length===1 && result.partial.length===1,'partial result:'+JSON.stringify(result));
            check(config.documents.theme.accent==='#112233','failing write overwritten');
            check(config.documents.changes.entries.filter(e=>!!e.undone).length===1,'partial marker mismatch');
        }
        if (++phase>2) {
            config.themeWrites=0;
            config.metas=[];
            failure='';
            controllerRequest=controller.commit(accentItem,'#445566');
            check(!!controllerRequest,'closed controller refused fixture commit');
        } else Qt.callLater(begin);
    }
    Component.onCompleted: Qt.callLater(begin)
}
