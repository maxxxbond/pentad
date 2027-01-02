import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {WorkerClient} from '../../quickshell/logic/worker-protocol.mjs';

// Extract the actual QML adapter method. Process.write() returns void. Intentionally model
// the observed native v0.3.2 case where a running Process can accept bytes even with
// stdinEnabled=false: the adapter must refuse independently of underlying behavior.
const qml=readFileSync(new URL('../../quickshell/services/Worker.qml',import.meta.url),'utf8');
const source=qml.slice(qml.indexOf('    function writeLine(line)'),qml.indexOf('    function start()'));
function adapter({running=true,stdinEnabled=true,write}={}) {
    const accepted=[],attempted=[];
    const worker={running,stdinEnabled,write(line){attempted.push(line);if(write)return write(line);
      if(this.running)accepted.push(line);}};
    const context=vm.createContext({worker});vm.runInContext(source,context);
    return {worker,writeLine:line=>context.writeLine(line),accepted,attempted};
}
test('stopped Process explicitly refuses before invoking documented void write',()=>{
    const a=adapter({running:false});assert.equal(a.writeLine('synthetic'),false);assert.equal(a.attempted.length,0);
});
test('disabled stdin explicitly refuses before invoking potentially writable underlying transport',()=>{
    const a=adapter({stdinEnabled:false});assert.equal(a.writeLine('synthetic'),false);assert.equal(a.attempted.length,0);assert.equal(a.accepted.length,0);
    // Adversarial fixture control, not a second native measurement: direct underlying call can
    // accept bytes despite disabled property, so the wrapper must never reach write.
    const raw=adapter({stdinEnabled:false});assert.equal(raw.worker.write('synthetic'),undefined);assert.deepEqual(raw.accepted,['synthetic']);
});
test('documented normal void write is preserved, not reinterpreted as false or delivery ack',()=>{
    const a=adapter();assert.equal(a.writeLine('synthetic'),undefined);assert.deepEqual(a.accepted,['synthetic']);
});
test('if underlying test transport explicitly refuses, false propagates rather than being swallowed',()=>{
    const a=adapter({write:()=>false});assert.equal(a.writeLine('synthetic'),false);assert.equal(a.attempted.length,1);
});
test('throw from underlying transport remains visible for conservative Core handling',()=>{
    const a=adapter({write:()=>{throw Error('synthetic');}});assert.throws(()=>a.writeLine('synthetic'),/synthetic/);
});
function coreFixture(a){
    const results=[];
    const client=new WorkerClient({write:a.writeLine});client.started();
    client.receive(JSON.stringify({type:'hello',protocol:1,worker:'synthetic',ops:['text.translate']}));
    const request=()=>client.request('text.translate',{text:'synthetic',target:'en'},{onResult:r=>results.push(r)});
    return {results,client,request};
}
for(const [name,mutate] of [
    ['stopped',w=>{w.running=false;}],
    ['disabled stdin',w=>{w.stdinEnabled=false;}],
])test('actual adapter + owner Core: '+name+' policy refusal settles service-stopped once, no fallback marker or retry',()=>{
    const a=adapter(),f=coreFixture(a);mutate(a.worker);const id=f.request();
    assert.equal(a.accepted.length,0);assert.equal(a.attempted.length,0);
    assert.equal(f.results.length,1);assert.equal(f.results[0].reason,'service-stopped');
    assert.equal(Object.prototype.hasOwnProperty.call(f.results[0],'notDispatched'),false);
    assert.equal(f.client.entries.has(id),false);
    f.client.stopped();assert.equal(f.results.length,1);
});
test('actual adapter + owner Core: normal void write stays pending for actual reply, no inferred success',()=>{
    const a=adapter(),f=coreFixture(a);const id=f.request();
    assert.equal(a.accepted.length,1);assert.equal(f.results.length,0);assert.equal(f.client.entries.has(id),true);
    f.client.receive(JSON.stringify({type:'result',id,result:{ok:true,value:{}}}));
    assert.equal(f.results.length,1);assert.equal(f.results[0].ok,true);
});
