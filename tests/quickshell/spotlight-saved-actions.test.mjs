import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Saved from '../../quickshell/logic/spotlight-saved-actions.mjs';
import * as Model from '../../quickshell/logic/spotlight-personalization.mjs';
import * as GameIdentity from '../../quickshell/logic/spotlight-game-identity.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as Intent from '../../quickshell/logic/spotlight-intent.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const app={id:'calendar.desktop',name:'Calendar'}, cs={id:'steam_app_730.desktop',name:'Counter-Strike 2',exec:'steam steam://rungameid/730'};
const source={id:'games',keyword:'game',title:'Games',global:true,commands:false,query:false};
const games=Sources.parseSourceItems([{id:'steam-730',title:'Counter-Strike 2',actions:[{label:'Play',open:'steam://rungameid/730'}]}],'games');
const commands=Sources.shellCommands();
const web={id:'shortcut-work',label:'Work dashboard',home:true,target:{kind:'url',url:'https://example.test/work?q=one'}};
const launch={id:'shortcut-cal',label:'Planning',home:false,target:{kind:'app',id:'app-calendar.desktop'}};
const game={id:'shortcut-play',label:'Game night',home:true,target:{kind:'game',id:'steam-730'}};
const prefs={id:'shortcut-settings',label:'Preferences',home:false,target:{kind:'command',id:'cmd-settings'}};
const saved=[web,launch,game,prefs], aliases=[{alias:'work',target:{kind:'shortcut',id:web.id}}];
const compile=(records=saved,catalog=[app,cs],items=games)=>Saved.compileSavedActions(records,catalog,items,commands);
const provider=(index=compile(),q='work')=>Saved.createSavedActionsProvider(index,Model.matchAliasIndex(q,Model.compileAliasIndex([],[],aliases)),Search.fuzzyScore,'Saved actions');

test('strict config bounds and target types, old documents readable',()=>{
 assert.equal(parseDocument('spotlight','{}').ok,true);
 const parsed=parseDocument('spotlight',JSON.stringify({savedActions:saved,launchAliases:aliases}));
 assert.equal(parsed.ok,true);assert.deepEqual(parsed.value.savedActions,saved);
 for (const url of ['file:///tmp/x','javascript:alert(1)','steam://rungameid/730','-https://a','https://user:pass@host.test/','https://host.test\\@other.test/','https://host.test/a\nhttps://other.test','https://host.test/\u202e',' https://host.test/','https://host.test/\0']){
  assert.equal(Saved.savedUrl(url),'',url);
  assert.throws(()=>Saved.parseSavedActions([{...web,target:{kind:'url',url}}]),/Invalid/);
 }
 for (const target of [{kind:'shortcut',id:web.id},{kind:'shell',id:'cmd-settings'},{kind:'command',id:'cmd-run'},{kind:'file',path:'/tmp/a'}])
  assert.throws(()=>Saved.parseSavedActions([{...web,target}]),/Invalid/);
 assert.throws(()=>Saved.parseSavedActions([web,web]),/duplicate/);
 assert.throws(()=>Saved.parseSavedActions(Array.from({length:41},(_,i)=>({...web,id:'shortcut-'+i}))),/bounded/);
 assert.equal(compile([{...prefs,target:{kind:'command',id:'cmd-poweroff'}}]).rows.length,0);
});
test('Home shows explicit actions below learned and pinned results; alias exact and no recursive target',async()=>{
 const rows=await provider().browse({});
 assert.deepEqual(rows.map(x=>x.id),[web.id,game.id]);assert.equal(rows[0].actions[0].data.id,web.id);
 assert.equal(rows[0].actions[0].data.url,undefined);assert.equal(rows[0].subtitle,'https://example.test/work');
 const history=Dispatch.recordLaunch(Dispatch.emptyHistory(),'app-'+cs.id);
 const apps=Search.searchIndexedApps('',[app,cs],[],{history});
 const ranked=Dispatch.rankResults(rows.concat(apps),history,true);
 assert.equal(ranked[0].id,'app-'+cs.id);assert.equal(ranked.at(-1).id,'app-'+app.id);
 const found=await provider().search('work',{});assert.equal(found[0].matchedAlias,'work');assert.equal(found[0].score,200);
 assert.equal((await provider(compile([],[],[])).search('work',{})).length,0);
 const index=compile(saved,[app],games);
 assert.equal(index.byId.get(game.id).route.kind,'game');
 assert.equal(compile(saved,[app],[]).byId.has(game.id),false);
 assert.equal(compile(saved,[],[]).byId.has(launch.id),false);
 assert.equal(Saved.currentSavedAction(rows[0],[{...web,target:{kind:'url',url:'https://other.test'}}],[app],games,commands),null);
 assert.equal(Saved.currentSavedAction(rows[0],saved,[app],games,commands).route.data,web.target.url);
});
test('editor keeps stable ID, preserves other fields, rejects missing/stale target and leaves dangling alias for repair',()=>{
 const document={savedActions:saved,launchAliases:aliases,unknown:{own:1},webSearch:false};
 const original=JSON.stringify(web), renamed={...web,label:'New name'};
 const proposed=Saved.editSavedActionDocument(document,{original,action:renamed},[app,cs],games,commands);
 assert.equal(proposed.ok,true);assert.deepEqual(proposed.document.savedActions.at(-1),renamed);
 assert.deepEqual(proposed.document.launchAliases,aliases);assert.deepEqual(proposed.document.unknown,document.unknown);
 assert.equal(Saved.editSavedActionDocument(proposed.document,{original,action:renamed},[app,cs],games,commands).reason,'stale');
 assert.equal(Saved.editSavedActionDocument(document,{original,action:{...renamed,id:'shortcut-other'}},[app],games,commands).reason,'invalid');
 assert.equal(Saved.editSavedActionDocument(document,{original,action:{...renamed,target:{kind:'app',id:'app-missing.desktop'}}},[],[],commands).reason,'unavailable');
 const removed=Saved.editSavedActionDocument(document,{original,remove:true},[],[],[]);
 assert.equal(removed.ok,true);assert.ok(!removed.document.savedActions.some(x=>x.id===web.id));
 assert.equal(Model.aliasEditorRows(removed.document,Saved.savedAliasTargets(compile(removed.document.savedActions)),[])[0].problem,'unavailable');
});
const service=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
const extract=(name)=>service.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0];
async function search(query,desktop=true,extra=[]){
 const catalog=desktop?[app,cs]:[app], steamRoutes=GameIdentity.steamIdentity(catalog,GameIdentity.steamSourceIds(games));
 const history=Dispatch.recordLaunch(Dispatch.emptyHistory(),'app-'+cs.id);
 const ctx=vm.createContext({Search,Sources,Dispatch,Intent,appSearchCache:null,Personalization:Model,GameIdentity,Saved,steamRoutes,rankingHistory:history,
 aliasIndex:Model.compileAliasIndex([],extra.map(s=>s.keyword),aliases),savedActionIndex:compile(saved,catalog),dedupCatalog:null,console,query,visible:true,
 choosingWindowsFor:null,askDraftAvailable:false,session:new Dispatch.LauncherSession(),dispatcher:Dispatch.createSearchDispatcher([]),
 services:{config:{documents:{spotlight:{savedActions:saved}}},desktop:{}},catalog,windows:[],windowsEnabled:false,toolCommands:[],commands,
 clipboard:[],emojiRecords:{},emojiOptions:{},files:[],filesQuery:'',sources:[source,...extra],sourceItems:{games},sourceAnswered:{},
 snippetItems:[],results:[],history,selectedIndex:0,rankedQuery:'',tr:x=>x});
 ctx.session.open();vm.runInContext(extract('accept')+'\n'+extract('settleQuery')+'\naccept(session.token());',ctx);
 await new Promise(r=>setImmediate(r));return ctx.results;
}
test('real accept / settle: saved home, alias, search, reserved/explicit intent',async()=>{
 assert.equal((await search(''))[0].id,'app-'+cs.id);
 assert.ok((await search('')).some(x=>x.id===web.id));
 assert.ok(!(await search('')).some(x=>x.id===launch.id));
 assert.equal((await search('work'))[0].id,web.id);
 assert.ok((await search('planning')).some(x=>x.id===launch.id));
 assert.ok(!(await search('> work')).some(x=>x.id===web.id));
 assert.ok(!(await search('work',true,[{id:'p',keyword:'work'}])).some(x=>x.id===web.id));
});
async function activation(row,records=saved,catalog=[app,cs],options={}){
 const calls=[],ctx=vm.createContext({Saved,Search,Sources,GameIdentity,catalog,gamesDedupEnabled:true,sourceItems:{games},sources:[source],commands,
 visible:true,pending:false,query:'work',rankedQuery:'work',outputName:'fake',error:'',selectedResult:row,tr:x=>x,services:{preview:!!options.preview,safeMode:!!options.safe,
 config:{documentStates:{spotlight:{kind:'ready'}},documents:{spotlight:{savedActions:records}}}},
 Qt:{openUrlExternally:url=>{calls.push(['url',url]);return true;}},search:()=>calls.push(['search']),
 activateApp:(row,force)=>{calls.push(['app',row.actions[0].data.desktopId,force,!!row.savedOrigin]);return true;},
 handOff:cb=>{calls.push(['handoff']);ctx.deferred=cb;return true;}, reportFailure:()=>{},
 request:(payload,cb)=>{calls.push(['spawn',payload.argv]);cb({ok:true});}, remember:row=>calls.push(['remember',row.id]),
 runCommand:(run,output)=>calls.push(['command',run.kind,output])});
 vm.runInContext(extract('currentSaved')+'\n'+extract('activateSaved')+'\n'+extract('activate')+'\nactivate();',ctx);
 return {ctx,calls};
}
test('explicit selection only with revalidation, preview/safe disabled, delayed stale action suppressed',async()=>{
 const row=(await provider().search('work',{}))[0];
 const a=await activation(row);assert.deepEqual(a.calls,[['handoff']]);a.ctx.deferred();assert.deepEqual(a.calls,[['handoff'],['url',web.target.url]]);
 const stale=await activation(row,[{...web,label:'Changed'}]);assert.deepEqual(stale.calls,[['search']]);
 const late=await activation(row);late.ctx.services.config.documents.spotlight.savedActions=[];late.ctx.deferred();assert.deepEqual(late.calls,[['handoff']]);
 for(const flag of ['safe','preview']) assert.deepEqual((await activation(row,saved,[app,cs],{[flag]:true})).calls,[]);
 const local=(await provider().search('planning',{})).find(row=>row.id===launch.id);const b=await activation(local);assert.deepEqual(b.calls,[['app',app.id,false,true]]);
 const sourceOnly=(await provider(compile(saved,[app])).search('game night',{})).find(row=>row.id===game.id);
 const c=await activation(sourceOnly,saved,[app]);c.ctx.deferred();assert.equal(c.calls[1][0],'spawn');assert.deepEqual(Array.from(c.calls[1][1]),['xdg-open','steam://rungameid/730']);
 assert.deepEqual(c.calls[2],['remember','src-games-steam-730']);
 const cmd=(await provider().search('preferences',{})).find(row=>row.id===prefs.id);const d=await activation(cmd);d.ctx.deferred();assert.deepEqual(d.calls,[['handoff'],['command','settings','fake']]);
});
