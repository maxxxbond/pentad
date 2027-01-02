import QtQuick
import Quickshell
import "../services" as Native
import "../logic/worker-protocol.mjs" as Protocol

// Real QML Capabilities + Worker wrappers and actual JS WorkerClient. The client is put into
// starting state before every call, so Worker.request never launches a resident process.
// Wire transport, hello and reply are in-memory only. No actual provider, file or credentials.
ShellRoot {
    id: root
    property int step: -1
    property string activeId: ""
    property var checks: []
    property var manifest: ({id:"fixture.example",version:"1.0",capabilities:["text.translate","llm.chat"]})
    readonly property var cases: [
        ["control", "", 1, true],
        ["safe-before", "safe-mode", 0, false],
        ["revoke-before", "denied", 0, false],
        ["privacy-before", "denied", 0, false],
        ["revoke-in-started", "denied", 0, true],
        ["privacy-in-started", "denied", 0, true],
        ["cancel-in-started", "cancelled", 0, true],
        ["route-before", "conflict", 0, false],
        ["route-in-started", "conflict", 0, true],
        ["rebind-before", "denied", 0, false],
        ["shared-reference", "", 1, true],
        ["revoke-queued", "denied", 0, true],
        ["privacy-queued", "denied", 0, true],
        ["safe-queued", "safe-mode", 0, true],
        ["cancel-queued", "cancelled", 0, true],
        ["route-queued", "conflict", 0, true],
        ["rebind-queued", "denied", 0, true],
        ["replace-cancel-queued", "cancelled", 0, true],
        ["restore-cancel-queued", "cancelled", 0, true]
    ]
    property int startedCount: 0
    property int resultCount: 0
    property int requestWrites: 0
    property bool processStartedUnexpectedly: false
    property bool wireLeakedGuard: false
    property QtObject foreignWorker: QtObject {
        readonly property string state: "ready"
        property int cancelCount: 0
        function cancel(id) { cancelCount++; }
    }
    function newClient() {
        const client=new Protocol.WorkerClient({write: line => root.recordWire(line)});
        client.started();
        return client;
    }
    function recordWire(line) {
        const record=JSON.parse(line);
        if (record.type!=="request") return;
        requestWrites++;
        if (Object.prototype.hasOwnProperty.call(record,"beforeSend")
                || Object.prototype.hasOwnProperty.call(record.payload,"beforeSend"))
            wireLeakedGuard=true;
        const client=shellWorker.client;
        const reply=JSON.stringify({type:"result",id:record.id,result:{ok:true,value:{}}});
        Qt.callLater(() => { client.receive(reply);client.receive(reply); });
    }
    property Native.Worker shellWorker: Native.Worker {
        helperPath: "/nonexistent-pentad-synthetic-fixture-do-not-start"
        client: root.newClient()
        onProcessStartedChanged: if (processStarted) root.processStartedUnexpectedly=true
    }
    function modelDocument() {
        return {
            providers:[{id:"fixture",kind:"openai-compatible",name:"Fixture",baseUrl:"https://example.invalid/v1",credential:"",credentialEnv:""}],
            roles:{chat:"fixture/model",translate:""},roleOptions:{},privacy:{localOnly:false},grants:{"fixture.example":{remote:true}}
        };
    }
    property Native.Capabilities service: Native.Capabilities {
        worker: root.shellWorker
        onProgress: function(id,data) {
            if (id!==root.activeId || data.stage!=="started") return;
            root.startedCount++;
            const name=root.cases[root.step][0];
            if (name.endsWith("-in-started")) root.mutate(name,id);
        }
        onCommandFinished: function(id,result) {
            if (id!==root.activeId) return;
            root.resultCount++;
            const stepAtResult=root.step;
            const row=root.cases[stepAtResult];
            Qt.callLater(() => {
                if (root.step!==stepAtResult) return;
                root.checks.push({name:row[0],passed:root.resultCount===1 && root.requestWrites===row[2]
                    && root.startedCount===(row[3]?1:0) && !root.processStartedUnexpectedly && !root.wireLeakedGuard
                    && !root.shellWorker.worker.running && root.foreignWorker.cancelCount===0
                    && (row[1]?result.ok===false&&result.reason===row[1]:result.ok===true),
                    detail:JSON.stringify({result:result,writes:root.requestWrites,started:root.startedCount})});
                root.nextCase();
            });
        }
    }
    function mutate(name,id) {
        if (name.startsWith("safe")) service.safeMode=true;
        if (name.startsWith("revoke")) service.models=Object.assign({},service.models,{grants:{}});
        if (name.startsWith("privacy")) service.models=Object.assign({},service.models,{privacy:{localOnly:true}});
        if (name.startsWith("cancel")) service.cancel(id);
        if (name.startsWith("replace-cancel") || name.startsWith("restore-cancel")) {
            service.worker=foreignWorker;
            service.cancel(id);
            if (name.startsWith("restore-cancel")) service.worker=shellWorker;
        }
        if (name.startsWith("route")) service.models=Object.assign({},service.models,{roles:{chat:"fixture/other",translate:""}});
        if (name.startsWith("rebind")) {
            service.detach("fixture");service.attach("fixture",root.manifest,false);
        }
        if (name==="shared-reference") {
            service.attach("fixture",root.manifest,false);service.detach("fixture");
        }
    }
    function nextCase() {
        step++;
        if (step>=cases.length) {
            console.log("PENTAD_TEST "+JSON.stringify({status:checks.length===cases.length+1&&checks.every(c=>c.passed)?"pass":"fail",checks:checks}));
            Qt.quit();return;
        }
        service.worker=shellWorker;foreignWorker.cancelCount=0;
        service.bindings={};service.safeMode=false;service.models=modelDocument();service.attach("fixture",manifest,false);
        shellWorker.client=newClient();shellWorker.update();
        startedCount=0;resultCount=0;requestWrites=0;
        const name=cases[step][0], caseStep=step, client=shellWorker.client;
        activeId=name.startsWith("route")
            ? service.call("llm.chat",{messages:[{role:"user",content:"synthetic"}]},{instanceId:"fixture"})
            : service.call("text.translate",{text:"synthetic",target:"en"},{instanceId:"fixture"});
        if (!name.endsWith("-in-started")&&!name.endsWith("-queued")) mutate(name,activeId);
        // call() scheduled dispatch first. No resident process: we manually deliver hello only
        // after the service's deferred acceptance and optional queued policy mutation.
        Qt.callLater(() => {
            if (root.step!==caseStep) return;
            if (name.endsWith("-queued")) root.mutate(name,root.activeId);
            client.receive(JSON.stringify({type:"hello",protocol:1,worker:"synthetic",ops:["text.translate","llm.chat"]}));
            root.shellWorker.update();
        });
    }
    Timer {
        interval:50;running:true
        onTriggered: {
            root.checks.push({name:"stopped-process-refuses-transport-write",
                passed:!root.shellWorker.worker.running && root.shellWorker.writeLine("synthetic-not-sent")===false});
            root.nextCase();
        }
    }
    Timer { interval:10000;running:true;onTriggered:{
        console.log("PENTAD_TEST "+JSON.stringify({status:"fail",checks:root.checks,detail:"fixture timeout"}));Qt.quit();
    } }
}
