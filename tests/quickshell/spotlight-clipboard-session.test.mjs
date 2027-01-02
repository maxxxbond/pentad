import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as ClipboardRecovery from '../../quickshell/logic/clipboard-recovery.mjs';

const qml = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url),'utf8');
const methods = ['applyClipboardReply','clearClipboardPreviews','releaseClipboard','requestClipboardList','loadText','loadImage','close'].map(name =>
  qml.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
const reply = (text='42\tfixture one\n41\tfixture two') => ({ok:true,text});
function fixture() {
  const requests=[],accepted=[];
  const session=new Dispatch.LauncherSession();session.open();
  const context = vm.createContext({Search,Dispatch,ClipboardRecovery,session,
    visible:true,clipboardMode:true,clipboard:[],clipboardWatching:false,clipboardRecovery:'',
    clipboardFlight:null,clipboardPreviewEpoch:0,results:[],selectedIndex:0,selectionImage:'',selectionText:null,previewImage:'',
    imageCache:new Map(),textCache:new Map(),imageCacheLimit:8,dispatcher:Dispatch.createSearchDispatcher([]),
    services:{preview:false,safeMode:false},selectionTimer:{stop(){}},queryTimer:{stop(){}},resetTimer:{restart(){}},
    menuEpoch:0,searchPending:false,actionPending:false,
    requestLatest:(key,payload,cb)=>requests.push({key,payload,cb}),
    accept:token=>{accepted.push(token);session.accept(token,Search.searchClipboardEntries('',context.clipboard));context.results=session.results;}
  });
  Object.defineProperty(context,'selectedResult',{get:()=>context.results[context.selectedIndex] || null});
  vm.runInContext(methods,context);
  return {context,session,requests,accepted,search:()=>{const token=session.beginQuery();context.requestClipboardList(token);return token;}};
}
test('in-flight query-independent list answers only newest search, next completed search reads fresh',()=>{
  const {context,requests,accepted,search}=fixture();
  let latest;
  for(let i=0;i<20;i++) latest=search();
  assert.equal(requests.length,1);
  assert.equal(requests[0].payload.operation,'clipboard-list');
  requests[0].cb(reply());
  assert.deepEqual(accepted,[latest]);assert.equal(context.clipboardFlight,null);assert.equal(context.clipboard.length,2);
  const next=search();assert.equal(requests.length,2);
  requests[1].cb(reply('43\tnew'));assert.equal(context.clipboard[0].id,'43');assert.equal(accepted[1],next);
});
test('pending mode exit or close retires list and preview data; reentry cannot accept a delayed reply',()=>{
  const {context,session,requests,accepted,search}=fixture();
  search();requests[0].cb(reply());
  context.imageCache.set('42','synthetic image');context.textCache.set('41',{text:'synthetic'});
  context.selectionImage='synthetic';context.selectionText={text:'synthetic'};context.previewImage='synthetic';
  search();context.clipboardMode=false;context.releaseClipboard();
  assert.equal(context.clipboard.length,0);assert.equal(context.results.length,0);assert.equal(session.results.length,0);
  assert.equal(context.imageCache.size,0);assert.equal(context.textCache.size,0);
  assert.equal(context.selectionImage,'');assert.equal(context.selectionText,null);assert.equal(context.previewImage,'');
  context.clipboardMode=true;const latest=search();assert.equal(requests.length,3);
  requests[1].cb(reply('99\tretired'));assert.equal(context.clipboard.length,0);
  requests[2].cb(reply());assert.equal(accepted.at(-1),latest);
  search();context.close();requests[3].cb(reply('99\tclosed'));assert.equal(context.clipboard.length,0);assert.equal(context.results.length,0);
});
test('unchanged list reuses bounded previews, replacement and failure retire them',()=>{
  const {context,requests,search}=fixture();search();requests[0].cb(reply());
  context.imageCache.set('42','synthetic');context.textCache.set('41',{text:'synthetic'});
  const epoch=context.clipboardPreviewEpoch;
  search();requests[1].cb(reply());assert.equal(context.clipboardPreviewEpoch,epoch);
  assert.equal(context.imageCache.size,1);assert.equal(context.textCache.size,1);
  search();requests[2].cb(reply('42\trecycled id'));assert.ok(context.clipboardPreviewEpoch>epoch);
  assert.equal(context.imageCache.size,0);assert.equal(context.textCache.size,0);
  context.imageCache.set('42','synthetic');
  search();requests[3].cb({ok:false,reason:'clipboard-missing'});assert.equal(context.imageCache.size,0);
  assert.equal(context.clipboardRecovery,'missing');assert.equal(context.clipboard.length,0);
});
test('late native image cannot revive a retired clipboard visit, even after reentry with same ID',()=>{
  const {context,requests,search}=fixture();search();requests[0].cb(reply());
  let delivered=0;context.loadImage('42','selection-image',()=>delivered++);
  context.clipboardMode=false;context.releaseClipboard();context.clipboardMode=true;search();requests[2].cb(reply());
  requests[1].cb({ok:true,image:'old test image'});assert.equal(delivered,0);assert.equal(context.imageCache.size,0);
  context.loadImage('42','selection-image',()=>delivered++);
  requests[3].cb({ok:true,image:'fresh test image'});assert.equal(delivered,1);assert.equal(context.imageCache.get('42'),'fresh test image');
  context.services.safeMode=true;context.loadImage('43','selection-image',()=>delivered++);assert.equal(requests.length,4);
});
test('safe and preview mode never launch a list or accept an already sent result',()=>{
  for (const flag of ['safeMode','preview']) {
    const {context,requests,search,accepted}=fixture();context.services[flag]=true;
    search();assert.equal(requests.length,0);assert.equal(context.clipboard.length,0);assert.equal(accepted.length,1);
    context.services[flag]=false;search();assert.equal(requests.length,1);
    context.services[flag]=true;requests[0].cb(reply());assert.equal(context.clipboard.length,0);assert.equal(accepted.length,1);
  }
});

test('a late native text preview is retired after changed list or mode exit; valid selected text remains bounded',()=>{
  const {context,requests,search}=fixture();search();requests[0].cb(reply());
  context.loadText('42','clip-42');
  search();requests[2].cb(reply('42\tnew folded entry'));
  requests[1].cb({ok:true,text:'old secret fixture'});assert.equal(context.textCache.size,0);assert.equal(context.selectionText,null);
  context.loadText('42','clip-42');requests[3].cb({ok:true,text:'fresh fixture'});assert.equal(context.selectionText.text,'fresh fixture');
  context.loadText('42','clip-42');
  context.clipboardMode=false;context.releaseClipboard();context.clipboardMode=true;search();requests[5].cb(reply());
  requests[4].cb({ok:true,text:'late fixture'});assert.equal(context.selectionText,null);assert.equal(context.textCache.size,0);
});

test('actual keyed HelperClient sends two reads for the old overlapping burst, one for the same list flight',async()=>{
  const {HelperClient}=await import('../../quickshell/logic/spotlight-helper.mjs');
  const buildTransport=()=>{
    const helper=new HelperClient();helper.started();const sent=[];
    const settle=event=>{sent.push(...event.lines);for(const [cb,result] of event.calls)cb(result);};
    return {sent,request:(key,payload,cb)=>settle(helper.request(payload,cb,key)),
      complete:()=>{const line=JSON.parse(sent[0]);settle(helper.receive(JSON.stringify({id:line.id,result:reply()})));}};
  };
  const old=buildTransport();
  for(let i=0;i<20;i++)old.request('clipboard-list',{operation:'clipboard-list'},()=>{});
  assert.equal(old.sent.length,1);old.complete();assert.equal(old.sent.length,2);
  const transport=buildTransport(),{context,search,accepted}=fixture();
  context.requestLatest=transport.request;
  let latest;for(let i=0;i<20;i++)latest=search();
  assert.equal(transport.sent.length,1);transport.complete();
  assert.equal(transport.sent.length,1);assert.deepEqual(accepted,[latest]);
});
