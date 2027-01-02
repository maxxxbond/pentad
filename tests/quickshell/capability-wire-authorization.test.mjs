import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import * as Rules from '../../quickshell/logic/capabilities.mjs';
import * as Models from '../../quickshell/logic/models.mjs';
import * as AssistantResponse from '../../quickshell/logic/assistant-response.mjs';
import {WorkerClient} from '../../quickshell/logic/worker-protocol.mjs';

const read = p => readFileSync(new URL('../../quickshell/services/'+p, import.meta.url),'utf8');
const qml=read('Capabilities.qml');
const capFns=qml.slice(qml.indexOf('    function registry()'),qml.indexOf('    // Loads the model'))
    + qml.slice(qml.indexOf('    function failure(reason, message)'),qml.indexOf('    Component.onDestruction'));
const workerQml=read('Worker.qml');
const workerFns=workerQml.slice(workerQml.indexOf('    function request(op, payload, callbacks)'),workerQml.indexOf('    function accepts(op)'));
const provider={id:'fixture',kind:'openai-compatible',name:'Fixture',baseUrl:'https://example.invalid/v1',credential:'',credentialEnv:''};
const manifest=()=>({id:'fixture.example',capabilities:['text.translate','llm.chat','image.ocr']});
function setup({ready=false, retire=false, intercept, progress, onWrite}={}) {
    const queue=[],writes=[],events=[],adapterResults=[];
    const Qt={callLater:fn=>queue.push(fn)};
    const drain=()=>{while(queue.length)queue.shift()();};
    const client=new WorkerClient({write:line=>{const message=JSON.parse(line);writes.push(message);if(onWrite&&message.type==='request')onWrite(C,message);}});
    const hello=()=>client.receive(JSON.stringify({type:'hello',protocol:1,worker:'synthetic',ops:['text.translate','llm.chat','image.ocr']}));
    if (ready||retire) { client.started();hello(); }
    if (retire)client.retire();
    const A=vm.createContext({Qt,client,preview:false,previewSerial:0,start:()=>client.started(),update(){}});
    A.root=A;vm.runInContext(workerFns,A);
    const worker={get state(){return client.state;},
        request(op,payload,cb){
            if(intercept)intercept(C);
            return A.request(op,payload,{...cb,onResult:result=>{adapterResults.push(result);cb.onResult(result);}});
        },cancel:id=>A.cancel(id)};
    const C=vm.createContext({
        Rules,Models,AssistantResponse,serial:0,bindingSerial:0,bindings:{},calls:{},preview:false,safeMode:false,
        models:{providers:[provider],roles:{chat:'fixture/model',translate:''},roleOptions:{},privacy:{localOnly:false},grants:{'fixture.example':{remote:true}}},
        Qt,worker,progress(id,data){events.push({event:data.stage,id});if(progress)progress(C,id);},
        partial(){},commandFinished(id,result){events.push({event:'finished',id,result});}
    });
    C.root=C;vm.runInContext(capFns,C);C.attach('fixture',manifest(),false);
    return {C,A,client,events,writes,adapterResults,drain,hello,
        start(name='text.translate'){const input=name==='llm.chat'?{messages:[{role:'user',content:'synthetic'}]}:name==='image.ocr'?{uri:'file:///fixture-not-read.png'}:{text:'synthetic',target:'en'};
            const id=C.call(name,input,{instanceId:'fixture'});drain();return id;},
        replyAll(){for(const w of writes.filter(w=>w.type==='request')){client.receive(JSON.stringify({type:'result',id:w.id,result:{ok:true,value:{}}}));client.receive(JSON.stringify({type:'result',id:w.id,result:{ok:true,value:{}}}));}drain();}
    };
}
function denied(s,id,reason){
    assert.equal(s.writes.filter(w=>w.type==='request').length,0,'no actual wire request');
    const result=s.events.filter(e=>e.event==='finished');
    assert.equal(result.length,1);assert.equal(result[0].id,id);assert.equal(result[0].result.ok,false);assert.equal(result[0].result.reason,reason);
    assert.equal(s.adapterResults.length,1);
    assert.equal(Object.prototype.hasOwnProperty.call(s.adapterResults[0],'notDispatched'),false,'policy denial cannot grant fallback');
    assert.equal(Object.keys(s.C.calls).length,0);
}
test('actual adapter + queued worker control: one request after hello, no guard encoded, one completion',()=>{
    const s=setup();const id=s.start();
    assert.equal(s.writes.length,0);assert.equal(s.client.state,'starting');
    s.hello();s.replyAll();const rows=s.writes.filter(w=>w.type==='request');
    assert.equal(rows.length,1);assert.equal(rows[0].op,'text.translate');
    assert.equal('beforeSend' in rows[0],false);assert.equal('beforeSend' in rows[0].payload,false);
    assert.equal(s.events.filter(e=>e.event==='finished'&&e.id===id).length,1);
});
for (const [label,mutate,reason,name] of [
    ['revoke grant',c=>{c.models.grants={};},'denied'],
    ['safe mode',c=>{c.safeMode=true;},'safe-mode'],
    ['local only',c=>{c.models.privacy.localOnly=true;},'denied'],
    ['preview',c=>{c.preview=true;},'preview'],
    ['detached binding',c=>c.detach('fixture'),'denied'],
    ['rebind identical manifest',c=>{const m=c.bindings.fixture.manifest;c.detach('fixture');c.attach('fixture',m,false);},'denied'],
    ['changed registry provider path',c=>{c.models.providers=[{...provider,baseUrl:'https://example.invalid/v2'}];},'conflict','llm.chat'],
    ['changed registry provider identity',c=>{c.models.providers=[{...provider,id:'other'}];c.models.roles.chat='other/model';},'conflict','llm.chat'],
    ['changed model',c=>{c.models.roles.chat='fixture/other';},'conflict','llm.chat'],
    ['worker replacement',c=>{c.worker={...c.worker};},'conflict'],
]) {
    test(label+' between service acceptance and hello',()=>{
        const s=setup();const id=s.start(name);assert.equal(s.writes.length,0);
        mutate(s.C);s.hello();s.drain();denied(s,id,reason);
    });
}
test('explicit cancel while queued before hello',()=>{
    const s=setup();const id=s.start();s.C.cancel(id);s.hello();s.drain();denied(s,id,'cancelled');
});
test('retirement queue guard rechecks when a subsequent process says hello',()=>{
    const s=setup({retire:true});const id=s.start();assert.equal(s.writes.filter(w=>w.type==='request').length,0);
    s.C.models.grants={};s.client.stopped();s.client.started();s.hello();s.drain();denied(s,id,'denied');
});
test('already-ready transport still checks at actual write; synchronous rejection deferred by Worker wrapper',()=>{
    const s=setup({ready:true,intercept:c=>{c.models.grants={};}});
    const id=s.start();denied(s,id,'denied');assert.equal(s.events[0].event,'started');
});
test('unrelated registry edits while queued do not invalidate unchanged authorized route',()=>{
    const s=setup();const id=s.start();s.C.models.roleOptions.embed={keepAlive:'1s'};s.hello();s.replyAll();
    assert.equal(s.writes.filter(w=>w.type==='request').length,1);
    assert.equal(s.events.filter(e=>e.event==='finished'&&e.id===id&&e.result.ok).length,1);
});
test('local OCR still authorized when queued then safe mode/localOnly enabled; fake URI not opened',()=>{
    const s=setup();const id=s.start('image.ocr');s.C.safeMode=true;s.C.models.privacy.localOnly=true;s.hello();s.replyAll();
    assert.equal(s.writes.filter(w=>w.type==='request').length,1);
    assert.equal(s.events.filter(e=>e.event==='finished'&&e.id===id&&e.result.ok).length,1);
});

for(const restore of [false,true])test('owner-local cancellation with '+(restore?'transient worker replacement then restore':'permanent worker replacement')+' never touches distinct worker with same numeric id',()=>{
    const a=setup(),b=setup();
    const idA=a.start(),idB=b.start();
    assert.equal(a.C.calls[idA].workerId,b.C.calls[idB].workerId);
    const originalA=a.C.worker;
    a.C.worker=b.C.worker;
    a.C.cancel(idA);
    if(restore)a.C.worker=originalA;
    a.hello();b.hello();a.replyAll();b.replyAll();
    denied(a,idA,'cancelled');
    assert.equal(b.writes.filter(w=>w.type==='request').length,1,'foreign request remains queued and dispatches');
    assert.equal(b.writes.filter(w=>w.type==='cancel').length,0,'no foreign cancel wire');
    assert.equal(b.events.filter(e=>e.event==='finished'&&e.id===idB&&e.result.ok).length,1,'foreign request succeeds');
});
test('a failed owner cancellation still permanently marks local intent canceled before queued hello',()=>{
    const s=setup();const id=s.start();
    const original=s.C.worker.cancel;
    s.C.worker.cancel=()=>{throw Error('synthetic unavailable owner');};
    s.C.cancel(id);
    s.C.worker.cancel=original;
    assert.equal(s.C.calls[id].cancelled,true);
    s.hello();s.drain();denied(s,id,'cancelled');
});
test('already-sent cancellation uses original worker once; replacement request with equal id unaffected',()=>{
    const a=setup({ready:true}),b=setup();
    const idA=a.start(),idB=b.start();
    const numeric=a.C.calls[idA].workerId;
    assert.equal(numeric,b.C.calls[idB].workerId);
    assert.equal(a.writes.filter(w=>w.type==='request').length,1);
    a.C.worker=b.C.worker;
    a.C.cancel(idA);a.C.cancel(idA);
    assert.equal(a.writes.filter(w=>w.type==='cancel'&&w.id===numeric).length,1);
    assert.equal(b.writes.filter(w=>w.type==='cancel').length,0);
    a.client.receive(JSON.stringify({type:'result',id:numeric,result:{ok:false,reason:'cancelled',message:'synthetic'}}));
    a.drain();b.hello();b.replyAll();
    assert.equal(a.events.filter(e=>e.event==='finished'&&e.id===idA&&e.result.reason==='cancelled').length,1);
    assert.equal(b.events.filter(e=>e.event==='finished'&&e.id===idB&&e.result.ok).length,1);
});

test('cancellation synchronously during an already-ready write before worker id assignment is forwarded once when assigned',()=>{
    const s=setup({ready:true,onWrite:c=>c.cancel(Object.keys(c.calls)[0])});
    const id=s.start();
    const writes=s.writes.filter(w=>w.type==='request');
    assert.equal(writes.length,1);
    assert.equal(s.writes.filter(w=>w.type==='cancel'&&w.id===writes[0].id).length,1,'post-return cancellation reaches owning worker');
    s.C.cancel(id);
    assert.equal(s.writes.filter(w=>w.type==='cancel').length,1,'repeat cancellation does not duplicate wire cancel');
    s.client.receive(JSON.stringify({type:'result',id:writes[0].id,result:{ok:false,reason:'cancelled',message:'synthetic'}}));
    s.drain();assert.equal(s.events.filter(e=>e.event==='finished'&&e.id===id&&e.result.reason==='cancelled').length,1);
});
