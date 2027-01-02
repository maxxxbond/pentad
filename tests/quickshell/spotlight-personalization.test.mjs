import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Intent from '../../quickshell/logic/spotlight-intent.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import * as GameIdentity from '../../quickshell/logic/spotlight-game-identity.mjs';
import * as Personalization from '../../quickshell/logic/spotlight-personalization.mjs';
const DAY=86400000, now=Date.now();
const cs={id:'steam_app_730.desktop',name:'Counter-Strike 2',exec:'steam steam://rungameid/730'};
const calendar={id:'calendar.desktop',name:'Calendar'};
const id='app-'+cs.id;
const history={version:1,pinned:[],recent:[{id:'app-calendar.desktop',count:1,used:now},{id,count:25,used:now-DAY}]};
const aliases=[{alias:'кс',id},{alias:'cs2',id}];
const appRows=(q,apps,h=history,a=aliases)=>Search.searchIndexedApps(q,apps,[],{history:h,aliases:a,now});
test('frequent game beats a one-off newer app on Home and is not lost after the cap',()=>{
  const apps=Array.from({length:501},(_,i)=>({id:i+'.desktop',name:'App '+i})).concat(calendar,cs);
  const rows=appRows('',apps);
  assert.equal(rows.length,500);
  assert.equal(Dispatch.rankResults(rows,history,true,now)[0].id,id);
  const pinned={...history,pinned:['app-500.desktop']};
  assert.equal(Dispatch.rankResults(appRows('',apps,pinned),pinned,true,now)[0].id,'app-500.desktop');
});
test('learned match is included before typed cap; strong exact name gets priority over close score',()=>{
  const apps=Array.from({length:60},(_,i)=>({id:i+'.desktop',name:'C'+String(i).padStart(2,'0')})).concat(cs);
  const rows=appRows('c',apps);
  assert.equal(rows.length,40);
  assert.ok(rows.some(x=>x.id===id));
  // An unrelated app is never added just because it has history. Exact literal match wins.
  assert.equal(appRows('calendar',[calendar,cs])[0].id,'app-calendar.desktop');
  assert.equal(appRows('unmatchable',[calendar,cs]).length,0);
});
test('Unicode alias is normalized and prefix/exact rows have existing launch action only',()=>{
  for (const q of ['КС','кс','к','CS2','ｃｓ２','cs']) {
    const row=appRows(q,[calendar,cs])[0];
    assert.equal(row.id,id,q);assert.ok(row.matchedAlias,q);
    assert.deepEqual(row.actions,appRows('counter',[cs])[0].actions);
  }
  assert.equal(appRows('кс',[calendar]).length,0,'dangling alias does not launch another app');
  assert.deepEqual(Personalization.parseAppAliases([{alias:'ＫС',id}]),[{alias:'kс',id}]);
  for(const a of ['cb','game','>run','https://foo','2+2','123','a\u202e','a '.repeat(40)])
    assert.throws(()=>Personalization.parseAppAliases([{alias:a,id}]),/alias/i);
  assert.throws(()=>Personalization.parseAppAliases([{alias:'CS2',id},{alias:'ｃｓ２',id:'app-other'}]),/Duplicate/);
  assert.throws(()=>Personalization.parseAppAliases([{alias:'x',id:'cmd-run'}]),/Invalid/);
  assert.equal(Personalization.aliasMatches('кс',aliases,['кс']).size,0);
  assert.equal(Personalization.aliasMatches('cs2',[...aliases,{alias:'CS2',id:'app-other'}]).size,0);
  for (const alias of ['日本', 'å', 'العربية']) assert.equal(Personalization.normalizedAlias(alias),alias);
  assert.deepEqual(Search.parseSpotlightOptions({appAliases:aliases}).appAliases,aliases);
});
const service=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
const body=['accept','settleQuery'].map(name=>service.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
async function serviceRun(query, extraSources=[]){
  const game={id:'games',title:'Games',keyword:'game',global:true,commands:false,query:false};
  const items=Sources.parseSourceItems([{id:'steam-730',title:'Counter-Strike 2',keywords:['cs2'],actions:[{label:'Play',open:'steam://rungameid/730'}]}],'games');
  const allSources=[game,...extraSources];
  const aliasIndex=Personalization.compileAliasIndex(aliases,allSources.map(s=>s.keyword));
  const steamRoutes=GameIdentity.steamIdentity([calendar,cs],GameIdentity.steamSourceIds(items));
  const dedupCatalog=query.trim().length>=2
    ? GameIdentity.restoreSteamApps([calendar,cs],Sources.withoutSourceDuplicates([calendar,cs],[items]),steamRoutes) : null;
  const rankingHistory=GameIdentity.projectGameHistory(history,steamRoutes);
  const ctx=vm.createContext({Search,Sources,Dispatch,Intent,appSearchCache:null,Personalization,GameIdentity,steamRoutes,rankingHistory,aliasIndex,dedupCatalog,console,query,visible:true,choosingWindowsFor:null,askDraftAvailable:false,
    session:new Dispatch.LauncherSession(),dispatcher:Dispatch.createSearchDispatcher([]),
    services:{config:{documents:{spotlight:{appAliases:aliases}}},desktop:{}},windows:[],windowsEnabled:false,
    catalog:[calendar,cs],commands:[],toolCommands:[],clipboard:[],emojiRecords:{},emojiOptions:{},files:[],filesQuery:'',
    sources:[game,...extraSources],sourceItems:{games:items},sourceAnswered:{},snippetItems:[],results:[],history,
    selectedIndex:0,rankedQuery:'',tr:(source)=>source});
  ctx.session.open();vm.runInContext(body+'\naccept(session.token());',ctx);await new Promise(r=>setImmediate(r));return ctx.results;
}
test('real service wiring preserves desktop game at Home/one letter and exact alias; no duplicate game source',async()=>{
  for(const query of ['','c','к','кс','cs2']){
    const rows=await serviceRun(query);
    assert.equal(rows[0].id,id,query);
    assert.equal(rows.filter(row=>row.title==='Counter-Strike 2').length,1,query);
  }
  const rows=await serviceRun('game');
  assert.ok(rows.some(row=>row.id==='src-games-steam-730'));
  assert.ok(!rows.some(row=>row.id===id));
  const reserved=await serviceRun('кс',[{id:'x',keyword:'кс'}]);
  assert.ok(!reserved.some(row=>row.id===id));
});

test('compiled alias index preserves exact/prefix scoring, order and invalidated ownership',()=>{
  const values=[...aliases,{alias:'CS2',id:'app-other'},{alias:'calc',id:'app-calc'},
   {alias:'Calendar',id:'app-calendar.desktop'},{alias:'ＫС',id:'app-mixed'},
   {alias:'wrong key',id},{alias:'cb',id},{alias:'source',id}];
  const compiled=Personalization.compileAliasIndex(values,['SOURCE','calc']);
  const queries=['','CS2','cs','c','КС','К','calendar','cal','source','s','cb','>'];
  for(const q of queries) assert.deepEqual([...Personalization.matchAliasIndex(q,compiled)],
    [...Personalization.aliasMatches(q,values,['SOURCE','calc'])],q);
  assert.equal(Personalization.matchAliasIndex('cs2',compiled).size,0);
  assert.equal(Personalization.matchAliasIndex('source',compiled).size,0);
  assert.equal(Personalization.matchAliasIndex('calc',compiled).size,0);
  const updated=Personalization.compileAliasIndex([{alias:'cs2',id:'app-other'}],[]);
  assert.equal(Personalization.matchAliasIndex('cs2',updated).get('app-other').exact,true);
  assert.equal(Personalization.matchAliasIndex('cs2',updated).has(id),false);
  assert.equal(Personalization.matchAliasIndex('cs2',null).size,0);
});
test('provider consumes the same alias result as the service without rebuilding owners',()=>{
  const compiled=Personalization.compileAliasIndex(aliases,[]);
  const matches=Personalization.matchAliasIndex('кс',compiled);
  const result=Search.searchIndexedApps('кс',[calendar,cs],[],{history,matches,now,aliases:[{alias:'кс',id:'app-calendar.desktop'}]});
  assert.equal(result[0].id,id);
  assert.equal(result[0].matchedAlias,'кс');
});
