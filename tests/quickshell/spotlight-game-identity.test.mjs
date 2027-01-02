import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as GameIdentity from '../../quickshell/logic/spotlight-game-identity.mjs';
import * as GameHubLogic from '../../quickshell/logic/game-hub.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as Intent from '../../quickshell/logic/spotlight-intent.mjs';
import * as Personalization from '../../quickshell/logic/spotlight-personalization.mjs';
const DAY=86400000,now=Date.now();
const cs={id:'steam_app_730.desktop',name:'Counter-Strike 2',exec:'steam steam://rungameid/730'};
const calendar={id:'calendar.desktop',name:'Calendar'};
const app='app-'+cs.id,source='src-games-steam-730';
const games={id:'games',title:'Games',keyword:'game',global:true,commands:false,query:false};
const items=Sources.parseSourceItems([{id:'steam-730',title:'Counter-Strike 2',keywords:['game','Steam'],actions:[
 {label:'Play game',open:'steam://rungameid/730'},{label:'Show in Steam',open:'steam://nav/games/details/730'}]}],'games');
const history={version:1,pinned:[],recent:[{id:'app-calendar.desktop',count:1,used:now},{id:source,count:22,used:now-DAY},{id:app,count:3,used:now-2*DAY}]};
test('Steam identity requires exact built-in source key and direct canonical desktop launch',()=>{
 assert.equal(GameIdentity.desktopSteamKey(cs),'steam-730');
 for(const exec of ['steam "steam://rungameid/730"','/usr/bin/steam steam://rungameid/730',"steam 'steam://rungameid/730'"])
  assert.equal(GameIdentity.desktopSteamKey({...cs,exec}),'steam-730');
 for(const exec of ['steam steam://rungameid/73','steam steam://rungameid/7300','sh -c steam://rungameid/730','steam --foo=steam://rungameid/730','steam steam://rungameid/730 --custom','steam steam://rungameid/730; true','steam https://x/steam://rungameid/730'])
  assert.equal(GameIdentity.desktopSteamKey({...cs,exec}),'',exec);
 assert.equal(GameIdentity.desktopSteamKey({...cs,id:'cs2.desktop'}),'');
 assert.equal(GameIdentity.desktopSteamKey({...cs,id:'steam_app_0730.desktop'}),'');
 assert.equal(GameIdentity.desktopSteamKey({id:'steam_app_4294967296.desktop',exec:'steam steam://rungameid/4294967296'}),'');
 assert.equal(GameIdentity.sourceSteamKey(items[0]),'steam-730');
 for(const id of ['src-widget.games-steam-730','src-games-heroic-730','src-games-steam-73','src-games-steam-0730'])
  assert.equal(GameIdentity.sourceSteamKey({...items[0],id}),'');
 for(const target of ['steam://rungameid/7300','steam://nav/games/details/730','steam://rungameid/730?arg=1'])
  assert.equal(GameIdentity.sourceSteamKey({...items[0],actions:[{kind:'open',target}]}),'');
});
test('projection merges both existing routes once without changing raw state; remembered source works before listing arrives',()=>{
 const raw=JSON.stringify(history);
 const identity=GameIdentity.steamIdentity([calendar,cs],GameIdentity.steamSourceIds(items));
 const projected=GameIdentity.projectGameHistory(history,identity);
 assert.equal(projected.recent.find(x=>x.id===app).count,25);
 assert.equal(projected.recent.find(x=>x.id===source).used,now-DAY);
 assert.equal(JSON.stringify(history),raw);
 assert.equal(Dispatch.rankResults(Search.searchIndexedApps('',[calendar,cs],[],{history:projected}),projected,true)[0].id,app);
 const beforeList=GameIdentity.projectGameHistory(history,GameIdentity.steamIdentity([calendar,cs],[]));
 assert.equal(beforeList.recent.find(x=>x.id===app).count,25);
 const missingDesktop=GameIdentity.projectGameHistory(history,GameIdentity.steamIdentity([calendar],GameIdentity.steamSourceIds(items)));
 assert.equal(missingDesktop.recent.find(x=>x.id===source).count,22,'do not infer vanished desktop route');
 assert.deepEqual(GameIdentity.restoreSteamApps([calendar,cs],[calendar],identity),[calendar,cs]);
 assert.equal(GameIdentity.pairedDesktop(identity,source),app);
});
test('weekly aggregate is separate and bounded, only when supplied; launch counts stay unchanged',()=>{
 const identity=GameIdentity.steamIdentity([calendar,cs],GameIdentity.steamSourceIds(items));
 const minimal={version:1,pinned:[],recent:[{id:'app-calendar.desktop',count:1,used:now}]};
 const off=GameIdentity.projectGameHistory(minimal,identity);
 assert.equal(Dispatch.rankResults(Search.searchIndexedApps('',[calendar,cs],[],{history:off}),off,true)[0].id,'app-calendar.desktop');
 const on=GameIdentity.projectGameHistory(minimal,identity,{'steam-730':8*3600});
 assert.deepEqual(on.recent,minimal.recent);assert.ok(on.gameActivity[app]>2);
 assert.equal(Dispatch.rankResults(Search.searchIndexedApps('',[calendar,cs],[],{history:on}),on,true)[0].id,app);
 assert.equal(GameIdentity.weeklyGameBonus(Infinity),0);assert.equal(GameIdentity.weeklyGameBonus(-1),0);
 assert.equal(GameIdentity.weeklyGameBonus(999999999),8);
 assert.equal(Search.parseSpotlightOptions({useGameActivity:true}).useGameActivity,true);
 assert.equal(Search.parseSpotlightOptions({}).useGameActivity,false);
 assert.throws(()=>Search.parseSpotlightOptions({useGameActivity:'yes'}),/boolean/);
});
test('source-only learned Steam game browses with source actions, never invents or executes app action',async()=>{
 const identity=GameIdentity.steamIdentity([calendar],GameIdentity.steamSourceIds(items));
 const projected=GameIdentity.projectGameHistory(history,identity);
 const learned=Sources.learnedSteamItems(items,identity,projected);
 assert.equal(learned.length,1);
 const p=Sources.createLearnedSteamProvider(games,learned,projected);
 for(const rows of [await p.browse({}),await p.search('c',{})]){
  assert.equal(rows[0].id,source);assert.equal(rows[0].category,'source');
  assert.equal(rows[0].actions[0].data.target,'steam://rungameid/730');
  assert.ok(GameIdentity.verifiedSteamResult(rows[0]));
 }
 assert.deepEqual(await p.search('no match',{}),[]);
 assert.deepEqual(await p.browse({aborted:true}),[]);
 assert.equal(Sources.learnedSteamItems(items,identity,{recent:[],pinned:[]}).length,0);
});
const service=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
const body=['accept','settleQuery'].map(name=>service.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
async function serviceRun(query,desktop,rawHistory=history,weekly=null){
 const catalog=desktop?[calendar,cs]:[calendar];
 const steamRoutes=GameIdentity.steamIdentity(catalog,GameIdentity.steamSourceIds(items));
 const rankingHistory=GameIdentity.projectGameHistory(rawHistory,steamRoutes,weekly);
 const dedupCatalog=query.trim().length>=2 ? GameIdentity.restoreSteamApps(catalog,Sources.withoutSourceDuplicates(catalog,[items]),steamRoutes):null;
 const aliases=[{alias:'кс',id:app},{alias:'cs2',id:app}];
 const ctx=vm.createContext({Search,Sources,Dispatch,Intent,appSearchCache:null,Personalization,GameIdentity,steamRoutes,rankingHistory,aliasIndex:Personalization.compileAliasIndex(aliases),dedupCatalog,console,query,visible:true,choosingWindowsFor:null,askDraftAvailable:false,
   session:new Dispatch.LauncherSession(),dispatcher:Dispatch.createSearchDispatcher([]),services:{config:{documents:{spotlight:{appAliases:aliases}}},desktop:{}},
   catalog,windows:[],windowsEnabled:false,toolCommands:[],commands:[],clipboard:[],emojiRecords:{},emojiOptions:{},files:[],filesQuery:'',
   sources:[games],sourceItems:{games:items},sourceAnswered:{},snippetItems:[],results:[],history:rawHistory,selectedIndex:0,rankedQuery:'',tr:(source)=>source});
 ctx.session.open();vm.runInContext(body+'\naccept(session.token());',ctx);await new Promise(r=>setImmediate(r));return ctx.results;
}
test('real service: learned game appears first with either route, no duplicate; explicit games retains source',async()=>{
 for(const query of ['','c','counter','кс','cs2']){
  const rows=await serviceRun(query,true);
  assert.equal(rows[0].id,app,query);
  assert.equal(rows.filter(row=>row.title==='Counter-Strike 2').length,1,query);
 }
 for(const query of ['','c','counter']){
  const rows=await serviceRun(query,false);
  assert.equal(rows[0].id,source,query);
  assert.equal(rows.filter(row=>row.title==='Counter-Strike 2').length,1,query);
 }
 assert.equal((await serviceRun('game',true))[0].id,source);
 const minimal={version:1,pinned:[],recent:[{id:'app-calendar.desktop',count:1,used:now}]};
 assert.equal((await serviceRun('',false,minimal))[0].id,'app-calendar.desktop');
 assert.equal((await serviceRun('',false,minimal,{'steam-730':8*3600}))[0].id,source);
});
test('source launch learns only after successful primary action, not failure or secondary action',()=>{
 const fn=service.match(/^    function runResult\(.*?^    }/ms)[0];
 const row=Sources.searchSource('game',games,items)[0];
 for(const [index,ok,count] of [[0,true,1],[0,false,0],[1,true,0],[1,false,0]]){
  const events=[];
  const ctx=vm.createContext({GameIdentity,services:{preview:false,safeMode:false},pending:false,outputName:'',
   remember:r=>events.push(['remember',r.id]),close:()=>events.push(['close']),reportFailure:r=>events.push(['reply',r.ok]),
   request:(req,done)=>{events.push(['spawn',req.argv]);done({ok});},row,index});
  vm.runInContext(fn+'\nrunResult(row,index);',ctx);
  assert.equal(events.filter(x=>x[0]==='remember').length,count);
  assert.equal(events[0][0],'close');
 }
});

test('late Games source refreshes the active Home/one-letter query, not hidden or clipboard mode',()=>{
 const fn=service.match(/^    function loadSources\(.*?^    }/ms)[0];
 for(const [query,visible,pending,want] of [['',true,true,1],['c',true,true,1],['c',true,false,1],['cb',true,false,0],['',false,true,0]]){
  const events=[];
  const ctx=vm.createContext({Sources,Intent,services:{preview:false,safeMode:false},visible,query,searchPending:pending,
   sources:[{...games,list:['synthetic'],cacheSeconds:0}],sourceItems:{},sourceListed:{},
   requestLatest:(_id,_payload,done)=>done({ok:true,items:[{id:'steam-730',title:'Counter-Strike 2',actions:[{label:'Play',open:'steam://rungameid/730'}]}]}),
   search:()=>events.push('search')});
  vm.runInContext(fn+'\nloadSources();',ctx);
  assert.equal(events.length,want,query);
 }
});

test('weekly activity binding reads only permitted nonempty routes and ranks the played game', async () => {
 const real = { games: { 'steam-730': { days: { [GameHubLogic.dayOf(new Date())]: 8 * 3600 } } } };
 const binding = service.match(/^    readonly property var weeklyGameSeconds: \{([\s\S]*?)^    \}/m)[1];
 const routes = GameIdentity.steamIdentity([calendar, cs], GameIdentity.steamSourceIds(items));
 const raw = { version: 1, pinned: [], recent: [{ id: 'app-calendar.desktop', count: 1, used: now }] };
 const saved = JSON.stringify(raw);
 let reads = 0;
 const services = { gameHub: { get playTime() { reads++; return real; } } };
 const project = (allowed, steamRoutes) => vm.runInContext('(function(){'+binding+'})()',
  vm.createContext({ gameActivityWanted: allowed, steamRoutes, services, GameHubLogic }));
 assert.equal(project(false, routes), null);
 assert.equal(project(true, null), null);
 assert.equal(Object.keys(project(true, { keys: [] })).length, 0);
 assert.equal(reads, 0);
 const weekly = project(true, routes);
 assert.equal(reads, 1);
 assert.equal(weekly['steam-730'], 8 * 3600);
 assert.equal(Object.getPrototypeOf(weekly), null);
 for (const q of ['', 'c', 'cs2', 'кс']) assert.equal((await serviceRun(q, true, raw, weekly))[0].id, app, q);
 for (const q of ['', 'c']) assert.equal((await serviceRun(q, false, raw, weekly))[0].id, source, q);
 assert.equal(JSON.stringify(raw), saved);
});
