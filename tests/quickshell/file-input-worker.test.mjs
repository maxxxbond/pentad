import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
import * as Protocol from '../../quickshell/logic/worker-protocol.mjs';

const source=readFileSync(new URL('../../quickshell/services/FileInput.qml',import.meta.url),'utf8');
const workerSource=readFileSync(new URL('../../quickshell/services/Worker.qml',import.meta.url),'utf8');
const extract=(s,n)=>s.match(new RegExp('^    function '+n+'\\(.*?^    }','ms'))[0];
function fixture({warm=true,makeHelper=true}={}){
  const events=[],delivered=[],callbacks=[],helpers=[],deferred=[];
  let now=1000;
  const mockWorker={acceptsInteractive:op=>warm && op==='file.input',
    request(op,payload,handlers){events.push(['worker',op,payload,handlers.timeoutMs]);callbacks.push(handlers.onResult);return callbacks.length;},
    cancel(id){events.push(['worker-cancel',id]);}};
  const ctx=vm.createContext({Protocol,worker:mockWorker,serial:0,requests:{},deadlineMs:8000,helperPath:'/fixture/reader',
    Date:{now:()=>now},Qt:{callLater:fn=>deferred.push(fn)},
    requestFactory:{createObject(parent,props){
      events.push(['helper',props.payload,props.timeoutMs]);
      if(!makeHelper)return null;
      const obj={running:false,destroyed:false,fn:null,completed:{connect(fn){obj.fn=fn}},
        cancel(){events.push(['helper-cancel']);obj.fn({ok:false,reason:'File read cancelled.'})},
        destroy(){obj.destroyed=true}};
      helpers.push(obj);return obj;
    }},
    commandFinished(id,result){delivered.push(JSON.parse(JSON.stringify({id,result})))}
  });
  ctx.root=ctx;
  vm.runInContext(['readUris','runHelper','workerFinished','finish','cancel'].map(n=>extract(source,n)).join('\n'),ctx);
  return {ctx,events,delivered,callbacks,helpers,deferred,time:n=>{now=n}};
}
const uri='file:///fixture/дані.txt';
const success={ok:true,value:{ok:true,items:[{kind:'text',uri,value:'test'}]},cached:false};
test('negotiated ready idle worker only: no cold start, queue or retiring process',()=>{
 const ctx=vm.createContext({preview:false,client:{state:'ready',retiring:false,busyCount:0,accepts:op=>op==='file.input'}});
 vm.runInContext(extract(workerSource,'acceptsInteractive'),ctx);
 assert.equal(ctx.acceptsInteractive('file.input'),true);
 for(const patch of [{state:'idle'},{state:'starting'},{busyCount:1},{retiring:true},{accepts:()=>false}]){
   ctx.client={state:'ready',retiring:false,busyCount:0,accepts:()=>true,...patch};
   assert.equal(ctx.acceptsInteractive('file.input'),false);
 }
 ctx.preview=true;assert.equal(ctx.acceptsInteractive('file.input'),false);
});
test('warm read delivers once; cancellation removes the record before late worker result',()=>{
 const f=fixture(),id=f.ctx.readUris([uri],524288);
 assert.equal(id,'file-input-1');assert.equal(f.events[0][0],'worker');
 f.callbacks[0](success);f.callbacks[0](success);
 assert.deepEqual(f.delivered,[{id,result:success.value}]);
 assert.equal(Object.keys(f.ctx.requests).length,0);
 const cancelId=f.ctx.readUris([uri],524288);f.ctx.cancel(cancelId);f.callbacks[1](success);
 assert.deepEqual(f.delivered[1],{id:cancelId,result:{ok:false,reason:'File read cancelled.'}});
 assert.equal(f.delivered.length,2);assert.deepEqual(f.events.at(-1),['worker-cancel',2]);
});
test('busy, cold, old or oversized declarations choose one-shot directly; failure remains bounded',()=>{
 for(const [warm,limit] of [[false,524288],[true,524289]]){
   const f=fixture({warm}),id=f.ctx.readUris([uri],limit);
   assert.equal(f.events[0][0],'helper');assert.equal(f.events[0][2],8000);
   f.helpers[0].fn({ok:true,items:[]});f.ctx.cancel(id);
   assert.equal(f.delivered.length,1);
 }
 const f=fixture({warm:false,makeHelper:false}),id=f.ctx.readUris([uri],1024);
 f.ctx.cancel(id);f.deferred[0]();
 assert.equal(f.delivered.length,1);assert.equal(f.delivered[0].result.reason,'File read cancelled.');
});
test('explicit frame refusal and pre-dispatch failure permit one helper within the same deadline',()=>{
 for(const result of [{ok:true,value:{fallback:'reader-size'}},{ok:true,value:{fallback:'reader-unavailable'}},{ok:false,reason:'unsupported',notDispatched:true}]){
   const f=fixture(),id=f.ctx.readUris([uri],524288);f.time(1200);f.callbacks[0](result);
   assert.equal(f.events[1][0],'helper');assert.equal(f.events[1][2],7800);
   f.callbacks[0](result);assert.equal(f.helpers.length,1);
   f.helpers[0].fn({ok:true,items:[]});assert.equal(f.delivered.length,1);
   assert.equal(f.delivered[0].id,id);
 }
 const f=fixture();f.ctx.readUris([uri],524288);f.time(9000);f.callbacks[0]({ok:true,value:{fallback:'reader-size'}});
 assert.equal(f.helpers.length,0);assert.equal(f.delivered[0].result.reason,'Local file read timed out.');
});
test('sent failure, cancellation, timeout, malformed result never trigger fallback',()=>{
 for(const result of [{ok:false,reason:'unsupported'},{ok:false,reason:'service-stopped'},{ok:false,reason:'timeout'},{ok:false,reason:'cancelled'},
    {ok:true,value:{fallback:'reader-size',items:[]}},{ok:true,value:{ok:true,items:'bad'}}]){
   const f=fixture();f.ctx.readUris([uri],524288);f.callbacks[0](result);
   assert.equal(f.helpers.length,0);assert.equal(f.delivered.length,1);assert.equal(f.delivered[0].result.ok,false);
 }
});
