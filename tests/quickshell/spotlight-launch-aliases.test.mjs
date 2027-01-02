import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Model from '../../quickshell/logic/spotlight-personalization.mjs';
import * as GameIdentity from '../../quickshell/logic/spotlight-game-identity.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as Intent from '../../quickshell/logic/spotlight-intent.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
const game={kind:'game',id:'steam-730'},settings={kind:'command',id:'cmd-settings'},app={kind:'app',id:'app-calendar.desktop'};
const cs={id:'steam_app_730.desktop',name:'Counter-Strike 2',exec:'steam steam://rungameid/730'};
const calendar={id:'calendar.desktop',name:'Calendar'};
const src={id:'games',keyword:'game',title:'Games',global:true,commands:false,query:false};
const items=Sources.parseSourceItems([{id:'steam-730',title:'Counter-Strike 2',actions:[{label:'Play',open:'steam://rungameid/730'}]}],'games');
const commands=Sources.shellCommands();
const legacy=[{alias:'cal',id:app.id}];
const typed=[{alias:'кс',target:game},{alias:'cs2',target:game},{alias:'prefs',target:settings}];
const targets=Model.aliasEditorTargets([calendar,cs],items,commands);
const routes=desktop=>GameIdentity.steamIdentity(desktop?[calendar,cs]:[calendar],GameIdentity.steamSourceIds(items));
test('tagged aliases validate and old appAliases remain readable; no raw argv/URL targets',()=>{
 const parsed=parseDocument('spotlight',JSON.stringify({appAliases:legacy,launchAliases:typed,useGameActivity:false}));
 assert.equal(parsed.ok,true);assert.deepEqual(parsed.value.appAliases,legacy);assert.deepEqual(parsed.value.launchAliases,typed);
 for(const target of [{kind:'game',id:'steam-0730'},{kind:'game',id:'steam-4294967296'},{kind:'game',id:'https://x'},{kind:'command',id:'cmd-run'},{kind:'shell',id:'cmd-settings'},{kind:'app',id:'app-\0x'}]){
  assert.throws(()=>Model.parseLaunchAliases([{alias:'x',target}]),/Invalid/);
 }
 assert.throws(()=>Model.parseLaunchAliases([{alias:'кс',target:game},{alias:'КС',target:app}]),/Duplicate/);
 assert.equal(parseDocument('spotlight',JSON.stringify({appAliases:legacy,launchAliases:Array.from({length:200},(_,i)=>({alias:'z'+i,target:game}))})).ok,false);
 assert.equal(Model.safeAliasCommand(commands.find(x=>x.id==='cmd-poweroff')),false);
 assert.equal(Model.aliasEditorTargets([],[],commands).some(x=>x.id==='cmd-poweroff'),false);
});
test('canonical game resolved to verified desktop or source and never wrong target; reserved and collisions block',()=>{
 const index=Model.compileAliasIndex(legacy,[],typed);
 for(const [desktop,want] of [[true,'app-steam_app_730.desktop'],[false,'src-games-steam-730']]){
  for(const q of ['кс','КС','к','cs2','ｃｓ２','cs']){
   const got=Model.matchAliasIndex(q,index,routes(desktop),commands);assert.ok(got.has(want),q);
  }
 }
 assert.equal(Model.matchAliasIndex('кс',index,GameIdentity.steamIdentity([],[]),commands).size,0);
 assert.equal(Model.matchAliasIndex('prefs',index,routes(true),commands).get(settings.id).exact,true);
 assert.equal(Model.matchAliasIndex('prefs',index,routes(true),[]).size,0);
 assert.equal(Model.matchAliasIndex('cal',Model.compileAliasIndex(legacy,[],[{alias:'cal',target:game}]),routes(true),commands).size,0);
 assert.equal(Model.matchAliasIndex('кс',Model.compileAliasIndex(legacy,['кс'],typed),routes(true),commands).size,0);
});
test('editor handles legacy row explicitly, preserves unrelated config and rejects stale/conflict/unavailable',()=>{
 const doc={appAliases:legacy,launchAliases:typed,webSearch:false,unknown:{own:'value'}};
 const rows=Model.aliasEditorRows(doc,targets,[]);
 assert.equal(rows[0].format,'legacy');assert.ok(rows.every(x=>!x.problem));
 const edited=Model.editAliasDocument(doc,{original:rows[0],alias:'календар',target:app},targets,[]);
 assert.equal(edited.ok,true);assert.deepEqual(edited.document.appAliases,[]);
 assert.equal(edited.document.launchAliases.at(-1).alias,'календар');
 assert.deepEqual(edited.document.unknown,doc.unknown);assert.equal(edited.document.webSearch,false);assert.deepEqual(doc.appAliases,legacy);
 assert.equal(Model.editAliasDocument(edited.document,{original:rows[0],alias:'x',target:app},targets).reason,'stale');
 assert.equal(Model.editAliasDocument(doc,{alias:'КС',target:app},targets).reason,'conflict');
 assert.equal(Model.editAliasDocument(doc,{alias:'xyz',target:game},targets,['xyz']).reason,'conflict');
 assert.equal(Model.editAliasDocument(doc,{alias:'x',target:{kind:'game',id:'steam-731'}},targets).reason,'unavailable');
 const dangling=Model.aliasEditorRows(doc,[{...app,label:'Calendar'}],[]);
 assert.equal(dangling.find(x=>x.alias==='кс').problem,'unavailable');
 assert.equal(Model.editAliasDocument(doc,{original:dangling.find(x=>x.alias==='кс'),remove:true},[]).ok,true);
});
const service=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
const body=['accept','settleQuery'].map(name=>service.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
async function run(query,desktop,otherSources=[]){
 const catalog=desktop?[calendar,cs]:[calendar], steamRoutes=routes(desktop), history=Dispatch.emptyHistory(),rankingHistory=history;
 const index=Model.compileAliasIndex(legacy,otherSources.map(s=>s.keyword),typed);
 const dedupCatalog=query.trim().length>=2?GameIdentity.restoreSteamApps(catalog,Sources.withoutSourceDuplicates(catalog,[items]),steamRoutes):null;
 const ctx=vm.createContext({Search,Sources,Dispatch,Intent,appSearchCache:null,Personalization:Model,GameIdentity,steamRoutes,rankingHistory,aliasIndex:index,dedupCatalog,console,query,visible:true,choosingWindowsFor:null,askDraftAvailable:false,
   session:new Dispatch.LauncherSession(),dispatcher:Dispatch.createSearchDispatcher([]),services:{config:{documents:{spotlight:{launchAliases:typed}}},desktop:{}},
   catalog,windows:[],windowsEnabled:false,toolCommands:[],commands,clipboard:[],emojiRecords:{},emojiOptions:{},files:[],filesQuery:'',
   sources:[src,...otherSources],sourceItems:{games:items},sourceAnswered:{},snippetItems:[],results:[],history,selectedIndex:0,rankedQuery:'',tr:(source)=>source});
 ctx.session.open();vm.runInContext(body+'\naccept(session.token());',ctx);await new Promise(r=>setImmediate(r));return ctx.results;
}
test('real service: game alias with and without shortcut, no history, command alias and explicit intent',async()=>{
 for(const [desktop,want] of [[true,'app-steam_app_730.desktop'],[false,'src-games-steam-730']]){
  for(const q of ['кс','к','cs2']){
   const rows=await run(q,desktop);assert.equal(rows[0].id,want,q);
   assert.ok(rows[0].matchedAlias);assert.equal(rows.filter(row=>row.title==='Counter-Strike 2').length,1);
  }
 }
 const prefs=(await run('prefs',false))[0];assert.equal(prefs.id,'cmd-settings');assert.equal(prefs.actions[0].data.kind,'settings');
 assert.ok(!(await run('> prefs',false)).some(r=>r.matchedAlias));
 assert.ok(!(await run('кс',false,[{id:'p',keyword:'кс'}])).some(r=>r.matchedAlias));
 const gameRows=await run('game',true);assert.ok(gameRows.some(r=>r.id==='src-games-steam-730'));
});
test('actual editor save path makes only one revision-bound config request, never run/bind while composing',()=>{
 const qml=readFileSync(new URL('../../quickshell/features/settings/SettingsSpotlightAliases.qml',import.meta.url),'utf8');
 const fn=qml.match(/^    function saveEdit\(.*?^    }/ms)[0];
 const calls=[];
 const document={appAliases:legacy,launchAliases:typed,useGameActivity:false};
 const ctx=vm.createContext({Model,document,targets,reservedKeywords:[],writing:false,writable:true,aliasField:{text:'newcs',inputMethodComposing:true},
   original:null,chosenTarget:game,problem:'',pendingId:'',t:x=>x,
   config:{revisions:{spotlight:'rev-1'},save:(...args)=>{calls.push(args);return 'file-1';}}});
 vm.runInContext(fn+'\nsaveEdit(false,null);',ctx);assert.equal(calls.length,0);
 ctx.aliasField.inputMethodComposing=false;vm.runInContext('saveEdit(false,null);',ctx);
 assert.equal(calls.length,1);assert.equal(calls[0][0],'spotlight');assert.equal(calls[0][2],'rev-1');
 assert.equal(calls[0][1].launchAliases.at(-1).alias,'newcs');assert.equal(ctx.pendingId,'file-1');
 ctx.writable=false;vm.runInContext('saveEdit(false,null);',ctx);assert.equal(calls.length,1);
 assert.doesNotMatch(qml,/hotkeys\.|registerShortcut|bindShortcuts|launchCommand|runResult/);
});
