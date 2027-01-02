import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Saved from '../../quickshell/logic/spotlight-saved-actions.mjs';
import * as Model from '../../quickshell/logic/spotlight-personalization.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as Contributions from '../../quickshell/logic/spotlight-contributions.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
const file={id:'shortcut-workfile',label:'Project notes',home:true,target:{kind:'reveal-file',uri:'file:///tmp/%D0%BA%D1%81%20-%20a%25%3F%23%2C.txt'}};
const folder={id:'shortcut-workfolder',label:'Projects folder',home:true,target:{kind:'reveal-folder',uri:'file:///tmp/Projects%20folder'}};
const records=[file,folder], aliases=[{alias:'proj',target:{kind:'shortcut',id:folder.id}}];
const compile=()=>Saved.compileSavedActions(records);
const provider=(q='proj')=>Saved.createSavedActionsProvider(compile(),Model.matchAliasIndex(q,Model.compileAliasIndex([],[],aliases)),Search.fuzzyScore,'Saved actions');

test('local URI normalization permits exact Unicode/space/encoded punctuation, not ambiguous authorities or controls',()=>{
 assert.deepEqual(Saved.localReference(file.target.uri),{uri:file.target.uri,path:'/tmp/кс - a%?#,.txt',label:'кс - a%?#,.txt'});
 assert.equal(Saved.localReference('file://localhost/tmp/a%20b/').uri,'file:///tmp/a%20b');
 for(const uri of ['file:///','file:////tmp/x','file://remote/a','file:///tmp//a','file:///tmp/../a',
 'file:///tmp/%2e%2e/a','file:///tmp/%2Fa','file:///tmp/%00','file:///tmp/%5c','file:///tmp/%FF','file:///tmp/a%',
 'file:///tmp/a?secret','file:///tmp/a#x','file:///tmp/a b','file:///tmp/%E2%80%AE','https://x/a','javascript:foo','/tmp/a']){
  assert.equal(Saved.localReference(uri),null,uri);
  assert.throws(()=>Saved.parseSavedActions([{...file,target:{kind:'reveal-file',uri}}]),/Invalid/);
 }
 assert.equal(parseDocument('spotlight',JSON.stringify({savedActions:records})).ok,true);
});
test('Home and alias have no executable payload or file subject; basename only; removal and rename invalidate old rows',async()=>{
 const rows=await provider().browse({});assert.deepEqual(rows.map(x=>x.id),[file.id,folder.id]);
 assert.equal(rows[0].subtitle,'кс - a%?#,.txt');assert.deepEqual(rows[0].actions,[{id:'saved-action',label:'Show in folder',shortcut:'Enter',data:{id:file.id}}]);
 assert.ok(!rows[0].preview.path);assert.deepEqual(Contributions.rowsFor(rows[0],{active:true,token:{session:1,revision:1},registry:{actionsFor(){throw Error('saved location must not reach registry')},invokeAction(){}},text:x=>x}),[]);
 const match=(await provider().search('proj',{})).find(x=>x.id===folder.id);assert.equal(match.score,200);
 assert.equal(Saved.currentSavedAction(match,[file],[],[],[]),null);
 assert.equal(Saved.currentSavedAction(match,[file,{...folder,target:{kind:'reveal-file',uri:folder.target.uri}}],[],[],[]),null);
 assert.equal(Saved.currentSavedAction(match,records,[],[],[]).route.data,folder.target.uri);
 const removed=Saved.editSavedActionDocument({savedActions:records,launchAliases:aliases,webSearch:false},{original:JSON.stringify(folder),remove:true},[],[],[]);
 assert.ok(removed.ok);assert.deepEqual(removed.document.savedActions,[file]);assert.deepEqual(removed.document.launchAliases,aliases);assert.equal(removed.document.webSearch,false);
});
const service=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
const extract=name=>service.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0];
async function harness(options={}){
 const row=(await provider().browse({}))[1];const calls=[];const session=new Dispatch.LauncherSession();session.open();session.accept(session.token(),[row]);
 const ctx=vm.createContext({Saved,session,visible:true,pending:false,query:'proj',rankedQuery:'proj',selectedResult:row,actionPending:false,error:'',status:'',
 services:{preview:!!options.preview,safeMode:!!options.safe,config:{documentStates:{spotlight:{kind:'ready'}},documents:{spotlight:{savedActions:options.records||records}}}},
 catalog:[],gamesDedupEnabled:false,sourceItems:{},commands:[],tr:x=>x,search:()=>calls.push('search'),close:()=>calls.push('close'),
 request:(payload,done)=>{calls.push(payload);ctx.complete=done},Qt:{openUrlExternally:()=>{throw Error('must not open')}},handOff:()=>{throw Error('must not generic handOff')}});
 vm.runInContext(['currentSaved','revealSavedLocation','activateSaved','activate'].map(extract).join('\n')+'\nactivate();',ctx);return{ctx,calls,row,session};
}
test('real service: one typed native request only on explicit selection; unavailable stays open and stale reply drops',async()=>{
 const a=await harness();assert.equal(a.calls.length,1);assert.deepEqual({...a.calls[0]},{operation:'reveal-saved-location',kind:'reveal-folder',uri:folder.target.uri});assert.equal(a.ctx.actionPending,true);
 a.ctx.complete({ok:false,reason:'file-manager-unavailable'});assert.equal(a.ctx.actionPending,false);assert.equal(a.calls.length,1);assert.match(a.ctx.error,/File manager/);
 const b=await harness();b.ctx.complete({ok:true});assert.equal(b.calls.at(-1),'close');
 const c=await harness();c.session.close();c.session.open();c.ctx.complete({ok:true});assert.equal(c.calls.length,1);
 for(const opts of [{preview:true},{safe:true}]){const x=await harness(opts);assert.equal(x.calls.length,0)}
 const stale=await harness({records:[file]});assert.deepEqual(stale.calls,['search']);
});
const qml=readFileSync(new URL('../../quickshell/features/settings/SettingsSpotlightSavedActions.qml',import.meta.url),'utf8');
test('editor picker callback is owned, generation and visibility checked, no auto save on callback',()=>{
 const methods=['cancelLocationPicker','chooseLocation','changeType'].map(name=>qml.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
 const ctx=vm.createContext({Model:Saved,alive:true,visible:true,writable:true,editing:true,location:true,pickerGeneration:0,draftId:'shortcut-x',targetType:'reveal-folder',problem:'',chosenLocation:'',t:x=>x});
 ctx.root=ctx;let canceled=0;ctx.filePicker={busy:false,request:null,pick(req){this.request=req;this.busy=true;return true},cancel(){canceled++;this.busy=false;this.request=null}};
 vm.runInContext(methods+'\nchooseLocation()',ctx);const old=ctx.filePicker.request;
 assert.equal(old.directory,true);assert.equal(old.multiple,false);
 vm.runInContext('changeType("reveal-file")',ctx);assert.equal(canceled,1);
 old.done({ok:true,uris:[folder.target.uri]});assert.equal(ctx.chosenLocation,'');
 vm.runInContext('chooseLocation()',ctx);const fresh=ctx.filePicker.request;assert.equal(fresh.directory,false);
 fresh.done({ok:true,uris:[file.target.uri]});assert.equal(ctx.chosenLocation,file.target.uri);
 ctx.visible=false;fresh.done({ok:true,uris:['file:///tmp/other']});assert.equal(ctx.chosenLocation,file.target.uri);
 assert.doesNotMatch(methods,/\.save\(|\.request\(|openUrlExternally/);
});
