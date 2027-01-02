import test from 'node:test';
import assert from 'node:assert/strict';
import { timelineRows,timelineCounts } from '../../quickshell/logic/chat-timeline.mjs';
import { threadRows } from '../../quickshell/logic/assistant-threads.mjs';
import { feedRows, changeFacts, FEED_DAYS } from '../../quickshell/logic/activity-feed.mjs';
const DAY=86400000, now=Date.UTC(2026,11,26,18);
const thread=(id,at,parentId='',status='done')=>({kind:'thread',at,key:'thread:'+id,thread:{id,at,title:id,parentId,status}});
const change=(id,at,session='',source='settings')=>({kind:'change',at,key:'change:'+id,label:id,detail:'Dark',place:'Theme',entry:{id,at,session,source,sessionLabel:'Appearance'}});
const job=(id,at,state='done')=>({kind:'job',at,key:'job:'+id,job:{id,label:'Trim file',inputs:[],outputs:[{name:'clip.mp4'}],state}});
const rows=(list,opts={})=>timelineRows(list,{now,...opts}).filter(r=>r.kind!=='day');
test('unified saved chronology with a genuine settings visit, legacy independent changes, and active jobs',()=>{
 const list=[change('c1',now-200,'s1'),thread('ask',now-80),change('c3',now-90,'s2'),job('a',now-5,'running'),
    change('standalone',now-120),change('widget',now-50,'s1','other'),change('c2',now-100,'s1')];
 const snapshot=JSON.stringify(list), result=rows(list);
 assert.deepEqual(result.map(r=>r.key),['job:a','change:widget','thread:ask','session:s2','session:s1','change:standalone']);
 assert.deepEqual(result[4].members.map(m=>m.entry.id),['c2','c1']);
 assert.equal(result[4].title,'Appearance'); assert.equal(JSON.stringify(list),snapshot);
});
test('date bounds remain backward compatible, but unified Chat can reach every retained conversation',()=>{
 const old={id:'old',at:now-DAY*(FEED_DAYS+20),status:'done'}, options={threads:[old],now};
 assert.equal(feedRows(options).length,0);
 assert.equal(rows(feedRows({...options,allDates:true}))[0].key,'thread:old');
});
test('two unrelated single-source saves do not turn into a rollback group by adjacency or matching label',()=>{
 assert.deepEqual(rows([change('one',now),change('two',now-1),change('three',now-2)]).map(r=>r.kind),['change','change','change']);
});
test('full filters include real matching thread actions, never invent a tool from title or approval state',()=>{
 const list=[thread('a',now),thread('b',now-1),job('j',now-2),change('manual',now-3,'s')];
 const conversations={a:{items:[{kind:'change',label:'Accent',state:'applied'}]},b:{items:[{kind:'confirm',action:{name:'tools.run'},state:'waiting'}]}};
 assert.deepEqual(rows(list,{category:'chat',conversations}).map(x=>x.key),['thread:a','thread:b']);
 assert.deepEqual(rows(list,{category:'settings',conversations}).map(x=>x.key),['thread:a','session:s']);
 assert.deepEqual(rows(list,{category:'tools',conversations}).map(x=>x.key),['thread:b','job:j']);
});
test('search finds a visible historical message in a nested branch; ancestor and terminal paths are truthful',()=>{
 const list=[thread('p',now-30),thread('a',now-20,'p'),thread('b',now-10,'p'),thread('c',now-3,'b')];
 const conversations={c:{items:[{kind:'user',text:'spotlight needle'}],history:[{role:'user',content:'private wire frame'}]}};
 const full=rows(list,{conversations})[0];
 assert.equal(full.at,now-3);
 assert.deepEqual(full.branches.map(r=>[r.thread.id,r.guides,r.last]),[['b',[],false],['c',[true],true],['a',[],true]]);
 const hit=rows(list,{conversations,query:'needle'});
 assert.equal(hit.length,1);assert.deepEqual(hit[0].branches.map(r=>r.thread.id),['b','c']); assert.equal(hit[0].revealMatch,true);
 assert.deepEqual(rows(list,{conversations,query:'private wire'}),[]);
});
test('busy branches are pinned as roots, missing parents and cycles do not lose conversations',()=>{
 const list=[thread('p',now-1),thread('needs',now,'p','needs'),thread('child',now-2,'needs'),thread('a',now-4,'b'),thread('b',now-3,'a'),thread('alone',now-5,'gone')];
 const res=rows(list); assert.equal(res[0].key,'thread:needs');assert.deepEqual(res[0].branches.map(r=>r.thread.id),['child']);
 assert.equal(res.length,5);assert.deepEqual(new Set(res.map(r=>r.thread.id)),new Set(['needs','p','a','b','alone']));
});
test('review does not parse a display arrow or collapse JSON, preserves absent/large/unlabelled changes',()=>{
 const entry={document:'theme',changes:[{key:'accent',before:'A → B',after:'C'},{key:'opaque',had:false,after:null},{key:'structured',before:{nested:'quoted'},removed:true},{key:'big',tooLarge:true}]};
 const facts=changeFacts(entry);
 assert.equal(facts.length,4);assert.equal(facts[0].rawBefore,'"A → B"');assert.equal(facts[1].rawBefore,'Not set');
 assert.equal(facts[1].rawAfter,'null');assert.equal(facts[2].rawAfter,'Not set');assert.equal(facts[2].rawBefore,'{"nested":"quoted"}');assert.equal(facts[3].known,false);
});

test('mixed thread matches localized visible receipts by one action identity across status, category and search',()=>{
  const mixed={id:'mixed',updated:now,items:[
    {kind:'user',id:'mixed-1',text:'My workstation'},
    {kind:'change',id:'mixed-2',state:'applied',label:'Clock placement',after:'Top',before:'Bottom'},
    ...Array.from({length:5},(_,i)=>({kind:'change',id:'mixed-setting-'+i,state:'undone',label:'Other '+i})),
    {kind:'confirm',id:'mixed-3',state:'failed',title:'Open recorder', action:{name:'tools.open',args:{secret:'hidden-payload'}}},
    {kind:'confirm',id:'mixed-4',state:'done',title:'Open editor',action:{name:'tools.open'}}
  ]};
  const conversations={mixed};
  const input=feedRows({threads:threadRows(conversations,{}),now,allDates:true});
  const get=(category='all',filter='all',query='',text)=>{
    const opts={category,filter,query,conversations,text};const result=rows(input,opts);
    assert.equal(timelineCounts(input,{now,...opts})[filter],result.length);
    return result;
  };
  assert.deepEqual(get('settings','results')[0].matchedActions.map(a=>a.cardId),['mixed-2']);
  assert.deepEqual(get('tools','errors')[0].matchedActions.map(a=>a.cardId),['mixed-3']);
  assert.deepEqual(get('all','results')[0].matchedActions.map(a=>a.cardId),['mixed-2']);
  assert.deepEqual(get('settings','errors'),[]);
  assert.deepEqual(get('tools','results'),[]);
  assert.deepEqual(get('settings','results','Open recorder'),[]);
  assert.deepEqual(get('tools','errors','Clock placement'),[]);
  assert.deepEqual(get('all','all','Clock placement')[0].matchedActions.map(a=>a.cardId),['mixed-2']);
  assert.equal(get('all','all','Clock placement')[0].revealMatch,true);
  assert.deepEqual(get('settings','results','Розміщення годинника',s=>s==='Clock placement'?'Розміщення годинника':s)[0].matchedActions.map(a=>a.cardId),['mixed-2']);
  assert.deepEqual(get('all','all','Open recorder')[0].matchedActions.map(a=>a.cardId),['mixed-3']);
  assert.deepEqual(get('all','all','hidden-payload'),[]);
  assert.deepEqual(get('all','all','Request sent')[0].matchedActions.map(a=>a.cardId),['mixed-4']);
});

test('held changes and waiting/running approvals retain their own category, status and visible text',()=>{
 const mixed={id:'p',updated:now,items:[
   {kind:'user',id:'p-1',text:'System tweaks'},
   {kind:'change',id:'p-2',state:'held',label:'Night lights',before:false,after:true},
   {kind:'confirm',id:'p-3',state:'waiting',title:'Run export',detail:'Export this clip',action:{name:'tools.run',args:{text:'hidden-secret'}}},
   {kind:'confirm',id:'p-4',state:'running',title:'Open editor',action:{name:'tools.open'}},
   {kind:'confirm',id:'p-5',state:'waiting',title:'Change theme',detail:'Pick blue',action:{name:'settings.set'}}
 ]};
 const conversations={p:mixed};
 const input=feedRows({threads:threadRows(conversations,{}),now,allDates:true});
 const get=(category,query)=>rows(input,{category,query,filter:'needs',conversations});
 assert.equal(get('settings','Night lights')[0].matchedPending.cardId,'p-2');
 assert.equal(get('settings','Pick blue')[0].matchedPending.cardId,'p-5');
 assert.equal(get('tools','Export this clip')[0].matchedPending.cardId,'p-3');
 assert.deepEqual(get('tools','Open editor')[0].matchedActions.map(a=>a.cardId),['p-4']);
 assert.deepEqual(get('tools','Night lights'),[]);
 assert.deepEqual(get('settings','Run export'),[]);
 assert.deepEqual(get('all','hidden-secret'),[]);
});

test('filtered old branch retains truthful ancestor tree and date, not unmatched sibling activity',()=>{
 const p={id:'p',updated:now-DAY*2,items:[{kind:'user',id:'p-1',text:'Parent'}]};
 const a={id:'a',parentId:'p',updated:now-DAY,items:[{kind:'user',id:'a-1',text:'Old branch'},{kind:'change',id:'a-2',state:'applied',label:'Older choice',after:true}]};
 const b={id:'b',parentId:'p',updated:now,items:[{kind:'user',id:'b-1',text:'Recent branch'}]};
 const conversations={p,a,b};
 const input=feedRows({threads:threadRows(conversations,{}),now,allDates:true});
 const output=timelineRows(input,{query:'Older choice',category:'settings',filter:'results',conversations,now});
 assert.equal(output[0].label,'Yesterday');
 assert.deepEqual(output[1].matchedActions,[]);
 assert.deepEqual(output[1].branches.map(r=>[r.thread.id,r.matchingLabels]),[['a',['Older choice']]]);
 assert.equal(output[1].at,a.updated);
 assert.equal(rows(input,{conversations})[0].at,b.updated);
});

test('bucketed Activity clock preserves order, grouping, filters and active branching at future ties',async()=>{
 const {activityTimelineTimes,activityTimelineTime,dayStart}=await import('../../quickshell/logic/activity-feed.mjs');
 const base=new Date(2026,11,26,12).getTime();
 const job=(id,at,state='done')=>({id,state,label:'Image convert',createdAt:at,startedAt:at,finishedAt:state==='done'?at:0,inputs:[{name:'fixture.png'}],outputs:[]});
 const t=(id,at,parentId='',status='done')=>({id,at,title:'Fixture '+id,parentId,status});
 const held={id:'held',at:base-4,title:'Held',status:'needs',pending:{kind:'held',label:'Accent',cardId:'held-card',until:base+500}};
 const data={jobs:[job('active',base-100,'running'),job('queued',base-99,'queued'),job('future',base+8),job('done',base-2)],
   threads:[t('root',base-2,'','working'),t('future-child',base+15,'root'),t('old-child',base-3,'root'),t('idle',base+9),t('zero',0,'','needs'),held],
   changes:{entries:[{id:'s1',at:base+5,source:'settings',document:'theme',session:'session-1',changes:[{key:'accent',before:'#112233',after:'#223344'}]}]},
   allDates:true,includeSessions:true};
 const times=activityTimelineTimes(data);
 const conversations={held:{items:[{kind:'change',id:'held-card',state:'held',label:'Accent',before:'#112233',after:'#223344',until:base+500}]}};
 const opts={conversations,busy:{root:true}};
 const signature=rows=>rows.map(row=>{
   const copy=Object.assign({},row);
   // Only the representative timestamp of a synthetic live row may differ.
   // Change/session and other dated rows must preserve their actual date.
   if(copy.kind==='job'&&['running','queued'].includes(copy.job.state)||copy.kind==='thread'&&['working','needs'].includes(copy.thread.status)) {
     copy.at=dayStart(copy.at);
   }
   return copy;
 });
 for(const n of [base-5,base-4,base-3,base-2,base-1,base,base+5,base+6,base+8,base+9,base+10,base+15,base+16,base+100,base-3]){
  const frozen=activityTimelineTime(n,times);
  const old=feedRows({...data,now:n}), next=feedRows({...data,now:frozen});
  for(const category of ['all','chat','settings','tools'])for(const filter of ['all','needs','errors','results'])for(const query of ['','Fixture','Accent']){
   const a=timelineRows(old,{...opts,now:n,category,filter,query});
   const b=timelineRows(next,{...opts,now:frozen,category,filter,query});
   assert.deepEqual(signature(b),signature(a),JSON.stringify({n,frozen,category,filter,query}));
  }
 }
});
