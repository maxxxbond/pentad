import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import * as Rules from '../../quickshell/logic/capabilities.mjs';
import * as Models from '../../quickshell/logic/models.mjs';
import * as AssistantResponse from '../../quickshell/logic/assistant-response.mjs';

// Execute actual service functions (same extraction approach as independent red reproduction),
// current production rules and registry, with only the event loop, worker and signal handlers faked.
const qml=readFileSync(new URL('../../quickshell/services/Capabilities.qml',import.meta.url),'utf8');
const functions=qml.slice(qml.indexOf('    function registry()'),qml.indexOf('    // Loads the model'))
    + qml.slice(qml.indexOf('    function failure(reason, message)'),qml.indexOf('    Component.onDestruction'));
const provider = {id:'one',kind:'openai-compatible',name:'Fixture provider',baseUrl:'https://example.invalid/v1',credential:'',credentialEnv:''};
const fixtureManifest = () => ({id:'fixture.example',version:'1.0.0',capabilities:['text.translate','llm.chat','image.ocr']});
const opts = () => ({instanceId:'fixture'});
const chat = () => ({messages:[{role:'user',content:'synthetic only'}]});
const translation = () => ({text:'synthetic only',target:'en'});
function fixture({builtin=false, manifest=fixtureManifest(), models, onStarted, fakeRecover}={}) {
    const queue=[],requests=[],events=[];
    const context=vm.createContext({
        Rules,Models,AssistantResponse,
        serial:0,bindingSerial:0,bindings:{},calls:{},preview:false,safeMode:false,
        models:models || {providers:[provider],roles:{chat:'one/model',translate:''},roleOptions:{},privacy:{localOnly:false},grants:{'fixture.example':{remote:true}}},
        Qt:{callLater:fn=>queue.push(fn)},
        worker:{state:'ready',request(op,payload,callbacks){
            requests.push({op,payload});queue.push(()=>{callbacks.onResult({ok:true,value:{}}); callbacks.onResult({ok:true,value:{}});});
            return requests.length;
        },cancel(){},recover(){if(fakeRecover)fakeRecover(context);}},
        progress(id,data){events.push({event:data.stage,id});if(data.stage==='started'&&onStarted)onStarted(context,id);},
        partial(){},commandFinished(id,result){events.push({event:'finished',id,result});}
    });
    context.root=context;
    vm.runInContext(functions,context);
    context.attach('fixture',manifest,builtin);
    return {context,requests,events,manifest,drain(){while(queue.length)queue.shift()();}};
}
function run({before, onStarted, builtin, name='text.translate', input, options, models, fakeRecover}={}) {
    const f=fixture({builtin,models,onStarted,fakeRecover});
    const id=f.context.call(name,input||translation(),options||opts());
    if(before)before(f.context,id,f);
    f.drain();
    const results=f.events.filter(e=>e.event==='finished');
    assert.equal(results.length,1,'exactly one completion');assert.equal(results[0].id,id);
    assert.equal(Object.keys(f.context.calls).length,0,'no leaked pending call');
    return {...f,id,result:results[0].result};
}
function blocked(f,reason,started=false){
    assert.equal(f.requests.length,0,'worker must not receive payload');
    assert.equal(f.result.ok,false);assert.equal(f.result.reason,reason);
    assert.equal(f.events.filter(e=>e.event==='started').length,started?1:0);
}
test('control: unchanged grant yields one deferred worker request, started then single completion',()=>{
    const f=run();assert.equal(f.requests.length,1);assert.equal(f.requests[0].op,'text.translate');
    assert.deepEqual(f.events.map(e=>e.event),['started','finished']);assert.equal(f.result.ok,true);
});
for (const [label,mutate,reason] of [
    ['safe mode',c=>{c.safeMode=true;},'safe-mode'],
    ['revoke grant',c=>{c.models.grants={};},'denied'],
    ['local only',c=>{c.models.privacy.localOnly=true;},'denied'],
    ['preview',c=>{c.preview=true;},'preview'],
    ['detach',c=>c.detach('fixture'),'denied'],
    ['manifest declaration changed',c=>{c.bindings.fixture.manifest.capabilities=['image.ocr'];},'denied'],
    ['manifest revision changed',c=>{c.bindings.fixture.manifest.version='2.0.0';},'denied'],
    ['replace binding by different manifest',c=>c.attach('fixture',{id:'fixture.example',version:'2.0.0',capabilities:['text.translate']},false),'denied'],
    ['detach / reattach same manifest',c=>{const m=c.bindings.fixture.manifest;c.detach('fixture');c.attach('fixture',m,false);},'denied'],
    ['builtin privilege changes',c=>c.attach('fixture',c.bindings.fixture.manifest,true),'denied'],
    ['worker disappears',c=>{c.worker=null;},'conflict'],
    ['worker replacement',c=>{c.worker={...c.worker};},'conflict'],
    ['worker unavailable',c=>{c.worker.state='unavailable';},'unavailable'],
]) {
    test(label+' before deferred dispatch',()=>blocked(run({before:mutate}),reason));
    test(label+' during synchronous started progress',()=>blocked(run({onStarted:mutate}),reason,true));
}
for(const [label,mutate] of [
    ['provider path',c=>{c.models.providers=[{...provider,baseUrl:'https://example.invalid/v2'}];}],
    ['provider id even with same name/worker payload',c=>{c.models.providers=[{...provider,id:'two'}];c.models.roles.chat='two/model';}],
    ['model',c=>{c.models.roles.chat='one/other';}],
    ['disclosure name',c=>{c.models.providers=[{...provider,name:'Other fixture'}];}],
    ['route options',c=>{c.models.roleOptions.chat={think:true};}],
    ['credential reference',c=>{c.models.providers=[{...provider,credential:'secret://pentad/fixture'}];}],
]){
    test(label+' change before defer denies route switch',()=>blocked(run({name:'llm.chat',input:chat(),before:mutate}),'conflict'));
    test(label+' change during started denies route switch',()=>blocked(run({name:'llm.chat',input:chat(),onStarted:mutate}),'conflict',true));
}
test('translate fallback changes into registry route: no silent destination change',()=>blocked(run({before:c=>{c.models.roles.translate='one/model';}}),'conflict'));
test('cancellation before defer',()=>blocked(run({before:(c,id)=>c.cancel(id)}),'cancelled'));
test('cancellation during started',()=>blocked(run({onStarted:(c,id)=>c.cancel(id)}),'cancelled',true));
test('same manifest additional placement reference attach/detach remains authorized',()=>{
    const f=run({before:c=>{const m=c.bindings.fixture.manifest;c.attach('fixture',m,false);c.detach('fixture');}});
    assert.equal(f.requests.length,1);assert.equal(f.result.ok,true);
});
test('unrelated config edits do not invalidate identical authorized route',()=>{
    const f=run({before:c=>{c.models.roleOptions.embed={keepAlive:'1s'};c.models.grants.other={remote:false};}});
    assert.equal(f.requests.length,1);assert.equal(f.result.ok,true);
});
test('caller mutation cannot change validated input or role after call',()=>{
    const input=chat(),options=opts();
    const f=run({name:'llm.chat',input,options,before:()=>{input.messages[0].content='mutated';options.role='fast';options.instanceId='other';}});
    assert.equal(f.requests.length,1);assert.equal(f.requests[0].payload.messages[0].content,'synthetic only');assert.equal(f.requests[0].payload.model,'model');
});
test('builtin inline provider option object is snapshotted, no caller mutation of route',()=>{
    const options={...opts(),provider:{...provider},model:'model'};
    const f=run({builtin:true,name:'llm.chat',input:chat(),options,before:()=>{options.provider.baseUrl='https://example.invalid/changed';options.model='other';}});
    assert.equal(f.requests.length,1);assert.equal(f.requests[0].payload.provider.baseUrl,provider.baseUrl);assert.equal(f.requests[0].payload.model,'model');
});
test('local operation remains available in safe mode with unchanged declaration',()=>{
    const f=run({name:'image.ocr',input:{uri:'file:///fixture-not-read.png'},before:c=>{c.safeMode=true;c.models.privacy.localOnly=true;}});
    assert.equal(f.requests.length,1);assert.equal(f.result.ok,true);
});
test('builtin remote route still respects localOnly after progress',()=>blocked(run({builtin:true,onStarted:c=>{c.models.privacy.localOnly=true;}}),'denied',true));
test('explicit inline provider remains denied for external widgets',()=>blocked(run({name:'llm.chat',input:chat(),options:{...opts(),provider:{...provider},model:'model'}}),'denied'));
test('explicit assistant response route remains bound to its provider and privacy',()=>{
    const m=fixtureManifest();m.id='pentad.assistant';
    const f=fixture({builtin:true,manifest:m});
    const id=f.context.call('llm.chat',chat(),{...opts(),assistantResponse:{model:'one/model'}});
    f.context.models.privacy.localOnly=true;f.drain();
    assert.equal(f.requests.length,0);assert.equal(f.events.length,1);assert.equal(f.events[0].id,id);assert.equal(f.events[0].result.reason,'denied');
});
