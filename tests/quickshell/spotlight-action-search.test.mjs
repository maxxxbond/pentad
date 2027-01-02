import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Presentation from '../../quickshell/logic/spotlight-presentation.mjs';
import * as ContributionLogic from '../../quickshell/logic/spotlight-contributions.mjs';
const { confirmGamepadChoice } = ContributionLogic;
const filter = (rows, query, kind) => ContributionLogic.filterActionRows(ContributionLogic.compileActionFilter(Presentation.orderActions(rows, kind)), query);

const rows = [
  {id:'primary', label:'Open',shortcut:'Enter'},
  {id:'extension:example/note', label:'Attach note', ownerId:'example', ownerName:'Hidden owner', stamp:{v:1}, fields:[]},
  {id:'reveal',label:'Show in folder',shortcut:'Shift+Enter'},
  {id:'copy-path',label:'Copy path',shortcut:'Ctrl+C'},
  {id:'details',label:'Preview',shortcut:'Ctrl+Space'}
];
test('search preserves capability snapshot rows, IDs, owner, receipt and duplicates no actions', () => {
  const result = filter(rows,'','file');
  assert.deepEqual(result.map(r=>r.id),['primary','details','extension:example/note','reveal','copy-path']);
  assert.equal(result[2],rows[1]);
  assert.deepEqual(filter(rows,'  cOpY   path ', 'file'),[rows[3]]);
  assert.deepEqual(filter(rows,'example attach','file'),[rows[1]]);
  assert.deepEqual(filter(rows,'not offered','file'),[]);
  assert.deepEqual(filter(rows,'hidden owner','file'),[], 'merged catalog policy matches only displayed provenance');
  assert.deepEqual(filter(rows,'','app'),rows);
  assert.deepEqual(filter(undefined,'preview','file'),[]);
  assert.equal(rows[1].stamp.v,1);
});
test('action pane replaces only side preview; narrow and short outputs never overlap', () => {
  for (const width of [0,220,360,480,599,600,640,788,960]) for (const height of [0,140,279,280,384,600]) {
    const l=Presentation.actionsLayout(width,height);
    assert.ok(l.x>=0&&l.y>=0&&l.width>=0&&l.height>=0);
    assert.ok(l.x+l.width<=width&&l.y+l.height<=height);
    assert.ok(l.resultsWidth<=width&&l.resultsHeight<=height);
    if(l.split){assert.equal(l.width,288);assert.equal(l.x-l.resultsWidth,13);}
    else assert.ok(l.y>=l.resultsHeight);
  }
});
// Use the exact QML service functions, with in-memory stand-ins for the QML properties
// and permission broker. No real command, process or clipboard runs during this test.
const qml=readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url),'utf8');
const bodies=['showActions','armMenuAction','invokeMenuAction','chooseMenuAction','clearMenu','setMenuFilter','move','back']
  .map(name=>qml.match(new RegExp('^    function '+name+'\\([^\n]*\\)\\s*\\{[^\n]*\\}\\s*$','m'))?.[0]
    ?? qml.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))?.[0]).join('\n');
function fixture() {
  const calls=[];
  let rev=1;
  const c=vm.createContext({
    Presentation,ContributionLogic,visible:true,pending:false,page:'results',query:'sunset',selectedIndex:1,
    selectedResult:{id:'file-a',category:'file'},resultActions:rows,openMenuRows:[],openMenuTarget:'',
    menuFilterText:'',menuFilterLimit:ContributionLogic.actionFilterLimit,actionIndex:0,menuEpoch:0,choosingWindowsFor:null,previewImage:'',
    session:{token:()=>rev,current:x=>x===rev,move:()=>{calls.push('move-results');}},
    contributions:{arm:row=>c.resultActions.some(item=>ContributionLogic.sameOffer(item,row))?({row}):null,invoke:receipt=>{calls.push(receipt.row.id);return true;}},
    runAction:id=>{calls.push(id);return true;}
  });
  Object.defineProperty(c,'menuFilterEnabled',{get(){return c.visible&&c.page==='actions'&&c.openMenuRows.length>0;}});
  Object.defineProperty(c,'actions',{get(){return c.page==='actions'?filter(c.openMenuRows,c.menuFilterText,c.selectedResult.category):c.resultActions;}});
  vm.runInContext(bodies,c);c.showActions();return {c,calls,changeSession:()=>++rev};
}
test('search reselects filtered actions and gamepad uses the same visible index',()=>{
  const {c,calls}=fixture();
  assert.ok(c.menuFilterEnabled,'small action menu is searchable');
  c.actionIndex=c.actions.findIndex(r=>r.id==='copy-path');
  assert.equal(c.setMenuFilter('ctrl'),true);
  assert.equal(c.actions[c.actionIndex].id,'copy-path','previous selected action survives a matching edit');
  assert.equal(c.setMenuFilter('path'),true);
  assert.equal(c.query,'sunset');assert.equal(c.selectedIndex,1);assert.equal(c.actionIndex,0);
  assert.equal(c.actions[0].id,'copy-path');assert.equal(confirmGamepadChoice(c),true);
  assert.deepEqual(calls,['copy-path']);
  assert.equal(c.setMenuFilter('nomatch'),true);c.move(1);c.move(-1);
  assert.equal(c.actionIndex,-1);assert.equal(c.selectedIndex,1);
  assert.equal(c.chooseMenuAction(undefined),false);assert.equal(confirmGamepadChoice(c),false);
  assert.deepEqual(calls,['copy-path']);
});
test('stale receipts fail after filtering, reopening, target change, or session change',()=>{
  const {c,calls,changeSession}=fixture();
  let press=c.armMenuAction(c.actions[0]);assert.equal(c.setMenuFilter('copy'),true);
  assert.equal(c.invokeMenuAction(press),false);
  assert.equal(c.setMenuFilter(''),true);assert.equal(c.invokeMenuAction(press),false);
  press=c.armMenuAction(c.actions[0]);c.back();c.showActions();assert.equal(c.invokeMenuAction(press),false);
  press=c.armMenuAction(c.actions[0]);c.selectedResult={id:'file-b',category:'file'};assert.equal(c.invokeMenuAction(press),false);
  c.selectedResult={id:'file-a',category:'file'};press=c.armMenuAction(c.actions[0]);changeSession();assert.equal(c.invokeMenuAction(press),false);
  assert.deepEqual(calls,[]);
});
test('search never adds a new permission: revoked contribution and pending action cannot execute',()=>{
  const {c,calls}=fixture();
  const contributed=c.actions.find(row=>row.stamp);
  const old=c.armMenuAction(contributed);
  assert.ok(old?.contribution);
  assert.equal(c.armMenuAction({id:contributed.id}),null,'a contributed action cannot become a native action');
  assert.equal(c.invokeMenuAction({...old,contribution:undefined}),false,'missing reviewed contribution receipt');
  assert.equal(c.invokeMenuAction({...old,id:'primary'}),false,'cannot pair a contribution receipt with a native action');
  c.resultActions=rows.filter(row=>!row.stamp);
  assert.equal(c.invokeMenuAction(old),false);assert.deepEqual(calls,[]);
  c.pending=true;assert.equal(c.armMenuAction(c.actions[0]),null);
  c.pending=false;assert.equal(c.setMenuFilter('copy'),true);
  assert.equal(c.armMenuAction(rows[0]),null);
  const fresh=c.armMenuAction(c.actions[0]);assert.equal(c.invokeMenuAction(fresh),true);assert.deepEqual(calls,['copy-path']);
});
